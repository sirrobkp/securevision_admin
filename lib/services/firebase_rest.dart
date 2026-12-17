import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:http/http.dart' as http;

// ─────────────────────────────────────────────────────────────────────────
// Firebase over plain HTTPS.
//
// WHY NOT THE FIREBASE SDK: on macOS, the Firebase Auth SDK saves its session in
// the keychain using an entitlement that requires real Apple code signing (a paid
// developer team + provisioning profile). Unsigned builds fail at sign-in with
// "keychain-error". Talking to Firebase's public REST endpoints needs no keychain,
// no native plugins and no CocoaPods, and uses the SAME accounts and the SAME
// Firestore security rules (requests carry the signed-in user's ID token).
//
// Trade-offs: the session is kept in memory only (sign in each time the app opens),
// and "live" data is refreshed by polling instead of Firestore's streaming listener.
// ─────────────────────────────────────────────────────────────────────────

/// Build-time settings, passed with --dart-define (Codemagic fills them in).
class FirebaseConfig {
  FirebaseConfig._();

  /// The project's Web API key (Firebase console → Project settings → General).
  static const String apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const String databaseId =
      String.fromEnvironment('FIREBASE_DATABASE_ID', defaultValue: 'nixx');

  /// Only matters if the API key is restricted to an iOS/macOS bundle id.
  static const String bundleId = String.fromEnvironment(
    'FIREBASE_BUNDLE_ID',
    defaultValue: 'com.securevision.securevisionAdmin',
  );

  static bool get isConfigured => apiKey.isNotEmpty && projectId.isNotEmpty;
}

class RestException implements Exception {
  RestException(this.message, {this.status = 0, this.code = ''});

  final String message;
  final int status;
  final String code;

  bool get permissionDenied => status == 401 || status == 403;

  @override
  String toString() => message;
}

class AuthSession {
  AuthSession({
    required this.uid,
    required this.email,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String uid;
  final String email;
  String idToken;
  String refreshToken;
  DateTime expiresAt;
}

/// A Firestore document, already decoded to plain Dart values.
class RestDoc {
  RestDoc(this.id, this.data);

  final String id;
  final Map<String, dynamic> data;
}

/// One write inside a commit. All writes in a commit succeed or fail together.
class RestWrite {
  RestWrite._(this.path, this.data, this.merge, this.serverTimestamps);

  /// Creates or fully replaces the document.
  factory RestWrite.set(String path, Map<String, dynamic> data) =>
      RestWrite._(path, data, false, const []);

  /// Changes only the given fields (creating the document if needed).
  /// [serverTimestamps] are set to the server's time.
  factory RestWrite.merge(
    String path,
    Map<String, dynamic> data, {
    List<String> serverTimestamps = const [],
  }) =>
      RestWrite._(path, data, true, serverTimestamps);

  final String path;
  final Map<String, dynamic> data;
  final bool merge;
  final List<String> serverTimestamps;
}

// ── Firestore value encoding ───────────────────────────────────────────────

Map<String, dynamic> encodeValue(dynamic v) {
  if (v == null) return {'nullValue': null};
  if (v is bool) return {'booleanValue': v};
  if (v is int) return {'integerValue': v.toString()};
  if (v is double) return {'doubleValue': v};
  if (v is String) return {'stringValue': v};
  if (v is DateTime) return {'timestampValue': v.toUtc().toIso8601String()};
  if (v is List) {
    return {
      'arrayValue': {'values': v.map(encodeValue).toList()},
    };
  }
  if (v is Map) {
    return {
      'mapValue': {
        'fields': v.map((k, val) => MapEntry(k.toString(), encodeValue(val))),
      },
    };
  }
  throw ArgumentError('Unsupported Firestore value: ${v.runtimeType}');
}

dynamic decodeValue(Map<String, dynamic> v) {
  if (v.containsKey('stringValue')) return v['stringValue'];
  if (v.containsKey('integerValue')) return int.parse(v['integerValue'].toString());
  if (v.containsKey('doubleValue')) return (v['doubleValue'] as num).toDouble();
  if (v.containsKey('booleanValue')) return v['booleanValue'];
  if (v.containsKey('timestampValue')) return v['timestampValue']; // ISO-8601 string
  if (v.containsKey('nullValue')) return null;
  if (v.containsKey('arrayValue')) {
    final values = ((v['arrayValue'] as Map)['values'] as List?) ?? const [];
    return values.map((e) => decodeValue(Map<String, dynamic>.from(e as Map))).toList();
  }
  if (v.containsKey('mapValue')) {
    final fields = ((v['mapValue'] as Map)['fields'] as Map?) ?? const {};
    return decodeFields(Map<String, dynamic>.from(fields));
  }
  if (v.containsKey('referenceValue')) return v['referenceValue'];
  return null;
}

Map<String, dynamic> decodeFields(Map<String, dynamic> fields) {
  return fields.map(
    (k, v) => MapEntry(k, decodeValue(Map<String, dynamic>.from(v as Map))),
  );
}

// ── Client ─────────────────────────────────────────────────────────────────

class FirebaseRestClient {
  FirebaseRestClient({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  AuthSession? _session;

  /// Called when the session can no longer be refreshed (the UI signs out).
  void Function()? onSessionExpired;

  AuthSession? get session => _session;

  String get _docsRoot =>
      'projects/${FirebaseConfig.projectId}/databases/${FirebaseConfig.databaseId}/documents';
  String get _base => 'https://firestore.googleapis.com/v1/$_docsRoot';

  Map<String, String> _headers({String? token}) => {
        'Content-Type': 'application/json',
        'X-Ios-Bundle-Identifier': FirebaseConfig.bundleId,
        if (token != null) 'Authorization': 'Bearer $token',
      };

  // ── Auth ─────────────────────────────────────────────────────────────

  Future<AuthSession> signIn(String email, String password) async {
    final res = await _send(() => _http.post(
          Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword'
              '?key=${FirebaseConfig.apiKey}'),
          headers: _headers(),
          body: jsonEncode({
            'email': email,
            'password': password,
            'returnSecureToken': true,
          }),
        ));

    if (res.statusCode != 200) {
      throw RestException(_authError(res), status: res.statusCode);
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    _session = AuthSession(
      uid: j['localId'] as String,
      email: (j['email'] ?? email) as String,
      idToken: j['idToken'] as String,
      refreshToken: j['refreshToken'] as String,
      expiresAt: DateTime.now().add(Duration(seconds: int.parse(j['expiresIn'].toString()))),
    );
    return _session!;
  }

  void signOut() {
    _session = null;
  }

  String _authError(http.Response res) {
    String message = '';
    try {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      message = ((j['error'] as Map?)?['message'] ?? '').toString();
    } catch (_) {}
    final m = message.toUpperCase();
    if (m.contains('INVALID_LOGIN_CREDENTIALS') ||
        m.contains('INVALID_PASSWORD') ||
        m.contains('EMAIL_NOT_FOUND') ||
        m.contains('INVALID_EMAIL')) {
      return 'Incorrect email or password.';
    }
    if (m.contains('USER_DISABLED')) return 'This account has been disabled.';
    if (m.contains('TOO_MANY_ATTEMPTS')) return 'Too many attempts. Wait a moment and try again.';
    if (m.contains('API KEY NOT VALID') || m.contains('API_KEY_INVALID')) {
      return 'The API key in this build is not valid. Check FIREBASE_API_KEY (see README.md).';
    }
    if (m.contains('BLOCKED') || m.contains('REFERRER') || m.contains('RESTRICTION')) {
      return 'The API key is restricted and blocks this app. Use the project\'s Web API key '
          'or loosen the restriction (see README.md).';
    }
    if (m.contains('OPERATION_NOT_ALLOWED')) {
      return 'Email/password sign-in is not enabled for this Firebase project.';
    }
    return message.isEmpty ? 'Sign-in failed (${res.statusCode}).' : 'Sign-in failed: $message';
  }

  Future<String> _token() async {
    final s = _session;
    if (s == null) {
      throw RestException('You are signed out.', status: 401, code: 'signed-out');
    }
    if (s.expiresAt.isAfter(DateTime.now().add(const Duration(minutes: 2)))) {
      return s.idToken;
    }
    final res = await _send(() => _http.post(
          Uri.parse('https://securetoken.googleapis.com/v1/token?key=${FirebaseConfig.apiKey}'),
          headers: {'X-Ios-Bundle-Identifier': FirebaseConfig.bundleId},
          body: {'grant_type': 'refresh_token', 'refresh_token': s.refreshToken},
        ));
    if (res.statusCode != 200) {
      _session = null;
      onSessionExpired?.call();
      throw RestException('Your session expired. Please sign in again.',
          status: 401, code: 'session-expired');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    s.idToken = j['id_token'] as String;
    s.refreshToken = (j['refresh_token'] ?? s.refreshToken) as String;
    s.expiresAt = DateTime.now().add(Duration(seconds: int.parse(j['expires_in'].toString())));
    return s.idToken;
  }

  // ── Firestore ────────────────────────────────────────────────────────

  /// Returns null if the document does not exist.
  Future<RestDoc?> getDocument(String path) async {
    final token = await _token();
    final res = await _send(() => _http.get(
          Uri.parse('$_base/$path'),
          headers: _headers(token: token),
        ));
    if (res.statusCode == 404) return null;
    _check(res);
    return _toDoc(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Every document in a collection (follows pagination).
  Future<List<RestDoc>> listDocuments(String collection, {int pageSize = 300, int maxPages = 40}) async {
    final out = <RestDoc>[];
    String? pageToken;
    for (var page = 0; page < maxPages; page++) {
      final token = await _token();
      final uri = Uri.parse('$_base/$collection').replace(queryParameters: {
        'pageSize': '$pageSize',
        if (pageToken != null) 'pageToken': pageToken,
      });
      final res = await _send(() => _http.get(uri, headers: _headers(token: token)));
      _check(res);
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      for (final d in (j['documents'] as List?) ?? const []) {
        out.add(_toDoc(Map<String, dynamic>.from(d as Map)));
      }
      pageToken = j['nextPageToken'] as String?;
      if (pageToken == null || pageToken.isEmpty) break;
    }
    return out;
  }

  Future<List<RestDoc>> queryEquals(String collection, String field, String value, {int limit = 500}) {
    return _runQuery(collection, limit, {
      'fieldFilter': {
        'field': {'fieldPath': field},
        'op': 'EQUAL',
        'value': {'stringValue': value},
      },
    });
  }

  Future<List<RestDoc>> queryIn(String collection, String field, List<String> values, {int limit = 300}) {
    return _runQuery(collection, limit, {
      'fieldFilter': {
        'field': {'fieldPath': field},
        'op': 'IN',
        'value': {
          'arrayValue': {
            'values': [for (final v in values) {'stringValue': v}],
          },
        },
      },
    });
  }

  Future<List<RestDoc>> _runQuery(String collection, int limit, Map<String, dynamic> where) async {
    final token = await _token();
    final res = await _send(() => _http.post(
          Uri.parse('$_base:runQuery'),
          headers: _headers(token: token),
          body: jsonEncode({
            'structuredQuery': {
              'from': [
                {'collectionId': collection},
              ],
              'where': where,
              'limit': limit,
            },
          }),
        ));
    _check(res);
    final out = <RestDoc>[];
    for (final item in jsonDecode(res.body) as List) {
      final doc = (item as Map)['document'];
      if (doc != null) out.add(_toDoc(Map<String, dynamic>.from(doc as Map)));
    }
    return out;
  }

  /// Applies several writes atomically.
  Future<void> commit(List<RestWrite> writes) async {
    final token = await _token();
    final res = await _send(() => _http.post(
          Uri.parse('$_base:commit'),
          headers: _headers(token: token),
          body: jsonEncode({'writes': writes.map(_encodeWrite).toList()}),
        ));
    _check(res);
  }

  Map<String, dynamic> _encodeWrite(RestWrite w) {
    final out = <String, dynamic>{
      'update': {
        'name': '$_docsRoot/${w.path}',
        'fields': w.data.map((k, v) => MapEntry(k, encodeValue(v))),
      },
    };
    if (w.merge) out['updateMask'] = {'fieldPaths': w.data.keys.toList()};
    if (w.serverTimestamps.isNotEmpty) {
      out['updateTransforms'] = [
        for (final f in w.serverTimestamps) {'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'},
      ];
    }
    return out;
  }

  // ── helpers ──────────────────────────────────────────────────────────

  RestDoc _toDoc(Map<String, dynamic> j) {
    final name = (j['name'] ?? '').toString();
    final id = name.contains('/') ? name.substring(name.lastIndexOf('/') + 1) : name;
    final fields = Map<String, dynamic>.from((j['fields'] as Map?) ?? const {});
    return RestDoc(id, decodeFields(fields));
  }

  void _check(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    String message = '';
    String code = '';
    try {
      dynamic j = jsonDecode(res.body);
      if (j is List && j.isNotEmpty) j = j.first;
      final e = (j as Map)['error'];
      if (e is Map) {
        message = (e['message'] ?? '').toString();
        code = (e['status'] ?? '').toString();
      }
    } catch (_) {}

    if (res.statusCode == 401) {
      _session = null;
      onSessionExpired?.call();
      throw RestException('Your session expired. Please sign in again.', status: 401, code: code);
    }
    if (res.statusCode == 403) {
      throw RestException(
        'Permission denied. Check that the Firestore rules are deployed and that this '
        'account has an admins/{uid} document (see README.md).',
        status: 403,
        code: code,
      );
    }
    throw RestException(
      message.isEmpty ? 'Request failed (${res.statusCode}).' : message,
      status: res.statusCode,
      code: code,
    );
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 25));
    } on SocketException {
      throw RestException('No internet connection.', code: 'network');
    } on TimeoutException {
      throw RestException('The server took too long to answer. Try again.', code: 'timeout');
    } on http.ClientException {
      throw RestException('No internet connection.', code: 'network');
    }
  }
}
