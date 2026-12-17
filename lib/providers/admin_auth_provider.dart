import 'package:flutter/foundation.dart';
import '../services/firebase_rest.dart';

enum AdminAuthStatus { checking, signedOut, notAdmin, admin }

/// Signs the admin in and decides whether the account really is an admin.
///
/// An account is an admin only if a document exists at `admins/{uid}`. That
/// document can be created ONLY from the Firebase console (the Firestore rules in
/// firestore.rules.example forbid client writes to `admins`).
///
/// NOTE: this check only controls what the app SHOWS. The real protection is the
/// Firestore rules, which use the same `admins/{uid}` document — deploy them.
///
/// The session lives in memory only, so the admin signs in each time the app opens
/// (see firebase_rest.dart for why nothing is stored in the macOS keychain).
class AdminAuthProvider extends ChangeNotifier {
  AdminAuthProvider(this._client) {
    _client.onSessionExpired = _handleSessionExpired;
  }

  final FirebaseRestClient _client;

  AdminAuthStatus _status = AdminAuthStatus.signedOut;
  String? _email;
  String? _error;

  AdminAuthStatus get status => _status;
  String? get email => _email;
  String? get error => _error;

  Future<bool> signIn(String email, String password) async {
    _error = null;
    notifyListeners();
    try {
      final session = await _client.signIn(email.trim(), password);
      _email = session.email;
      _status = AdminAuthStatus.checking;
      notifyListeners();

      final doc = await _client.getDocument('admins/${session.uid}');
      _status = doc != null ? AdminAuthStatus.admin : AdminAuthStatus.notAdmin;
      notifyListeners();
      return doc != null;
    } on RestException catch (e) {
      if (_client.session != null && e.permissionDenied) {
        // Signed in, but the rules would not let us read admins/{uid}.
        _status = AdminAuthStatus.notAdmin;
        _error = e.message;
      } else {
        _client.signOut();
        _status = AdminAuthStatus.signedOut;
        _email = null;
        _error = e.message;
      }
      notifyListeners();
      return false;
    } catch (e) {
      _client.signOut();
      _status = AdminAuthStatus.signedOut;
      _email = null;
      _error = 'Sign-in failed: $e';
      notifyListeners();
      return false;
    }
  }

  void _handleSessionExpired() {
    _status = AdminAuthStatus.signedOut;
    _email = null;
    _error = 'Your session expired. Please sign in again.';
    notifyListeners();
  }

  Future<void> signOut() async {
    _client.signOut();
    _status = AdminAuthStatus.signedOut;
    _email = null;
    _error = null;
    notifyListeners();
  }
}
