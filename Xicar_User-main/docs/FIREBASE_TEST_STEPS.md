# Firebase Authentication Testing Guide

## ✅ Test Steps for Sign-In/Sign-Up

### 1. **Test Signup Flow**
- [ ] Open the app
- [ ] Go to Sign Up tab
- [ ] Enter valid details:
  - Full Name: "Test User"
  - Phone: "9123456789"
  - Email: "test@example.com"
  - Password: "TestPassword123"
  - Confirm Password: "TestPassword123"
- [ ] Click "Sign up"
- [ ] **Expected Result:** 
  - Success message appears
  - User is logged in automatically
  - User document is created in Firestore `users` collection

### 2. **Verify Firestore Data**
- [ ] Go to Firebase Console > Firestore Database
- [ ] Check `users` collection
- [ ] Verify user document contains:
  ```
  {
    uid: "firebase-generated-uid",
    email: "test@example.com",
    fullName: "Test User",
    phoneNumber: "+639123456789",
    profileImageUrl: null (or Bytescale URL if configured),
    reviews: [],
    rating: 0.0,
    totalRatings: 0,
    createdAt: [timestamp],
    lastLogin: [timestamp]
  }
  ```

### 3. **Test Login Flow**
- [ ] Sign out from the app (Settings > Logout)
- [ ] Go to Login tab
- [ ] Enter credentials:
  - Email: "test@example.com"
  - Password: "TestPassword123"
- [ ] Click "Login"
- [ ] **Expected Result:**
  - User is logged in successfully
  - `lastLogin` timestamp is updated in Firestore
  - User is taken to main app screen

### 4. **Test Persistent Login**
- [ ] Close the app completely
- [ ] Reopen the app
- [ ] **Expected Result:**
  - User should remain logged in
  - Should go directly to main screen (not auth screen)

### 5. **Test Error Handling**
- [ ] Try logging in with wrong password
  - **Expected:** "Wrong password" error message
- [ ] Try signing up with existing email
  - **Expected:** "Email already in use" error message
- [ ] Try signing up with weak password (< 8 chars)
  - **Expected:** "Password must be at least 8 characters" validation error

## 🔍 Debug Checklist

If sign-in fails, check:

1. **Firebase Console Logs:**
   - Go to Firebase Console > Authentication
   - Check if user was created
   
2. **App Logs:**
   - Look for "Firebase initialized successfully" message
   - Check for any error messages in console

3. **Firestore Rules:**
   - Ensure rules allow authenticated users to read/write

4. **Internet Connection:**
   - Firebase requires active internet connection

5. **Google Services:**
   - Verify `google-services.json` is in `android/app/`
   - Check that project ID matches in all configs

## 📊 Expected Firebase Console State

### Authentication Tab:
- Should show email/password as enabled sign-in method
- Should list test users with their email and UID

### Firestore Tab:
- Should have `users` collection
- Each user document should have UID as document ID
- All required fields should be present

## 🚨 Common Issues & Solutions

### Issue: "Firebase initialization failed"
**Solution:** Check that `google-services.json` is correct and in the right location

### Issue: "User logged in but no Firestore data"
**Solution:** Check Firestore rules allow writes for authenticated users

### Issue: "Profile image not uploading"
**Solution:** This is expected until Bytescale credentials are configured

### Issue: "Can't log in after signup"
**Solution:** Ensure sign-up creates the user document in Firestore
