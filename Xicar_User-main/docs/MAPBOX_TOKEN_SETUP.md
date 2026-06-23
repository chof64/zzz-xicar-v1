# Mapbox Access Token Setup

## Important: Add Your Mapbox Access Token

The app now uses **Mapbox** for maps (not Google Maps). You need to add your Mapbox access token to run the app.

### 1. Get Your Mapbox Access Token

1. Go to https://account.mapbox.com/
2. Sign up or log in
3. Go to "Access Tokens" page
4. Copy your **default public token** (starts with `pk.`)

### 2. Add Token for Android

Create or edit the file: `android/app/src/main/res/values/strings.xml`

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="mapbox_access_token">YOUR_MAPBOX_ACCESS_TOKEN_HERE</string>
</resources>
```

Replace `YOUR_MAPBOX_ACCESS_TOKEN_HERE` with your actual token.

### 3. Add Token for iOS

Edit `ios/Runner/Info.plist` and add:

```xml
<key>MBXAccessToken</key>
<string>YOUR_MAPBOX_ACCESS_TOKEN_HERE</string>
```

### 4. Download Dependencies

```bash
flutter pub get
```

### 5. Run the App

```bash
flutter run
```

## Features Implemented

✅ **Mapbox map** with center pin (no more moving markers!)  
✅ **Real-time location updates** as you move the map  
✅ **Debounced address lookup** (1 second after you stop moving)  
✅ **Search location** by address  
✅ **Current location button**  
✅ **Green pin for pickup**, **Red pin for destination**  
✅ **No lag** - Mapbox is much faster than Google Maps!

## How It Works

1. When you open pickup/destination screen, a **fixed pin** appears in the center
2. Move the map around - the pin stays in the center
3. Stop moving - after 1 second, the address updates automatically
4. Press "Done" to confirm the location

**No need to tap the map!** Just move it until the pin is where you want. 🎯

## Why Mapbox?

- **Faster** - No lag, smooth animations
- **Free tier** - 50,000 map loads/month free
- **Better styling** - More map styles available
- **Better performance** - Especially on lower-end devices
- **No Google Maps API key needed!**

## Troubleshooting

### "Map not loading"
- Make sure you added the Mapbox access token correctly
- Check that the token is valid and not expired
- Restart the app after adding the token

### "Location not updating"
- Make sure location permissions are granted
- Check that location services are enabled on device

### "Search not working"
- This uses the `geocoding` package, not Mapbox Geocoding API
- It should work without additional setup
- If it fails, check your internet connection

## Map Styles

You can change the map style in `lib/map_screen.dart` line 223:

```dart
styleUri: MapboxStyles.MAPBOX_STREETS,  // Current style
```

Available styles:
- `MapboxStyles.MAPBOX_STREETS` - Default street map
- `MapboxStyles.OUTDOORS` - Outdoor/hiking style
- `MapboxStyles.LIGHT` - Light theme
- `MapboxStyles.DARK` - Dark theme
- `MapboxStyles.SATELLITE` - Satellite imagery
- `MapboxStyles.SATELLITE_STREETS` - Satellite with street labels

## Need Help?

Visit: https://docs.mapbox.com/android/maps/guides/
