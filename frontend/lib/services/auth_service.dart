import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class AuthService extends ChangeNotifier {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // State variables that the UI watches
  bool _isLoading = false;
  String? _errorMessage;

  // Getters
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  User? get currentUser => _auth.currentUser;
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // ---------------------------------------------------
  // UTILITY METHODS (Added this to fix your error)
  // ---------------------------------------------------
  Future<String?> getIdToken() async {
    // forceRefresh: true ensures we get a fresh token if the old one expired
    return await _auth.currentUser?.getIdToken(true);
  }

  // ---------------------------------------------------
  // SIGN IN
  // ---------------------------------------------------
  Future<bool> signIn(String email, String password) async {
    return _performAuthAction(() async {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    });
  }

  // ---------------------------------------------------
  // SIGN UP
  // ---------------------------------------------------
  Future<bool> signUp(String email, String password, String name) async {
    return _performAuthAction(() async {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email, 
        password: password
      );
      // Update the display name immediately
      await cred.user?.updateDisplayName(name);
      await cred.user?.reload(); // Refresh to ensure name is available
    });
  }

  // ---------------------------------------------------
  // SIGN OUT
  // ---------------------------------------------------
  Future<void> signOut() async {
    await _auth.signOut();
    notifyListeners();
  }

  // ---------------------------------------------------
  // HELPER FUNCTIONS (The "Engine" of the service)
  // ---------------------------------------------------
  
  // This wrapper handles the loading state and error catching for us
  Future<bool> _performAuthAction(Future<void> Function() action) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners(); // Tell UI to show spinner

      await action(); // Run the actual Firebase code

      _isLoading = false;
      notifyListeners(); // Tell UI to stop spinner
      return true; // Success!

    } on FirebaseAuthException catch (e) {
      _errorMessage = _getFriendlyErrorMessage(e.code);
      _isLoading = false;
      notifyListeners(); // Tell UI to show error
      return false; // Failed

    } catch (e) {
      _errorMessage = 'An unexpected error occurred. Please try again.';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  String _getFriendlyErrorMessage(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'That email is already registered.';
      case 'user-not-found':
        return 'No user found with that email.';
      case 'wrong-password':
        return 'Incorrect password.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'weak-password':
        return 'The password is too weak.';
      default:
        return 'Authentication failed ($code).';
    }
  }
}