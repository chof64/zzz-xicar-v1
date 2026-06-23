import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'config/api_config.dart';

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Values are loaded from .env via --dart-define-from-file.
/// Fallback defaults are provided for backward compatibility.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macOS - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for Windows - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for Linux - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static FirebaseOptions get web => FirebaseOptions(
    apiKey: ApiConfig.FIREBASE_API_KEY,
    appId: ApiConfig.FIREBASE_APP_ID_WEB,
    messagingSenderId: ApiConfig.FIREBASE_MESSAGING_SENDER_ID,
    projectId: ApiConfig.FIREBASE_PROJECT_ID,
    authDomain: ApiConfig.FIREBASE_AUTH_DOMAIN,
    storageBucket: ApiConfig.FIREBASE_STORAGE_BUCKET,
  );

  static FirebaseOptions get android => FirebaseOptions(
    apiKey: ApiConfig.FIREBASE_API_KEY,
    appId: ApiConfig.FIREBASE_APP_ID_ANDROID,
    messagingSenderId: ApiConfig.FIREBASE_MESSAGING_SENDER_ID,
    projectId: ApiConfig.FIREBASE_PROJECT_ID,
    storageBucket: ApiConfig.FIREBASE_STORAGE_BUCKET,
  );

  static FirebaseOptions get ios => FirebaseOptions(
    apiKey: ApiConfig.FIREBASE_API_KEY,
    appId: ApiConfig.FIREBASE_APP_ID_IOS,
    messagingSenderId: ApiConfig.FIREBASE_MESSAGING_SENDER_ID,
    projectId: ApiConfig.FIREBASE_PROJECT_ID,
    storageBucket: ApiConfig.FIREBASE_STORAGE_BUCKET,
  );
}