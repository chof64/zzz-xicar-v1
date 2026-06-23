import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'screens/auth_screen.dart';
import 'screens/privacy_consent_screen.dart';
import 'main.dart';

// AuthWrapper to handle authentication state and privacy consent

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isCheckingConsent = true;
  bool _hasAcceptedPrivacy = false;
  bool _isLoading = true;
  bool _isLoggedIn = false;
  StreamSubscription<User?>? _authSubscription;
  
  // Cache the MainScreen to prevent recreation on auth state changes
  MainScreen? _mainScreen;

  @override
  void initState() {
    super.initState();
    _checkPrivacyConsent();
    _initAuthListener();
  }
  
  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
  
  void _initAuthListener() {
    // Get initial auth state immediately
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      _isLoggedIn = true;
      _mainScreen = const MainScreen();
    }
    _isLoading = false;
    
    // Listen to auth state changes
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((User? user) {
      final wasLoggedIn = _isLoggedIn;
      final nowLoggedIn = user != null;
      
      
      // Always update state when login status changes
      if (wasLoggedIn != nowLoggedIn) {
        if (mounted) {
          setState(() {
            _isLoggedIn = nowLoggedIn;
            _isLoading = false;
            // Create MainScreen only once when user logs in
            if (nowLoggedIn && _mainScreen == null) {
              _mainScreen = const MainScreen();
            }
            // Clear cached screen on logout
            if (!nowLoggedIn) {
              _mainScreen = null;
            }
          });
        }
      }
    });
  }

  Future<void> _checkPrivacyConsent() async {
    final prefs = await SharedPreferences.getInstance();
    final hasAccepted = prefs.getBool('privacy_consent_accepted') ?? false;
    
    setState(() {
      _hasAcceptedPrivacy = hasAccepted;
      _isCheckingConsent = false;
    });
  }

  void _onPrivacyAccepted() {
    setState(() {
      _hasAcceptedPrivacy = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Show loading while checking consent
    if (_isCheckingConsent) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    // Show privacy consent screen if not yet accepted
    if (!_hasAcceptedPrivacy) {
      return PrivacyConsentScreen(onAccept: _onPrivacyAccepted);
    }

    // Show loading indicator while checking auth state
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }
    
    // If user is logged in, show cached main screen (prevents recreation on token refresh)
    if (_isLoggedIn) {
      return _mainScreen ?? const MainScreen();
    }
    
    // If user is not logged in, show auth screen
    return const AuthScreen();
  }
}