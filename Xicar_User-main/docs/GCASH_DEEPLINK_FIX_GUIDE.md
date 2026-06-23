# GCash/Maya Deep Link Fix Guide

This guide documents the changes needed to fix GCash and Maya deep links not opening from WebView in a Flutter app.

---

## Problem

When users click "Open in GCash" or "Open in Maya" button inside the payment WebView, the app doesn't open. The deep links (`gcash://...` or `paymaya://...`) are not being handled properly.

---

## Solution Overview

Three changes are required:

1. **iOS Info.plist** - Add URL schemes to query
2. **WebView Navigation Delegate** - Handle deep link URLs
3. **JavaScript Injection** - Intercept button clicks in WebView

---

## Step 1: Update iOS Info.plist

Add `LSApplicationQueriesSchemes` to allow iOS to query if GCash/Maya apps are installed.

**File:** `ios/Runner/Info.plist`

Add this inside the `<dict>` tag (before the closing `</dict>`):

```xml
<key>LSApplicationQueriesSchemes</key>
<array>
    <string>gcash</string>
    <string>paymaya</string>
    <string>maya</string>
    <string>itms-apps</string>
</array>
```

---

## Step 2: Update WebView Controller

Replace your WebView setup with this enhanced version that handles deep links:

```dart
// Helper function to launch deep links
Future<void> _launchDeepLink(String deepLinkUrl) async {
  print('🚀 Attempting to launch deep link: $deepLinkUrl');
  try {
    final uri = Uri.parse(deepLinkUrl);
    final canLaunch = await canLaunchUrl(uri);
    print('📱 Can launch $deepLinkUrl: $canLaunch');
    
    if (canLaunch) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      print('✅ Successfully launched external app');
    } else {
      print('❌ Cannot launch URL: $deepLinkUrl');
      // Try alternative launch modes
      try {
        await launchUrl(uri, mode: LaunchMode.externalNonBrowserApplication);
        print('✅ Launched with alternative mode');
      } catch (e2) {
        print('❌ Alternative launch also failed: $e2');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Please install GCash/Maya app to continue'),
            backgroundColor: Colors.orange,
            action: SnackBarAction(
              label: 'OK',
              onPressed: () {},
              textColor: Colors.white,
            ),
          ),
        );
      }
    }
  } catch (e) {
    print('❌ Error launching URL: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Could not open payment app. Please try again.'),
        backgroundColor: Colors.red,
      ),
    );
  }
}

webViewController = WebViewController()
  ..setJavaScriptMode(JavaScriptMode.unrestricted)
  // Add JavaScript channel to receive deep links from injected JS
  ..addJavaScriptChannel(
    'FlutterDeepLink',
    onMessageReceived: (JavaScriptMessage message) async {
      print('📩 Received deep link from JS: ${message.message}');
      await _launchDeepLink(message.message);
    },
  )
  ..setNavigationDelegate(
    NavigationDelegate(
      onNavigationRequest: (NavigationRequest request) async {
        print('🔗 Navigation request: ${request.url}');
        
        // Handle deep links for GCash, Maya, and other payment apps
        final lowerUrl = request.url.toLowerCase();
        
        if (request.url.startsWith('gcash://') || 
            request.url.startsWith('paymaya://') ||
            request.url.startsWith('maya://') ||
            request.url.startsWith('intent://') ||
            lowerUrl.contains('gcash://') ||
            lowerUrl.contains('paymaya://') ||
            lowerUrl.contains('maya://') ||
            request.url.contains('apps.apple.com') ||
            request.url.contains('play.google.com')) {
          
          print('🚀 Attempting to launch external app: ${request.url}');
          
          // Extract actual deep link if it's in a parameter
          String deepLinkUrl = request.url;
          if (lowerUrl.contains('gcash://') && !request.url.startsWith('gcash://')) {
            final match = RegExp(r'(gcash://[^&\s]+)').firstMatch(request.url);
            if (match != null) {
              deepLinkUrl = Uri.decodeComponent(match.group(1)!);
            }
          } else if ((lowerUrl.contains('paymaya://') || lowerUrl.contains('maya://')) && 
                     !request.url.startsWith('paymaya://') && !request.url.startsWith('maya://')) {
            final match = RegExp(r'((?:paymaya|maya)://[^&\s]+)').firstMatch(request.url);
            if (match != null) {
              deepLinkUrl = Uri.decodeComponent(match.group(1)!);
            }
          }
          
          await _launchDeepLink(deepLinkUrl);
          return NavigationDecision.prevent;
        }
        
        return NavigationDecision.navigate;
      },
      onPageStarted: (String url) {
        print('📄 Page started: $url');
        // Handle success/failure URLs here if needed
      },
      onPageFinished: (String url) {
        // Inject JavaScript to intercept deep link clicks
        webViewController.runJavaScript('''
          (function() {
            console.log('Injecting deep link interceptor...');
            
            // Override window.open
            window.open = function(url) {
              console.log('window.open intercepted: ' + url);
              if (url && (url.startsWith('gcash://') || url.startsWith('paymaya://') || url.startsWith('maya://'))) {
                window.FlutterDeepLink.postMessage(url);
                return null;
              }
              return null;
            };
            
            // Intercept all link clicks
            document.addEventListener('click', function(e) {
              var target = e.target;
              while (target && target.tagName !== 'A') {
                target = target.parentElement;
              }
              if (target && target.href) {
                var href = target.href;
                console.log('Link clicked: ' + href);
                if (href.startsWith('gcash://') || href.startsWith('paymaya://') || href.startsWith('maya://')) {
                  e.preventDefault();
                  e.stopPropagation();
                  console.log('Sending to Flutter: ' + href);
                  window.FlutterDeepLink.postMessage(href);
                  return false;
                }
              }
            }, true);
            
            // Also intercept buttons with onclick handlers
            document.addEventListener('click', function(e) {
              var target = e.target;
              while (target && target.tagName !== 'BUTTON') {
                target = target.parentElement;
              }
              if (target) {
                var onclickAttr = target.getAttribute('onclick');
                if (onclickAttr) {
                  var match = onclickAttr.match(/(gcash|paymaya|maya):\\/\\/[^'"\\s]+/i);
                  if (match) {
                    e.preventDefault();
                    e.stopPropagation();
                    console.log('Button click intercepted, sending to Flutter: ' + match[0]);
                    window.FlutterDeepLink.postMessage(match[0]);
                    return false;
                  }
                }
              }
            }, true);
            
            console.log('Deep link interceptor installed');
          })();
        ''');
      },
    ),
  )
  ..loadRequest(Uri.parse(paymentUrl));
```

---

## Step 3: Required Imports

Make sure you have these imports at the top of your file:

```dart
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
```

And in `pubspec.yaml`:

```yaml
dependencies:
  url_launcher: ^6.2.5
  webview_flutter: ^4.7.0
```

---

## How It Works

### 1. Navigation Delegate
- Intercepts URL navigation requests
- Detects `gcash://`, `paymaya://`, `maya://` schemes
- Extracts deep links from URL parameters if encoded
- Launches external app using `url_launcher`

### 2. JavaScript Channel
- Creates a bridge between WebView JavaScript and Flutter
- Named `FlutterDeepLink` - can be called from JS

### 3. JavaScript Injection
- Runs when page finishes loading
- Overrides `window.open()` to catch deep links
- Adds click listeners on `<a>` tags and `<button>` elements
- Sends intercepted deep links to Flutter via the channel

---

## Testing

### On Simulator (Expected Behavior)
```
flutter: 🔗 Navigation request: gcash://...
flutter: 🚀 Attempting to launch deep link: gcash://...
flutter: 📱 Can launch gcash://...: false
flutter: ❌ Cannot launch URL: gcash://...
flutter: ✅ Launched with alternative mode
```

### On Real Device with GCash Installed
- GCash app opens automatically
- Payment confirmation screen shows
- User completes payment in GCash
- Returns to app

---

## Troubleshooting

### Deep link not opening
1. Check `Info.plist` has `LSApplicationQueriesSchemes`
2. Verify URL scheme is correct (`gcash://` not `https://`)
3. Check console logs for the URL being attempted

### "Cannot launch URL" error
- App is not installed on device
- URL scheme is incorrect
- Missing `LSApplicationQueriesSchemes` entry

### Button click not intercepted
- JavaScript injection might fail - check console
- The button might use a different method (not `onclick` or `href`)
- Try adding more specific selectors in the JS injection

---

## Android Considerations

For Android, add these to `AndroidManifest.xml`:

```xml
<queries>
    <package android:name="com.globe.gcash.android" />
    <package android:name="com.paymaya" />
    <intent>
        <action android:name="android.intent.action.VIEW" />
        <data android:scheme="gcash" />
    </intent>
    <intent>
        <action android:name="android.intent.action.VIEW" />
        <data android:scheme="paymaya" />
    </intent>
</queries>
```

---

## Summary

| Component | Purpose |
|-----------|---------|
| `Info.plist` | Allow iOS to check if payment apps exist |
| `NavigationDelegate` | Intercept URL navigations |
| `JavaScriptChannel` | Bridge JS to Flutter |
| `runJavaScript` | Intercept button/link clicks |
| `url_launcher` | Open external apps |

---

*Last updated: January 17, 2026*
