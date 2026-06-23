# Google Places API Setup Guide

## 🔧 How to Get Your Google Places API Key

To use Google Places search in the map screen, you need to get an API key from Google Cloud Console.

---

## Step 1: Create/Access Google Cloud Project

1. Go to [Google Cloud Console](https://console.cloud.google.com/)
2. Sign in with your Google account
3. Create a new project or select an existing one:
   - Click on the project dropdown at the top
   - Click "New Project"
   - Enter project name (e.g., "Xicar Taxi App")
   - Click "Create"

---

## Step 2: Enable Required APIs

1. In the Google Cloud Console, go to **APIs & Services** > **Library**
2. Search for and enable these APIs:
   - **Places API** (for place search)
   - **Places API (New)** (optional, for better results)
   - **Geocoding API** (for coordinates)

3. Click on each API and press "Enable"

---

## Step 3: Create API Key

1. Go to **APIs & Services** > **Credentials**
2. Click "**Create Credentials**" > "**API Key**"
3. Your API key will be created (looks like: `AIzaSyABcd1234567890...`)
4. **IMPORTANT:** Copy this key immediately

---

## Step 4: Restrict API Key (Recommended)

For security, restrict your API key:

### Option A: Restrict by Application (Recommended for Production)

1. Click on your API key in the Credentials page
2. Under "Application restrictions":
   - Select "Android apps"
   - Click "Add an item"
   - Enter your package name: `com.xicartaxi.xicar_user`
   - Get your SHA-1 fingerprint:
     ```bash
     cd android
     ./gradlew signingReport
     ```
   - Copy the SHA-1 certificate fingerprint
   - Paste it in the console

3. For iOS:
   - Select "iOS apps"
   - Enter your bundle ID

### Option B: Restrict by IP (For Testing)

1. Select "IP addresses"
2. Add your server/development IPs

### API Restrictions

1. Under "API restrictions":
   - Select "Restrict key"
   - Check these APIs:
     - Places API
     - Geocoding API
2. Click "Save"

---

## Step 5: Add API Key to Your App

### Update the API Key in Code

Open `lib/map_screen.dart` and replace the placeholder:

```dart
// Find this line (around line 52):
final String _googleApiKey = 'AIzaSyABcd1234567890_REPLACE_WITH_YOUR_KEY';

// Replace with your actual key:
final String _googleApiKey = 'AIzaSyC_YOUR_ACTUAL_API_KEY_HERE';
```

### For Better Security (Recommended)

Instead of hardcoding, store in environment variables or secure storage:

1. Create `.env` file in project root (add to .gitignore):
```
GOOGLE_PLACES_API_KEY=AIzaSyC_YOUR_ACTUAL_API_KEY_HERE
```

2. Use `flutter_dotenv` package to load it

---

## Step 6: Enable Billing (Required)

Google Places API requires billing to be enabled:

1. Go to **Billing** in Google Cloud Console
2. Link a billing account (credit card required)
3. **Don't worry**: Google offers $200 free credit per month
4. Places API pricing:
   - Autocomplete: $2.83 per 1,000 requests
   - Place Details: $17 per 1,000 requests
   - **Free tier**: First $200/month is free!

### Cost Estimation for Your App:

**Scenario: 1,000 users searching 10 times/month**
- Autocomplete: 10,000 requests × $0.00283 = **$28.30**
- Place Details: 10,000 requests × $0.017 = **$170**
- **Total: $198.30/month** (within free $200 credit!)

---

## Step 7: Test the API Key

1. Run your app: `flutter run`
2. Go to the map screen
3. Type in the search bar
4. You should see Google Places suggestions!

---

## Troubleshooting

### "This API project is not authorized to use this API"
- Make sure you enabled Places API in Google Cloud Console
- Wait a few minutes for the API to activate

### "API key not valid"
- Check that you copied the entire API key
- Make sure there are no extra spaces
- Verify the key is not restricted to specific apps (during testing)

### No search results appearing
- Check your internet connection
- Look at the console for error messages
- Verify billing is enabled
- Check API usage in Google Cloud Console

### "REQUEST_DENIED" error
- Enable billing on your Google Cloud project
- Make sure Places API is enabled
- Check API restrictions match your app

---

## Security Best Practices

### ✅ DO:
- Restrict API key by app package name (Android) or bundle ID (iOS)
- Restrict to specific APIs (Places, Geocoding only)
- Monitor usage in Google Cloud Console
- Set up billing alerts
- Use environment variables instead of hardcoding

### ❌ DON'T:
- Commit API keys to public repositories
- Share API keys publicly
- Use unrestricted keys in production
- Leave unused APIs enabled

---

## Alternative: Free Options

If you don't want to use Google Places:

### Keep Mapbox Search (Free)
- Already implemented in your code
- Change back to `MapboxSearchResult`
- Free tier: 100,000 requests/month
- Good coverage but less comprehensive than Google

### Use OpenStreetMap Nominatim (Free)
- Completely free
- No API key required
- Good for basic search
- May be slower than Google

---

## Current Implementation

### What We Changed:

1. **Search API**: Mapbox → Google Places Autocomplete
2. **Pin Behavior**: Hidden when search bar is focused
3. **Better Results**: Google has more places and better search quality

### Files Modified:
- `lib/map_screen.dart`:
  - Added `_googleApiKey` field
  - Changed `MapboxSearchResult` → `PlaceSearchResult`
  - Added `_getPlaceDetails()` for coordinates
  - Added `_searchFocusNode` to track focus
  - Added `_isSearchBarFocused` state
  - Updated pin visibility logic

---

## Summary

**To use Google Places search:**

1. ✅ Get API key from Google Cloud Console
2. ✅ Enable Places API and Geocoding API
3. ✅ Enable billing (but use free $200/month credit)
4. ✅ Add API key to `lib/map_screen.dart`
5. ✅ Test search functionality

**Benefits:**
- 🎯 More accurate search results
- 🌍 Better place coverage worldwide
- 🏢 Includes businesses, addresses, landmarks
- 🇵🇭 Excellent coverage in Philippines
- 📍 More detailed place information

**Your search is now powered by Google!** 🚀

---

## Need Help?

**Google Cloud Console**: https://console.cloud.google.com/
**Places API Docs**: https://developers.google.com/maps/documentation/places/web-service/overview
**Pricing**: https://mapsplatform.google.com/pricing/

**Questions?** Check the logs for error messages and refer to the troubleshooting section above.
