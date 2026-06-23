# Fix: Firestore `permission-denied` During OTP Login

## The Problem

When logging in with OTP verification, the app queries Firestore **before** the user is signed in with Firebase Auth. Since Firestore rules require `request.auth != null`, the query fails:

```
❌ Login error: [cloud_firestore/permission-denied] 
The caller does not have permission to execute the specified operation.
```

## Why It Happens

Typical broken flow:

```
1. User enters phone + email + password
2. OTP verified ✅
3. ❌ Query Firestore to check user data    ← NOT SIGNED IN YET
4. Sign in with Firebase Auth
5. Navigate to home
```

Step 3 fails because `request.auth` is `null` — the user hasn't signed in yet.

## The Fix

**Sign in with Firebase Auth FIRST, then query Firestore.**

If any post-auth security check fails (e.g. phone number mismatch), sign out immediately.

### Fixed flow:

```
1. User enters phone + email + password
2. OTP verified ✅
3. Sign in with Firebase Auth ← DO THIS FIRST
4. ✅ Query Firestore (now authenticated)
5. If security check fails → sign out + show error
6. Navigate to home
```

## Code Fix

### ❌ BEFORE (Broken)

```dart
if (isVerified) {
  final email = _emailController.text.trim();
  
  // ❌ This fails — not signed in yet!
  final userQuery = await FirebaseFirestore.instance
      .collection('users')  // or 'riders', 'drivers', etc.
      .where('email', isEqualTo: email)
      .limit(1)
      .get();
  
  // ... check user data ...
  
  // Sign in AFTER the query — too late!
  final result = await _authService.signInWithEmailPassword(
    email: email,
    password: _passwordController.text,
  );
}
```

### ✅ AFTER (Fixed)

```dart
if (isVerified) {
  final email = _emailController.text.trim();
  
  // ✅ Sign in FIRST
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('just_logged_in', true);
  
  final result = await _authService.signInWithEmailPassword(
    email: email,
    password: _passwordController.text,
  );

  if (result != null) {
    // Login failed (wrong password, account not found, etc.)
    await prefs.setBool('just_logged_in', false);
    if (mounted) {
      setState(() => _isLoading = false);
    }
    _showErrorSnackBar(result);
    return;
  }
  
  // ✅ NOW query Firestore — we're authenticated
  try {
    final userQuery = await FirebaseFirestore.instance
        .collection('users')  // or 'riders', 'drivers', etc.
        .where('email', isEqualTo: email)
        .limit(1)
        .get();
    
    if (userQuery.docs.isNotEmpty) {
      final userData = userQuery.docs.first.data();
      final accountPhone = userData['phoneNumber'] as String?;
      
      // Security check: phone must match
      if (accountPhone != null && accountPhone != phoneNumber) {
        // ❌ Mismatch — sign out and block
        await FirebaseAuth.instance.signOut();
        await prefs.setBool('just_logged_in', false);
        if (mounted) {
          setState(() => _isLoading = false);
        }
        _showErrorSnackBar('Phone number does not match this account');
        return;
      }
    }
  } catch (e) {
    // If Firestore lookup fails, still allow login
    print('⚠️ Phone verification check failed: $e');
  }
  
  // ✅ Success — navigate to home
  if (mounted) {
    setState(() => _isLoading = false);
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
  }
}
```

## Key Points

1. **Always authenticate before querying Firestore** — Firestore rules block unauthenticated reads
2. **If a post-auth check fails, sign out** — `await FirebaseAuth.instance.signOut()`
3. **Make sure `firebase_auth` is imported** — `import 'package:firebase_auth/firebase_auth.dart';`
4. **Wrap Firestore queries in try/catch** — don't let a secondary check crash the login flow

## Required Import

If you get `The getter 'FirebaseAuth' isn't defined`, add this import at the top of the file:

```dart
import 'package:firebase_auth/firebase_auth.dart';
```

## Applies To

- **User app** (`lib/screens/auth_screen.dart`) — ✅ Already fixed
- **Driver app** — Apply the same pattern to `_handleLogin` or equivalent
- Any screen that queries Firestore during a login/signup flow
