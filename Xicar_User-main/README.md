# Xicar Taxi - User App 🚖

A modern taxi booking app built with Flutter, featuring Firebase authentication and Mapbox integration.

## ✨ Recent Updates (Oct 2025)

### 🗺️ **Map System Upgraded to Mapbox!**
- ✅ Replaced Google Maps with Mapbox for better performance
- ✅ Fixed center pin - no more moving markers!
- ✅ Real-time location updates as you drag the map
- ✅ Much faster and smoother experience
- ✅ No lag on location selection

### 🔥 **Firebase Integration Complete**
- ✅ Email/Password authentication
- ✅ User profile management
- ✅ Firestore database integration
- ✅ Bytescale for profile image storage

## 🚀 Quick Start

### Prerequisites
- Flutter SDK 3.9.2 or higher
- Firebase project (xicarv2)
- **Mapbox access token** (required!)

### Setup Steps

1. **Clone the repository**
   ```bash
   cd xicar_user
   ```

2. **Install dependencies**
   ```bash
   flutter pub get
   ```

3. **Get Mapbox Token** ⚠️ REQUIRED
   - Go to https://account.mapbox.com/
   - Sign up/login (free!)
   - Copy your public token (starts with `pk.`)
   
4. **Add Mapbox Token**
   
   **Android:** Edit `android/app/src/main/res/values/strings.xml`
   ```xml
   <string name="mapbox_access_token">pk.YOUR_TOKEN_HERE</string>
   ```
   
   **iOS:** Edit `ios/Runner/Info.plist`
   ```xml
   <key>MBXAccessToken</key>
   <string>pk.YOUR_TOKEN_HERE</string>
   ```

5. **Run the app**
   ```bash
   flutter run
   ```

📖 **Detailed setup:** See `MAPBOX_TOKEN_SETUP.md`

## 📱 Features

### User Authentication
- Email/Password login and signup
- Profile creation with photo upload
- Persistent login with SharedPreferences
- Secure Firebase authentication

### Location Selection
- **Mapbox-powered maps** (no more Google Maps!)
- Fixed center pin for easy location selection
- Real-time address lookup as you move the map
- Search locations by name
- Current location detection
- No tapping required - just drag!

### Booking Flow
- Select pickup and destination
- View available drivers
- Real-time booking status
- Clean, modern UI

## 🛠️ Tech Stack

- **Framework:** Flutter 3.9.2
- **Authentication:** Firebase Auth
- **Database:** Cloud Firestore
- **Maps:** Mapbox Maps Flutter
- **Location:** Geolocator, Geocoding
- **Image Storage:** Bytescale
- **State Management:** setState (simple and effective)

## 📁 Project Structure

```
lib/
├── main.dart                    # App entry point
├── map_screen.dart             # Mapbox location selector ✨ NEW!
├── booking_flow_screen.dart    # Booking process
├── auth_wrapper.dart           # Authentication wrapper
├── screens/                    # All screen widgets
│   ├── auth_screen.dart
│   ├── profile_screen.dart
│   └── settings/
└── services/                   # Business logic
    └── auth_service.dart       # Firebase auth + Bytescale
```

## 📚 Documentation

- `SETUP_COMPLETE.md` - Quick start guide
- `MAPBOX_TOKEN_SETUP.md` - Mapbox setup instructions
- `MAP_SCREEN_FIXES.md` - Detailed map improvements
- `FIREBASE_SETUP.md` - Firebase configuration
- `AUTH_FEATURES.md` - Authentication details
- `BOOKING_FEATURES.md` - Booking flow details

## 🎯 How to Use

1. **Sign Up / Login**
   - Create account with email/password
   - Add profile photo (optional)
   - Set up profile information

2. **Book a Ride**
   - Set pickup location (green pin)
   - Set destination (red pin)
   - Confirm booking
   - Wait for driver match

3. **Location Selection**
   - Open map screen
   - Drag map to position center pin
   - Wait 1 second for address
   - Tap "Done" to confirm

## 🐛 Known Issues

- Mapbox token required before first run
- Location permissions must be granted
- Internet required for geocoding

## 🔧 Configuration Files

- `pubspec.yaml` - Dependencies
- `firebase_options.dart` - Firebase config (auto-generated)
- `android/app/build.gradle` - Android config
- `ios/Runner/Info.plist` - iOS config

## 📦 Dependencies

Main packages:
- `mapbox_maps_flutter: ^2.11.0` - Map display
- `firebase_core: ^3.6.0` - Firebase SDK
- `firebase_auth: ^5.3.1` - Authentication
- `cloud_firestore: ^5.4.3` - Database
- `geolocator: ^11.0.0` - GPS location
- `geocoding: ^3.0.0` - Address lookup
- `image_picker: ^1.1.2` - Photo selection
- `shared_preferences: ^2.3.2` - Local storage

## 🌐 Platform Support

| Platform | Status | Notes |
|----------|--------|-------|
| Android | ✅ | Fully supported |
| iOS | ✅ | Fully supported |
| Web | ✅ | Supported |

## 🤝 Contributing

This is a private project. For issues or suggestions, contact the development team.

## 📄 License

Private - All rights reserved

## 🎉 What's New

### v0.1.0 (Oct 2025)
- ✅ Switched to Mapbox (removed Google Maps)
- ✅ Improved location selection UX
- ✅ Added center pin functionality
- ✅ Real-time address updates
- ✅ Better performance and responsiveness
- ✅ Complete Firebase integration
- ✅ User authentication system
- ✅ Profile management

---

**Need help?** Check the documentation files or contact support.
