import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../models/subscription_model.dart';

/// One row of the Users screen.
class AdminUserSummary {
  final String uid;
  final String email;
  final bool isSubscribed;
  final SubscriptionTier tier;
  final int maxCameras;
  final DateTime? expiryDate;

  AdminUserSummary({
    required this.uid,
    required this.email,
    required this.isSubscribed,
    required this.tier,
    required this.maxCameras,
    required this.expiryDate,
  });

  bool get isExpired => expiryDate != null && expiryDate!.isBefore(DateTime.now());

  /// Active = flagged subscribed, on a paid plan, and not past its expiry.
  bool get isActive => isSubscribed && tier != SubscriptionTier.free && !isExpired;

  factory AdminUserSummary.fromDoc(String uid, Map<String, dynamic> data) {
    final tierIndex = (data['subscriptionTier'] ?? 0) as num;
    DateTime? expiry;
    final rawExpiry = data['subscriptionExpiry'];
    if (rawExpiry is String) {
      expiry = DateTime.tryParse(rawExpiry);
    } else if (rawExpiry is Timestamp) {
      expiry = rawExpiry.toDate();
    }
    return AdminUserSummary(
      uid: uid,
      email: (data['email'] ?? data['userEmail'] ?? 'Unknown').toString(),
      isSubscribed: (data['isSubscribed'] ?? false) == true,
      tier: SubscriptionTier.values[
          tierIndex.toInt().clamp(0, SubscriptionTier.values.length - 1)],
      maxCameras: ((data['maxCameras'] ?? 0) as num).toInt(),
      expiryDate: expiry,
    );
  }
}

/// Everything the admin console does: watch payment requests, confirm them, and
/// activate / deactivate accounts by hand.
///
/// SECURITY: this reads and writes across ALL users. The app only SHOWS this to
/// accounts listed in `admins/{uid}`, but that is a convenience — the Firestore
/// security rules (firestore.rules.example) are what actually stop anyone else.
class AdminProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx',
  );

  List<AdminUserSummary> _users = [];
  List<PaymentRequestModel> _pending = [];
  List<PaymentRequestModel> _history = [];
  bool _usersLoaded = false;
  bool _historyLoaded = false;
  String? _error;
  final Set<String> _busy = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _pendingSub;

  List<AdminUserSummary> get users => _users;
  List<PaymentRequestModel> get pendingRequests => _pending;
  List<PaymentRequestModel> get history => _history;
  int get pendingCount => _pending.length;
  bool get usersLoaded => _usersLoaded;
  bool get historyLoaded => _historyLoaded;

  /// True while an action on this request/user id is in flight.
  bool isBusy(String id) => _busy.contains(id);

  /// Returns the last error once, then clears it (for showing in a snackbar).
  String? takeError() {
    final e = _error;
    _error = null;
    return e;
  }

  // ── Lifecycle ────────────────────────────────────────────────────────────

  /// Starts the live pending-payments listener and loads users + history.
  void start() {
    if (_pendingSub != null) return;
    _pendingSub = _firestore
        .collection('paymentRequests')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snap) {
      _pending = _parseRequests(snap.docs)
        ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
      notifyListeners();
    }, onError: (e) {
      _error = 'Could not load payments: $e';
      notifyListeners();
    });
    loadHistory();
    loadUsers();
  }

  /// Stops listening and forgets everything (on sign-out).
  void stop() {
    _pendingSub?.cancel();
    _pendingSub = null;
    _users = [];
    _pending = [];
    _history = [];
    _usersLoaded = false;
    _historyLoaded = false;
    _busy.clear();
  }

  // ── Loading ──────────────────────────────────────────────────────────────

  Future<void> loadUsers() async {
    try {
      final snap = await _firestore.collection('users').get();
      _users = snap.docs
          .map((d) => AdminUserSummary.fromDoc(d.id, Map<String, dynamic>.from(d.data())))
          .toList();
    } catch (e) {
      _error = 'Could not load users: $e';
    }
    _usersLoaded = true;
    notifyListeners();
  }

  Future<void> loadHistory() async {
    try {
      final snap = await _firestore
          .collection('paymentRequests')
          .where('status', whereIn: ['approved', 'rejected']).get();
      _history = _parseRequests(snap.docs)
        ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
      if (_history.length > 150) _history = _history.sublist(0, 150);
    } catch (e) {
      _error = 'Could not load payment history: $e';
    }
    _historyLoaded = true;
    notifyListeners();
  }

  List<PaymentRequestModel> _parseRequests(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final out = <PaymentRequestModel>[];
    for (final d in docs) {
      try {
        final data = Map<String, dynamic>.from(d.data());
        for (final key in const ['requestedAt', 'resolvedAt']) {
          final v = data[key];
          if (v is Timestamp) data[key] = v.toDate().toIso8601String();
        }
        data['id'] = data['id'] ?? d.id;
        out.add(PaymentRequestModel.fromJson(data));
      } catch (_) {
        // One malformed request shouldn't hide the others.
      }
    }
    return out;
  }

  /// Email for a user id, using the payment requests when the user document has none.
  String emailFor(AdminUserSummary u) {
    if (u.email != 'Unknown') return u.email;
    for (final r in [..._pending, ..._history]) {
      if (r.userId == u.uid && r.userEmail.isNotEmpty) return r.userEmail;
    }
    return 'Unknown';
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  /// Confirms a payment: activates the plan AND marks the request approved in ONE
  /// atomic write, so a request can never be "approved" without the account having
  /// been activated (or the reverse). Returns the new expiry, or null on failure.
  Future<DateTime?> approveRequest(PaymentRequestModel request, {required String adminLabel}) {
    return _activate(
      userId: request.userId,
      tier: request.tier,
      paymentMethod: 'bank_transfer',
      requestId: request.id,
      adminLabel: adminLabel,
    );
  }

  /// Activates a plan for a user without a payment request (manual activation).
  Future<DateTime?> activateUser(String userId, SubscriptionTier tier, {required String adminLabel}) {
    return _activate(
      userId: userId,
      tier: tier,
      paymentMethod: 'manual',
      adminLabel: adminLabel,
    );
  }

  Future<DateTime?> _activate({
    required String userId,
    required SubscriptionTier tier,
    required String paymentMethod,
    required String adminLabel,
    String? requestId,
  }) async {
    final busyKey = requestId ?? userId;
    if (_busy.contains(busyKey)) return null;
    _busy.add(busyKey);
    notifyListeners();

    try {
      final userRef = _firestore.collection('users').doc(userId);
      final userSnap = await userRef.get();
      final userData = userSnap.data() ?? <String, dynamic>{};

      var subscription = SubscriptionModel.fromTier(
        userId: userId,
        tier: tier,
        paymentMethod: paymentMethod,
      );

      // Renewing the SAME plan while it is still running adds a new period on top
      // of the days that are left, instead of throwing those days away.
      final rawExpiry = userData['subscriptionExpiry'];
      final sameTier = userData['subscriptionTier'] == tier.index;
      final running = userData['isSubscribed'] == true;
      if (running && sameTier && rawExpiry is String) {
        final current = DateTime.tryParse(rawExpiry);
        if (current != null && current.isAfter(DateTime.now())) {
          final period = SubscriptionModel.tierDuration[tier] ?? const Duration(days: 30);
          subscription = SubscriptionModel(
            id: subscription.id,
            userId: userId,
            tier: tier,
            maxCameras: subscription.maxCameras,
            amount: subscription.amount,
            purchaseDate: subscription.purchaseDate,
            expiryDate: current.add(period),
            status: 'active',
            paymentMethod: paymentMethod,
          );
        }
      }

      final batch = _firestore.batch();
      final subJson = subscription.toJson()..['activatedBy'] = adminLabel;
      batch.set(_firestore.collection('subscriptions').doc(subscription.id), subJson);
      batch.set(
        userRef,
        {
          'currentSubscriptionId': subscription.id,
          'subscriptionTier': tier.index,
          'maxCameras': subscription.maxCameras,
          'subscriptionExpiry': subscription.expiryDate.toIso8601String(),
          'isSubscribed': true,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      if (requestId != null) {
        batch.set(
          _firestore.collection('paymentRequests').doc(requestId),
          {
            'status': 'approved',
            'resolvedAt': FieldValue.serverTimestamp(),
            'resolvedBy': adminLabel,
          },
          SetOptions(merge: true),
        );
      }
      await batch.commit();

      _busy.remove(busyKey);
      await Future.wait([loadUsers(), loadHistory()]);
      return subscription.expiryDate;
    } catch (e) {
      _error = 'Could not activate the account: $e';
      _busy.remove(busyKey);
      notifyListeners();
      return null;
    }
  }

  /// Rejects a payment request (the payment could not be confirmed).
  Future<bool> rejectRequest(PaymentRequestModel request, {required String adminLabel}) async {
    if (_busy.contains(request.id)) return false;
    _busy.add(request.id);
    notifyListeners();
    try {
      await _firestore.collection('paymentRequests').doc(request.id).set({
        'status': 'rejected',
        'resolvedAt': FieldValue.serverTimestamp(),
        'resolvedBy': adminLabel,
      }, SetOptions(merge: true));
      _busy.remove(request.id);
      await loadHistory();
      return true;
    } catch (e) {
      _error = 'Could not reject the request: $e';
      _busy.remove(request.id);
      notifyListeners();
      return false;
    }
  }

  /// Switches a user's plan off. They are locked out of the app until a plan is
  /// activated again (there is no free plan to fall back to).
  Future<bool> deactivateUser(String userId) async {
    if (_busy.contains(userId)) return false;
    _busy.add(userId);
    notifyListeners();
    try {
      await _firestore.collection('users').doc(userId).set({
        'isSubscribed': false,
        'subscriptionTier': SubscriptionTier.free.index,
        'maxCameras': 0,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      _busy.remove(userId);
      await loadUsers();
      return true;
    } catch (e) {
      _error = 'Could not deactivate the account: $e';
      _busy.remove(userId);
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _pendingSub?.cancel();
    super.dispose();
  }
}
