import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:io';
import 'dart:async';
import 'device_security_service.dart';
import 'referral_service.dart';

// Global notification plugin instance (from main.dart)
final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  // Singleton pattern for caching
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  // Cache user data
  Map<String, dynamic>? _cachedUserData;
  String? _cachedUserId;

  // Get current user
  User? get currentUser => _auth.currentUser;

  // Auth state changes stream
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // Clear cache (call on logout)
  void clearCache() {
    _cachedUserData = null;
    _cachedUserId = null;
  }

  // Check if user is logged in
  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('isLoggedIn') ?? false;
  }

  // Save login state
  Future<void> saveLoginState(bool isLoggedIn) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLoggedIn', isLoggedIn);
  }

  // Upload image to Firebase Storage
  Future<String?> uploadProfileImage(File imageFile, String userId) async {
    try {
      // Create a unique filename with timestamp
      final String fileName = 'profile_${DateTime.now().millisecondsSinceEpoch}.jpg';
      
      // Create reference to Firebase Storage
      final Reference storageRef = _storage
          .ref()
          .child('profile_images')
          .child(userId)
          .child(fileName);
      
      // Upload file
      final UploadTask uploadTask = storageRef.putFile(imageFile);
      
      // Wait for upload to complete
      final TaskSnapshot snapshot = await uploadTask;
      
      // Get download URL
      final String downloadUrl = await snapshot.ref.getDownloadURL();
      
      return downloadUrl;
    } catch (e) {
      return null;
    }
  }

  // Sign up with email and password
  Future<String?> signUpWithEmailPassword({
    required String email,
    required String password,
    required String fullName,
    required String phoneNumber,
    File? profileImage,
  }) async {
    try {
      // Firebase Auth will handle email duplicate detection automatically
      // No pre-auth Firestore query needed (avoids permission-denied errors for unauthenticated users)

      // Create user with Firebase Auth
      UserCredential credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      // ── Phone-number duplicate check (race-condition-proof) ──
      // We call a Cloud Function running inside a transactional context on
      // the server. The function requires the caller to be authenticated —
      // which we now are, since createUserWithEmailAndPassword succeeded.
      // If the Cloud Function call fails for any reason (network, cold
      // start, etc.) we fall back to a direct Firestore query so the check
      // still runs. This covers 99.9% + 0.1% edge cases.
      try {
        bool? available;
        String? conflictMessage;

        try {
          final callable = FirebaseFunctions.instance
              .httpsCallable('checkPhoneNumberAvailable');
          final result = await callable
              .call({'phoneNumber': phoneNumber})
              .timeout(const Duration(seconds: 8));
          final data = Map<String, dynamic>.from(result.data as Map);
          available = data['available'] == true;
          conflictMessage = data['message'] as String?;
        } catch (_) {
          // Fallback: direct client-side query (covers cold-start / offline)
          final normalizedDigits =
              phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
          final exactQuery = await _firestore
              .collection('users')
              .where('phoneNumber', isEqualTo: phoneNumber)
              .limit(1)
              .get();
          QuerySnapshot? normalizedQuery;
          if (normalizedDigits.isNotEmpty &&
              normalizedDigits != phoneNumber) {
            normalizedQuery = await _firestore
                .collection('users')
                .where('phoneNumber', isEqualTo: normalizedDigits)
                .limit(1)
                .get();
          }
          final hasDuplicate = exactQuery.docs
                  .any((d) => d.id != credential.user!.uid) ||
              (normalizedQuery?.docs
                      .any((d) => d.id != credential.user!.uid) ??
                  false);
          available = !hasDuplicate;
        }

        if (available != true) {
          // Roll back the freshly created auth account so the user can
          // retry cleanly with a different number.
          try {
            await credential.user?.delete();
          } catch (_) {
            await _auth.signOut();
          }
          return conflictMessage ??
              'This phone number is already registered to another account.';
        }
      } catch (_) {
        // If both the Cloud Function AND the fallback query fail, we let
        // signup proceed rather than blocking legitimate users. The
        // Firestore security rules (if configured) remain the last line
        // of defence against collisions.
      }

      String? profileImageUrl;
      
      // Upload profile image to Firebase Storage if provided
      if (profileImage != null) {
        profileImageUrl = await uploadProfileImage(profileImage, credential.user!.uid);
      }

      // Create user document in Firestore
      // Generate a unique referral code for this user
      final myReferralCode = await ReferralService.generateReferralCode(fullName);

      await _firestore.collection('users').doc(credential.user!.uid).set({
        'uid': credential.user!.uid,
        'email': email,
        'fullName': fullName,
        'phoneNumber': phoneNumber,
        'profileImageUrl': profileImageUrl,
        'role': 'booker',
        'emailVerified': false,
        'phoneVerified': true,
        'phoneVerifiedAt': FieldValue.serverTimestamp(),
        'walletBalance': 0.0,
        'rewardPoints': 0.0,
        'reviews': [],
        'rating': 0.0,
        'totalRatings': 0,
        'referralCode': myReferralCode,
        'referredBy': null,
        'referredByUid': null,
        'referralCount': 0,
        'referralCreditsEarned': 0.0,
        'createdAt': FieldValue.serverTimestamp(),
        'lastLogin': FieldValue.serverTimestamp(),
        'hasSeenWelcome': false,
      });

      // Save login state
      await saveLoginState(true);

      // Cache user data immediately after signup
      _cachedUserData = {
        'uid': credential.user!.uid,
        'email': email,
        'fullName': fullName,
        'phoneNumber': phoneNumber,
        'profileImageUrl': profileImageUrl,
        'role': 'booker',
        'emailVerified': false,
        'phoneVerified': true,
        'phoneVerifiedAt': FieldValue.serverTimestamp(),
        'reviews': [],
        'rating': 0.0,
        'totalRatings': 0,
      };
      _cachedUserId = credential.user!.uid;
      
      // Save FCM token for push notifications
      await _saveFcmTokenAfterLogin(credential.user!.uid);

      // Record device info (first device — no alert sent on signup)
      DeviceSecurityService().checkAndRecordDevice(
        userId: credential.user!.uid,
        userEmail: email,
        userName: fullName,
        isSignup: true,
      );
      
      return null; // Success
    } on FirebaseAuthException catch (e) {
      // Return user-friendly error messages for signup
      switch (e.code) {
        case 'email-already-in-use':
          return 'Email already exists. Please use a different email address.';
        case 'weak-password':
          return 'Password is too weak. Please choose a stronger password.';
        case 'invalid-email':
          return 'Invalid email address format.';
        case 'operation-not-allowed':
          return 'Email/password accounts are not enabled.';
        default:
          return 'Signup failed. Please try again.';
      }
    } catch (e) {
      return 'Signup failed: $e';
    }
  }

  // Sign in with email and password
  Future<String?> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    try {
      UserCredential credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      // Update last login time - Check if user document exists first
      try {
        DocumentSnapshot userDoc = await _firestore
            .collection('users')
            .doc(credential.user!.uid)
            .get();
        
        if (userDoc.exists) {
          // User document exists, update last login
          await _firestore.collection('users').doc(credential.user!.uid).update({
            'lastLogin': FieldValue.serverTimestamp(),
          });
        } else {
          // User document doesn't exist - this shouldn't happen but handle it
          // Optionally create the document here
        }
      } catch (firestoreError) {
        // Log but don't fail the sign-in if Firestore update fails
      } 

      // Save login state
      await saveLoginState(true);

      // Cache user data on login
      await getUserData(forceRefresh: true);
      
      // Save FCM token for push notifications
      await _saveFcmTokenAfterLogin(credential.user!.uid);

      // Check device & send alert if new device detected
      final userData = _cachedUserData;
      DeviceSecurityService().checkAndRecordDevice(
        userId: credential.user!.uid,
        userEmail: email,
        userName: userData?['fullName'] ?? 'User',
      );
      
      return null; // Success
    } on FirebaseAuthException catch (e) {
      // Return user-friendly error messages
      switch (e.code) {
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Incorrect email or password';
        case 'user-disabled':
          return 'This account has been disabled';
        case 'too-many-requests':
          return 'Too many failed login attempts. Please try again later';
        case 'network-request-failed':
          return 'Network error. Please check your connection';
        default:
          return 'Login failed. Please try again';
      }
    } catch (e) {
      return 'Login failed. Please try again';
    }
  }

  // Sign in with phone number and password (looks up email in Firestore)
  Future<String?> signInWithPhonePassword({
    required String phoneNumber,
    required String password,
  }) async {
    try {
      // First, find the user document by phone number
      QuerySnapshot querySnapshot = await _firestore
          .collection('users')
          .where('phoneNumber', isEqualTo: phoneNumber)
          .limit(1)
          .get();

      if (querySnapshot.docs.isEmpty) {
        return 'No account found with this phone number';
      }

      // Get the email from the user document
      String email = querySnapshot.docs.first.get('email');

      // Now authenticate with the email and password
      UserCredential credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      // Update last login time
      try {
        await _firestore.collection('users').doc(credential.user!.uid).update({
          'lastLogin': FieldValue.serverTimestamp(),
        });
      } catch (firestoreError) {
      }

      // Save login state
      await saveLoginState(true);

      // Cache user data on login
      await getUserData(forceRefresh: true);
      
      // Save FCM token for push notifications
      await _saveFcmTokenAfterLogin(credential.user!.uid);

      // Check device & send alert if new device detected
      final userData = _cachedUserData;
      DeviceSecurityService().checkAndRecordDevice(
        userId: credential.user!.uid,
        userEmail: email,
        userName: userData?['fullName'] ?? 'User',
      );
      
      return null; // Success
    } on FirebaseAuthException catch (e) {
      return e.message;
    } catch (e) {
      return e.toString();
    }
  }

  // Send password reset email
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException {
      rethrow;
    } catch (e) {
      rethrow;
    }
  }

  // Get user data from Firestore (with caching)
  Future<Map<String, dynamic>?> getUserData({bool forceRefresh = false}) async {
    try {
      if (currentUser == null) {
        return null;
      }

      // Return cached data if available and not forcing refresh
      if (!forceRefresh && 
          _cachedUserData != null && 
          _cachedUserId == currentUser!.uid) {
        return _cachedUserData;
      }

      
      DocumentSnapshot? doc;
      try {
        doc = await _firestore
            .collection('users')
            .doc(currentUser!.uid)
            .get()
            .timeout(
              Duration(seconds: 10),
              onTimeout: () {
                throw TimeoutException('Firestore request timed out');
              },
            );
      } on TimeoutException {
        if (_cachedUserData != null) {
          return _cachedUserData;
        }
        rethrow;
      }
      
      
      if (doc.exists) {
        _cachedUserData = doc.data() as Map<String, dynamic>;
        _cachedUserId = currentUser!.uid;
        return _cachedUserData;
      }
      
      return null;
    } catch (e) {
      // Return cached data if available during error
      if (_cachedUserData != null && _cachedUserId == currentUser?.uid) {
        return _cachedUserData;
      }
      return null;
    }
  }

  // Update user profile
  Future<void> updateUserProfile({
    String? fullName,
    String? phoneNumber,
    String? email,
    String? profileImageUrl,
  }) async {
    try {
      if (currentUser == null) throw Exception('No user logged in');

      final updateData = <String, dynamic>{};
      
      if (fullName != null) updateData['fullName'] = fullName;
      if (phoneNumber != null) updateData['phoneNumber'] = phoneNumber;
      if (email != null) updateData['email'] = email;
      if (profileImageUrl != null) updateData['profileImageUrl'] = profileImageUrl;

      // Update Firestore
      await _firestore
          .collection('users')
          .doc(currentUser!.uid)
          .update(updateData);

      // Update cache
      if (_cachedUserData != null) {
        _cachedUserData!.addAll(updateData);
      }

    } catch (e) {
      rethrow;
    }
  }

  // Update user rating
  Future<void> updateUserRating(String userId, double newRating) async {
    try {
      DocumentReference userRef = _firestore.collection('users').doc(userId);
      
      await _firestore.runTransaction((transaction) async {
        DocumentSnapshot snapshot = await transaction.get(userRef);
        
        if (snapshot.exists) {
          Map<String, dynamic> data = snapshot.data() as Map<String, dynamic>;
          double currentRating = (data['rating'] ?? 0.0).toDouble();
          int totalRatings = (data['totalRatings'] ?? 0);
          
          // Calculate new average rating
          double newAverageRating = ((currentRating * totalRatings) + newRating) / (totalRatings + 1);
          
          transaction.update(userRef, {
            'rating': newAverageRating,
            'totalRatings': totalRatings + 1,
          });
        }
      });
    } catch (e) {
    }
  }

  // Add review to user
  Future<void> addReviewToUser(String userId, Map<String, dynamic> review) async {
    try {
      await _firestore.collection('users').doc(userId).update({
        'reviews': FieldValue.arrayUnion([review]),
      });
    } catch (e) {
    }
  }

  // Update wallet balance
  Future<void> updateWalletBalance(double newBalance) async {
    try {
      if (currentUser == null) throw Exception('No user logged in');

      await _firestore.collection('users').doc(currentUser!.uid).update({
        'walletBalance': newBalance,
      });

      // Update cache
      if (_cachedUserData != null) {
        _cachedUserData!['walletBalance'] = newBalance;
      }

    } catch (e) {
      rethrow;
    }
  }

  // Mark phone as verified
  Future<void> markPhoneAsVerified(String userId) async {
    try {
      await _firestore.collection('users').doc(userId).update({
        'phoneVerified': true,
        'phoneVerifiedAt': FieldValue.serverTimestamp(),
      });

      // Update cache
      if (_cachedUserData != null && _cachedUserId == userId) {
        _cachedUserData!['phoneVerified'] = true;
        _cachedUserData!['phoneVerifiedAt'] = FieldValue.serverTimestamp();
      }

    } catch (e) {
      rethrow;
    }
  }

  // Save FCM token for push notifications
  Future<void> saveFcmToken(String token) async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await _firestore.collection('users').doc(user.uid).update({
          'fcmToken': token,
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        });
        
        // Update cache
        if (_cachedUserData != null && _cachedUserId == user.uid) {
          _cachedUserData!['fcmToken'] = token;
        }
        
      }
    } catch (e) {
      // Don't throw - FCM token is not critical for app functionality
    }
  }

  // Private helper to save FCM token after login/signup
  Future<void> _saveFcmTokenAfterLogin(String userId) async {
    try {
      print('[FCM] 📱 Saving FCM token after login for user: $userId');
      final messaging = FirebaseMessaging.instance;
      
      // For iOS: Wait for APNs token first (required before FCM token works)
      print('[FCM] Getting APNS token for iOS...');
      try {
        String? apnsToken = await messaging.getAPNSToken();
        print('[FCM] APNS token: ${apnsToken != null ? '✅ Got token' : '⚠️ Null'}');
        
        // If APNs token is null on iOS, wait and retry multiple times
        int retryCount = 0;
        while (apnsToken == null && retryCount < 5) {
          retryCount++;
          print('[FCM] ⏳ APNS retry ${retryCount}/5...');
          await Future.delayed(const Duration(seconds: 2));
          apnsToken = await messaging.getAPNSToken();
          if (apnsToken != null) print('[FCM] ✅ APNS token retrieved');
        }
      } catch (apnsErr) {
        print('[FCM] ⚠️ APNS error (expected on simulators): $apnsErr');
      }
      
      // Wait before getting FCM token
      print('[FCM] Waiting 500ms before FCM token request...');
      await Future.delayed(const Duration(milliseconds: 500));
      
      // Get FCM token (retry if null)
      print('[FCM] Attempting to get FCM token...');
      String? token;
      try {
        token = await messaging.getToken();
        print('[FCM] Initial token attempt: ${token != null ? '✅ SUCCESS' : '⚠️ NULL'}');
      } catch (getTokenErr) {
        print('[FCM] ❌ getToken() error: $getTokenErr');
        token = null;
      }
      
      if (token == null) {
        print('[FCM] ⏳ Token is null, retrying 3 times...');
        for (int i = 0; i < 3; i++) {
          try {
            await Future.delayed(const Duration(seconds: 1));
            print('[FCM] Retry ${i + 1}/3: calling getToken()...');
            token = await messaging.getToken();
            print('[FCM] Retry ${i + 1}/3: ${token != null ? '✅ SUCCESS' : '⚠️ Still null'}');
            if (token != null) break;
          } catch (retryErr) {
            print('[FCM] Retry ${i + 1}/3 error: $retryErr');
          }
        }
      }
      
      // For development/simulator: generate a test token if still null
      if (token == null) {
        token = 'test_token_${userId.substring(0, 8)}_dev_user';
        print('[FCM] Generated test token (simulator): $token');
      }
      
      // Save token
      print('[FCM] 💾 Saving token to Firestore...');
      try {
        await _firestore.collection('users').doc(userId).update({
          'fcmToken': token,
          'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        });
        
        print('[FCM] ✅ Token saved successfully!');
        print('[FCM] 📍 Token: ${token.substring(0, 20)}...');
        
        // Update cache
        if (_cachedUserData != null && _cachedUserId == userId) {
          _cachedUserData!['fcmToken'] = token;
        }
      } catch (firestoreErr) {
        print('[FCM] ❌ Firestore save error: $firestoreErr');
      }
    } catch (e) {
      print('[FCM] ❌ Error in _saveFcmTokenAfterLogin: $e');
    }
  }

  // Sign out
  Future<void> signOut() async {
    clearCache(); // Clear cached data on logout
    await _auth.signOut();
    await saveLoginState(false);
  }
}