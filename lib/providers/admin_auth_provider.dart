import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

enum AdminAuthStatus { checking, signedOut, notAdmin, admin }

/// Signs the admin in and decides whether the account really is an admin.
///
/// An account is an admin only if a document exists at `admins/{uid}`. That
/// document can be created ONLY from the Firebase console (the Firestore rules in
/// firestore.rules.example forbid client writes to `admins`).
///
/// NOTE: this check only controls what the app SHOWS. The real protection is the
/// Firestore rules, which use the same `admins/{uid}` document — deploy them.
class AdminAuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx',
  );

  AdminAuthStatus _status = AdminAuthStatus.checking;
  String? _email;
  String? _error;
  StreamSubscription<User?>? _sub;

  AdminAuthStatus get status => _status;
  String? get email => _email;
  String? get error => _error;

  AdminAuthProvider() {
    _sub = _auth.authStateChanges().listen(_onUser);
  }

  Future<void> _onUser(User? user) async {
    if (user == null) {
      _status = AdminAuthStatus.signedOut;
      _email = null;
      notifyListeners();
      return;
    }
    _status = AdminAuthStatus.checking;
    _email = user.email;
    _error = null;
    notifyListeners();
    try {
      final doc = await _firestore.collection('admins').doc(user.uid).get();
      _status = doc.exists ? AdminAuthStatus.admin : AdminAuthStatus.notAdmin;
    } catch (e) {
      _status = AdminAuthStatus.notAdmin;
      _error = 'Could not verify admin access: $e';
    }
    notifyListeners();
  }

  Future<bool> signIn(String email, String password) async {
    _error = null;
    notifyListeners();
    try {
      await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
      return true;
    } on FirebaseAuthException catch (e) {
      // macOS keychain quirk: the sign-in can succeed in memory but fail to be
      // remembered. If the user is signed in anyway, carry on (the admin will just
      // have to sign in again next launch).
      if (e.code == 'keychain-error' && _auth.currentUser != null) {
        await _onUser(_auth.currentUser);
        return true;
      }
      _error = _friendly(e);
      notifyListeners();
      return false;
    } catch (e) {
      _error = 'Sign-in failed: $e';
      notifyListeners();
      return false;
    }
  }

  String _friendly(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-email':
        return 'Incorrect email or password.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a moment and try again.';
      case 'network-request-failed':
        return 'No internet connection.';
      case 'keychain-error':
        return 'macOS refused to store the sign-in (keychain error). See README.md, "Keychain".';
      default:
        return e.message ?? 'Sign-in failed (${e.code}).';
    }
  }

  Future<void> signOut() => _auth.signOut();

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
