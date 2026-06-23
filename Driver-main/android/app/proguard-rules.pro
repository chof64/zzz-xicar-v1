# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.**  { *; }

# Keep Firebase
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }

# Keep Google Maps
-keep class com.google.android.gms.maps.** { *; }

# Keep Mapbox
-keep class com.mapbox.** { *; }

# Keep freeRASP / Talsec
-keep class com.aheaditec.** { *; }
-keep class com.talsec.** { *; }
-dontwarn com.aheaditec.**
-dontwarn com.talsec.**

# Keep device_info_plus
-keep class dev.fluttercommunity.plus.device_info.** { *; }

# Keep flutter_secure_storage
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# Keep record (audio recording)
-keep class com.llfbandit.record.** { *; }

# Keep mobile_scanner
-keep class dev.steenbakker.mobile_scanner.** { *; }

# Prevent R8 from stripping method channels
-keep class io.flutter.plugin.common.** { *; }
-keep class io.flutter.embedding.** { *; }

# Fix R8 missing Play Core classes (used by Flutter deferred components)
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
-dontwarn com.google.android.play.core.splitcompat.**
