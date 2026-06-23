# 🚀 Quick Deployment Checklist

## ✅ Complete This Checklist After Deploying to Render

### 1️⃣ Deploy Backend to Render ✓
- [ ] Push `google-maps-backend` to GitHub
- [ ] Create Web Service on Render.com
- [ ] Add environment variables (6 total)
- [ ] Wait for successful deployment
- [ ] Copy your Backend URL: `https://______________.onrender.com`

### 2️⃣ Test Backend ✓
```powershell
# Health check
curl https://YOUR-URL.onrender.com/api/health

# Places test
curl "https://YOUR-URL.onrender.com/api/places/autocomplete?input=Mall&lat=14.5995&lng=120.9842"
```

### 3️⃣ Update Flutter App ✓
**File:** `lib/config/api_config.dart` (Line 11)
```dart
static const String MAPS_BACKEND_URL = 'https://YOUR-URL.onrender.com';
```
Replace `YOUR-URL` with your actual Render URL!

### 4️⃣ Update Firebase Functions ✓
**File:** `functions/index.js` (Line 1050)
```javascript
const backendUrl = 'https://YOUR-URL.onrender.com';
```

### 5️⃣ Build & Deploy App ✓
```powershell
flutter clean
flutter pub get
flutter build apk --release
```

### 6️⃣ Deploy Firebase Functions ✓
```powershell
cd functions
npm install
cd ..
firebase deploy --only functions
```

---

## 📋 Files That Were Modified

| File | What Changed |
|------|-------------|
| `lib/config/api_config.dart` | ✨ NEW FILE - Backend configuration |
| `lib/map_screen.dart` | 🔧 Removed API key, uses backend |
| `lib/main.dart` | 🔧 Route fetching uses backend |
| `lib/booking_flow_screen.dart` | 🔧 All directions use backend (5 locations) |
| `functions/index.js` | 🔧 Email maps use backend |

---

## ⚠️ IMPORTANT: Don't Forget!

**You MUST update this line after deploying to Render:**

📁 **File:** `lib/config/api_config.dart`  
📍 **Line:** 11

```dart
// BEFORE (won't work):
static const String MAPS_BACKEND_URL = 'https://YOUR-RENDER-URL.onrender.com';

// AFTER (your actual URL):
static const String MAPS_BACKEND_URL = 'https://xicar-google-maps-backend.onrender.com';
```

Without this, your app won't connect to the backend! ❌

---

## 🧪 Quick Test Commands

**After deploying, run these:**

```powershell
# Test 1: Health Check
curl https://YOUR-URL.onrender.com/api/health

# Test 2: Places Autocomplete
curl "https://YOUR-URL.onrender.com/api/places/autocomplete?input=Makati&lat=14.5547&lng=121.0244"

# Test 3: Directions
curl "https://YOUR-URL.onrender.com/api/directions?origin=14.5995,120.9842&destination=14.5547,121.0244"

# Test 4: Static Maps (should open image in browser)
start https://YOUR-URL.onrender.com/api/static-maps?pickup_lat=14.5995&pickup_lng=120.9842&dest_lat=14.5547&dest_lng=121.0244&return=redirect
```

Replace `YOUR-URL` with your actual Render URL!

---

## 🎯 Success Indicators

✅ **Backend is working:**
- Health check returns `"status": "healthy"`
- Places returns suggestions array
- Directions returns routes array

✅ **App is connected:**
- Location search shows suggestions
- Route preview displays blue line
- Driver tracking shows routes
- No "Network Error" messages

✅ **Email invoices work:**
- Emails contain map image
- Map shows green (pickup) and red (destination) markers

---

## 📞 Your Backend URL

**Write it here for reference:**

```
https://_________________________________.onrender.com
```

**Used in:**
1. `lib/config/api_config.dart` (line 11)
2. `functions/index.js` (line 1050)

---

## 🔄 Next Time You Need to Update API Keys

**OLD WAY (Before):**
1. ❌ Update 6+ files in Flutter app
2. ❌ Rebuild entire app
3. ❌ Re-upload to Play Store / App Store
4. ❌ Wait for review approval
5. ❌ Users must update app

**NEW WAY (Now):**
1. ✅ Login to Render Dashboard
2. ✅ Update environment variable
3. ✅ Restart service
4. ✅ Done! (No app update needed)

---

**🎉 You're all set! Deploy your backend first, then come back and update the URLs.**
