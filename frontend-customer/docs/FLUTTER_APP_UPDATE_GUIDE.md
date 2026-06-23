# 📝 Flutter App Update Guide - Backend Integration

This guide shows you how to update your Flutter app to use the deployed Google Maps backend instead of hardcoded API keys.

## 🎯 What Was Changed

### ✅ Files Modified:

1. **`lib/config/api_config.dart`** - NEW FILE
   - Central configuration for all backend URLs
   - Helper methods for building API URLs

2. **`lib/map_screen.dart`**
   - Removed hardcoded Google API key
   - Updated Places Autocomplete to use backend
   - Updated Place Details to use backend

3. **`lib/main.dart`**
   - Added import for api_config.dart
   - Updated Directions API calls to use backend

4. **`lib/booking_flow_screen.dart`**
   - Added import for api_config.dart
   - Updated all route fetching to use backend (5 locations)

5. **`functions/index.js`**
   - Updated email invoice maps to use backend

---

## 🚀 STEP-BY-STEP DEPLOYMENT

### Step 1: Deploy Backend to Render.com

1. **Create GitHub Repository** (if not already):
   ```powershell
   cd google-maps-backend
   git init
   git add .
   git commit -m "Google Maps Backend API"
   
   # Push to GitHub (create repo first on GitHub.com)
   git remote add origin https://github.com/YOUR_USERNAME/xicar-google-maps-backend.git
   git branch -M main
   git push -u origin main
   ```

2. **Deploy on Render.com**:
   - Go to https://render.com
   - Click **"New +"** → **"Web Service"**
   - Connect your GitHub repository: `xicar-google-maps-backend`
   - Configure:
     - **Name**: `xicar-google-maps-backend`
     - **Environment**: `Node`
     - **Build Command**: `npm install`
     - **Start Command**: `npm start`
     - **Plan**: Free

3. **Add Environment Variables** in Render Dashboard:
   ```
   GOOGLE_MAPS_API_KEY=AIzaSyDexaMSHyiL4qTiCdTT7ebyJ4BRfc-Q34A
   GOOGLE_STATIC_MAPS_API_KEY=AIzaSyAmOq4cy3KBWHaqgUYlBxFa9eMNpd5mV68
   NODE_ENV=production
   PORT=3001
   ALLOWED_ORIGINS=http://localhost:*,https://xicarv2.web.app,https://xicarv2.firebaseapp.com
   RATE_LIMIT_MAX_REQUESTS=100
   ```

4. **Deploy** and wait 2-3 minutes

5. **Copy your Backend URL**:
   ```
   https://xicar-google-maps-backend.onrender.com
   ```
   (or whatever Render assigns to you)

---

### Step 2: Update Flutter App Configuration

**Edit `lib/config/api_config.dart`** (Line 11):

```dart
/// TODO: Replace with your Render.com URL after deployment
/// Example: https://xicar-google-maps-backend.onrender.com
static const String MAPS_BACKEND_URL = 'https://YOUR-RENDER-URL.onrender.com';
```

**Replace with YOUR actual Render URL:**

```dart
static const String MAPS_BACKEND_URL = 'https://xicar-google-maps-backend.onrender.com';
```

---

### Step 3: Update Firebase Cloud Functions

**Edit `functions/index.js`** (Line 1050):

Find this line:
```javascript
const backendUrl = process.env.MAPS_BACKEND_URL || 'https://YOUR-RENDER-URL.onrender.com';
```

**Option A: Use Environment Variable (Recommended)**

Set in Firebase:
```powershell
firebase functions:config:set maps.backend_url="https://xicar-google-maps-backend.onrender.com"
```

Then update code to:
```javascript
const backendUrl = functions.config().maps?.backend_url || 'https://xicar-google-maps-backend.onrender.com';
```

**Option B: Hardcode the URL**

```javascript
const backendUrl = 'https://xicar-google-maps-backend.onrender.com';
```

---

### Step 4: Test Backend (Before Deploying App)

**Test Health Check:**
```powershell
curl https://xicar-google-maps-backend.onrender.com/api/health
```

**Expected Response:**
```json
{
  "status": "healthy",
  "service": "XICAR Google Maps Backend",
  "apiKeysConfigured": {
    "googleMaps": true,
    "staticMaps": true
  }
}
```

**Test Places Autocomplete:**
```powershell
curl "https://xicar-google-maps-backend.onrender.com/api/places/autocomplete?input=Mall&lat=14.5995&lng=120.9842"
```

**Test Directions:**
```powershell
curl "https://xicar-google-maps-backend.onrender.com/api/directions?origin=14.5995,120.9842&destination=14.5547,121.0244"
```

If all tests pass ✅, proceed to Step 5.

---

### Step 5: Deploy Updated Flutter App

**Clean and rebuild:**
```powershell
flutter clean
flutter pub get
flutter build apk --release
```

**For iOS:**
```powershell
flutter build ios --release
```

**For web:**
```powershell
flutter build web --release
firebase deploy --only hosting
```

---

### Step 6: Redeploy Firebase Cloud Functions

```powershell
cd functions
npm install
cd ..
firebase deploy --only functions
```

---

## 🧪 TESTING CHECKLIST

After deployment, test these features:

### ✅ Map Screen (Location Picker)
- [ ] Search for locations shows autocomplete suggestions
- [ ] Selecting a suggestion moves map to location
- [ ] "Done" button returns coordinates

### ✅ Main Screen (Route Preview)
- [ ] Route line displays between pickup and destination
- [ ] Multiple stops show connected routes
- [ ] Blue route line is visible

### ✅ Booking Flow Screen
- [ ] Dashed route shows during driver search
- [ ] Blue line shows driver → pickup route
- [ ] Blue line shows driver → destination after pickup
- [ ] ETA updates correctly

### ✅ Email Invoices
- [ ] Completed rides send email receipts
- [ ] Email contains map image
- [ ] Map shows pickup (green) and destination (red) markers

---

## 🔧 TROUBLESHOOTING

### ❌ "Network Error" in App

**Check:**
1. Backend URL is correct in `api_config.dart`
2. Render backend is running (check Render dashboard)
3. CORS is configured correctly (check `ALLOWED_ORIGINS` env var)

**Solution:**
```dart
// lib/config/api_config.dart - Line 11
static const String MAPS_BACKEND_URL = 'https://YOUR-ACTUAL-URL.onrender.com';
```

### ❌ "API Error: success: null"

**Cause:** Backend returned error (likely API key issue)

**Check Backend Logs:**
1. Go to Render Dashboard
2. Click on your service
3. Click "Logs" tab
4. Look for error messages

**Common Issue:** Google API keys not set in Render environment variables

### ❌ Render Service "Sleeping"

**Cause:** Free tier sleeps after 15 minutes

**Solution:**
- First request after sleep takes ~30 seconds (normal)
- Upgrade to paid plan ($7/month) for always-on service
- Or: Keep service awake with a cron job pinging `/api/health` every 10 minutes

### ❌ Email Maps Not Loading

**Check:**
1. `MAPS_BACKEND_URL` environment variable in Firebase Functions
2. Backend is accessible publicly (not localhost)
3. `return=redirect` parameter is set in URL

**Test URL directly:**
```
https://YOUR-BACKEND.onrender.com/api/static-maps?pickup_lat=14.5995&pickup_lng=120.9842&dest_lat=14.5547&dest_lng=121.0244&return=redirect
```

Should show a map image in browser.

---

## 📊 API Usage Monitoring

**Check Backend Logs** (Render Dashboard → Logs):
```
[2025-11-13T10:30:00.000Z] GET /api/places/autocomplete
[2025-11-13T10:30:05.000Z] GET /api/directions
```

**Rate Limiting:**
- Default: 100 requests per 15 minutes per IP
- If exceeded, users see: `"Too many requests, please try again later"`
- Adjust in Render env var: `RATE_LIMIT_MAX_REQUESTS=200`

---

## 🎯 BENEFITS ACHIEVED

✅ **Security**: Google Maps API keys never exposed in mobile app  
✅ **Flexibility**: Update API keys without rebuilding app  
✅ **Monitoring**: Centralized logging of all API requests  
✅ **Rate Limiting**: Prevent API abuse  
✅ **Cost Control**: Track and limit API usage  

---

## 🔄 ROLLBACK PROCEDURE

If backend has issues, you can quickly rollback:

### Quick Rollback (Temporary):

**Edit `lib/config/api_config.dart`** - Comment out backend, use direct API:

```dart
class ApiConfig {
  // Temporarily use direct Google API (ROLLBACK MODE)
  static const String _googleApiKey = 'AIzaSyDexaMSHyiL4qTiCdTT7ebyJ4BRfc-Q34A';
  
  static String getPlacesAutocompleteUrl({...}) {
    // Use direct Google API
    return 'https://maps.googleapis.com/maps/api/place/autocomplete/json?'
      'input=${Uri.encodeComponent(input)}&key=$_googleApiKey&...';
  }
  
  // Do same for other methods...
}
```

Then:
```powershell
flutter build apk --release
```

---

## 📝 SUMMARY

**Before:**
- ❌ API keys hardcoded in 6+ files
- ❌ App rebuild needed for any API change
- ❌ No rate limiting or monitoring

**After:**
- ✅ API keys secured in backend
- ✅ Update keys instantly without app rebuild
- ✅ Centralized monitoring and rate limiting
- ✅ One configuration file: `api_config.dart`

---

## 🆘 NEED HELP?

1. **Check Render Logs** for backend errors
2. **Check Flutter Console** for app errors
3. **Test Backend Directly** with curl commands above
4. **Verify Environment Variables** in Render dashboard

---

**Made with ❤️ for XICAR - Your backend is now production-ready!**
