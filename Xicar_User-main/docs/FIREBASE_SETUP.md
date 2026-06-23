# Firebase Setup Instructions for Xicar Taxi App

## Prerequisites
1. Install Firebase CLI: `npm install -g firebase-tools`
2. Login to Firebase: `firebase login`
3. Install FlutterFire CLI: `dart pub global activate flutterfire_cli`

## Setup Steps

### 1. Create Firebase Project
```bash
# Go to https://console.firebase.google.com/
# Create a new project called "xicarv2"
# Enable Authentication, Firestore, and Storage
```

### 2. Configure FlutterFire
```bash
# Run this command in your project root:
flutterfire configure --project=xicarv2

# This will:
# - Register your app with Firebase
# - Download configuration files
# - Generate lib/firebase_options.dart with actual API keys
```

### 3. Enable Authentication Methods
- Go to Firebase Console > Authentication > Sign-in method
- Enable Email/Password

### 4. Set up Firestore Rules
```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    // Users can read and write their own data
    match /users/{userId} {
      allow read, write: if request.auth != null && request.auth.uid == userId;
    }
    
    // Public read access for driver profiles (for booking)
    match /users/{userId} {
      allow read: if request.auth != null;
    }
  }
}
```

### 5. Set up Storage Rules
```javascript
rules_version = '2';
service firebase.storage {
  match /b/{bucket}/o {
    match /{allPaths=**} {
      allow read, write: if request.auth != null;
    }
  }
}
```

### 6. Bytescale Setup (Optional)
- Sign up at https://www.bytescale.com/
- Get your API key and account ID
- Update `AuthService` with your actual Bytescale credentials

## Firebase Security Setup

### Firestore Structure
```
users/
  {userId}/
    - uid: string
    - email: string
    - fullName: string
    - phoneNumber: string
    - profileImageUrl: string (optional)
    - reviews: array
    - rating: number (default: 0.0)
    - totalRatings: number (default: 0)
    - createdAt: timestamp
    - lastLogin: timestamp
```

### Authentication Flow
1. User signs up with email/password
2. Profile data saved to Firestore
3. Profile image uploaded to Bytescale (if provided)
4. User stays logged in with SharedPreferences
5. Logout clears all local data

## Testing
Run the app and test:
1. Sign up with new account
2. Upload profile picture
3. Sign out and sign back in
4. Verify persistent login

## Production Considerations
1. Update Firestore and Storage rules for production
2. Set up proper Bytescale account with production limits
3. Add proper error handling and validation
4. Implement forgot password functionality
5. Add email verification if required