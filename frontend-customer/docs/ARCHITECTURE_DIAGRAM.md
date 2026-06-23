# 🏗️ XICAR Backend Architecture

## 📊 System Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                         XICAR APP                               │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │                    Flutter Mobile App                     │  │
│  │                                                            │  │
│  │  • Location Search (map_screen.dart)                      │  │
│  │  • Route Preview (main.dart)                              │  │
│  │  • Driver Tracking (booking_flow_screen.dart)             │  │
│  │                                                            │  │
│  │          ↓                                                 │  │
│  │  [lib/config/api_config.dart]                             │  │
│  │  - MAPS_BACKEND_URL configuration                         │  │
│  └──────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
                              ↓
                    HTTPS API Requests
                              ↓
┌─────────────────────────────────────────────────────────────────┐
│                    GOOGLE MAPS BACKEND                          │
│                  (Deployed on Render.com)                       │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │                    Express.js Server                      │  │
│  │                                                            │  │
│  │  🛡️  Security Layer:                                      │  │
│  │     • CORS Protection                                     │  │
│  │     • Rate Limiting (100 req/15min)                       │  │
│  │     • Helmet.js (Security Headers)                        │  │
│  │                                                            │  │
│  │  📡 API Endpoints:                                         │  │
│  │     • /api/health                                          │  │
│  │     • /api/places/autocomplete                             │  │
│  │     • /api/places/details                                  │  │
│  │     • /api/directions                                      │  │
│  │     • /api/static-maps                                     │  │
│  │                                                            │  │
│  │  🔑 Environment Variables:                                │  │
│  │     • GOOGLE_MAPS_API_KEY (secured)                       │  │
│  │     • GOOGLE_STATIC_MAPS_API_KEY (secured)                │  │
│  │                                                            │  │
│  └──────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
                              ↓
                    Proxied API Calls
                              ↓
┌─────────────────────────────────────────────────────────────────┐
│                    GOOGLE MAPS SERVICES                         │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │                                                            │  │
│  │  📍 Google Places API                                     │  │
│  │     • Autocomplete                                         │  │
│  │     • Place Details                                        │  │
│  │                                                            │  │
│  │  🗺️  Google Directions API                                │  │
│  │     • Route Calculation                                    │  │
│  │     • ETA Estimation                                       │  │
│  │                                                            │  │
│  │  📸 Google Static Maps API                                │  │
│  │     • Email Invoice Maps                                   │  │
│  │                                                            │  │
│  └──────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
```

---

## 📱 API Flow Diagram

### Example: User Searches for Location

```
USER ACTION: Types "Makati" in search bar
    ↓
[map_screen.dart]
    → Calls: ApiConfig.getPlacesAutocompleteUrl(input: "Makati")
    ↓
HTTPS Request
    → https://xicar-google-maps-backend.onrender.com/api/places/autocomplete?input=Makati
    ↓
[Backend Server]
    ✓ Checks CORS (is request from allowed origin?)
    ✓ Checks Rate Limit (has IP exceeded 100 req/15min?)
    ✓ Validates Input (is input parameter present?)
    ↓
[routes/places.js]
    → Appends GOOGLE_MAPS_API_KEY from environment
    → Proxies to: https://maps.googleapis.com/maps/api/place/autocomplete/json
    ↓
[Google Places API]
    → Processes request
    → Returns predictions array
    ↓
[Backend Server]
    → Wraps response: { success: true, predictions: [...] }
    → Logs request
    ↓
HTTPS Response
    → Returns JSON to Flutter app
    ↓
[map_screen.dart]
    → Parses JSON
    → Displays autocomplete suggestions
    ↓
USER: Sees list of matching locations
```

---

## 🔐 Security Flow

```
┌──────────────────────────────────────────────────────────┐
│                   Security Layers                        │
└──────────────────────────────────────────────────────────┘

Layer 1: CORS Protection
    ↓
    ✓ Only allows requests from:
      - http://localhost:* (development)
      - https://xicarv2.web.app (production)
      - https://xicarv2.firebaseapp.com (production)
    ✗ Blocks all other origins

Layer 2: Rate Limiting
    ↓
    ✓ Tracks requests per IP address
    ✓ Allows 100 requests per 15 minutes
    ✗ Returns 429 "Too Many Requests" if exceeded

Layer 3: Input Validation
    ↓
    ✓ Validates required parameters
    ✓ Sanitizes user input
    ✗ Returns 400 "Bad Request" if invalid

Layer 4: API Key Protection
    ↓
    ✓ API keys stored in environment variables
    ✓ Never exposed to client
    ✓ Only used server-side
    ✗ Cannot be extracted from app code

Layer 5: Helmet.js Security Headers
    ↓
    ✓ X-Content-Type-Options: nosniff
    ✓ X-Frame-Options: DENY
    ✓ X-XSS-Protection: 1; mode=block
    ✓ Strict-Transport-Security: enabled
```

---

## 🔄 Request/Response Flow

### Before (Direct Google Maps API):

```
Flutter App
    ↓
    [Hardcoded API Key in Code] ❌
    ↓
    Direct HTTP Request
    ↓
Google Maps API
    ↓
    Response
    ↓
Flutter App
```

**Problems:**
- ❌ API key exposed in app
- ❌ No rate limiting
- ❌ No monitoring
- ❌ Hard to update

---

### After (Backend Proxy):

```
Flutter App
    ↓
    [lib/config/api_config.dart]
    ↓
    HTTPS Request to Backend
    ↓
Backend (Render.com)
    ├─ Security Checks ✓
    ├─ Rate Limiting ✓
    ├─ Input Validation ✓
    └─ Append API Key ✓
    ↓
    Proxy to Google Maps API
    ↓
Google Maps API
    ↓
    Response
    ↓
Backend
    ├─ Log Request ✓
    └─ Format Response ✓
    ↓
    HTTPS Response
    ↓
Flutter App
```

**Benefits:**
- ✅ API key secured on server
- ✅ Rate limiting enforced
- ✅ Centralized monitoring
- ✅ Easy to update

---

## 📊 Data Flow Examples

### Example 1: Places Autocomplete

```
Input:  "SM Mall"
    ↓
Flutter: ApiConfig.getPlacesAutocompleteUrl(
           input: "SM Mall",
           lat: 14.5995,
           lng: 120.9842
         )
    ↓
URL: https://backend.com/api/places/autocomplete
     ?input=SM%20Mall
     &lat=14.5995
     &lng=120.9842
     &radius=50000
     &country=ph
    ↓
Backend: Proxies to Google with API key
    ↓
Google: Returns predictions
    ↓
Response: {
  "success": true,
  "predictions": [
    {
      "description": "SM Mall of Asia, Pasay, Metro Manila",
      "place_id": "ChIJ..."
    }
  ]
}
```

---

### Example 2: Directions

```
Input:  Pickup: (14.5995, 120.9842)
        Destination: (14.5547, 121.0244)
    ↓
Flutter: ApiConfig.getDirectionsUrl(
           origin: "14.5995,120.9842",
           destination: "14.5547,121.0244"
         )
    ↓
URL: https://backend.com/api/directions
     ?origin=14.5995,120.9842
     &destination=14.5547,121.0244
     &mode=driving
    ↓
Backend: Proxies to Google with API key
    ↓
Google: Calculates route
    ↓
Response: {
  "success": true,
  "routes": [
    {
      "legs": [...],
      "overview_polyline": {
        "points": "encoded_polyline_string"
      }
    }
  ]
}
    ↓
Flutter: Decodes polyline
         Draws route on map
```

---

### Example 3: Static Maps (Email Invoices)

```
Input:  Completed ride data
    ↓
Firebase Function: (functions/index.js)
    ↓
URL: https://backend.com/api/static-maps
     ?pickup_lat=14.5995
     &pickup_lng=120.9842
     &dest_lat=14.5547
     &dest_lng=121.0244
     &size=600x300
     &scale=2
     &return=redirect
    ↓
Backend: Generates Google Static Maps URL with API key
    ↓
Returns: Redirects to actual map image
    ↓
Email Client: Displays map image
```

---

## 🌐 Deployment Architecture

```
┌────────────────────────────────────────────────────────┐
│                    PRODUCTION SETUP                     │
└────────────────────────────────────────────────────────┘

GitHub Repository
    └─ google-maps-backend/
       ├─ index.js
       ├─ package.json
       ├─ routes/
       └─ ...
         ↓
    Auto-Deploy
         ↓
Render.com
    ├─ Build: npm install
    ├─ Start: npm start
    ├─ Environment Variables:
    │  ├─ GOOGLE_MAPS_API_KEY
    │  ├─ GOOGLE_STATIC_MAPS_API_KEY
    │  ├─ NODE_ENV=production
    │  └─ ALLOWED_ORIGINS
    └─ Running on: https://xicar-google-maps-backend.onrender.com
         ↓
    Health Check
         ↓
    /api/health → Returns "healthy"

Flutter App
    ├─ lib/config/api_config.dart
    │  └─ MAPS_BACKEND_URL = "https://xicar-google-maps-backend.onrender.com"
    └─ Deployed to:
       ├─ Google Play Store (Android)
       ├─ Apple App Store (iOS)
       └─ Firebase Hosting (Web)

Firebase Cloud Functions
    ├─ functions/index.js
    │  └─ MAPS_BACKEND_URL environment variable
    └─ Deployed to: Firebase Functions
```

---

## 📈 Monitoring & Logging

```
Request Flow with Logging:

Flutter App → Backend
    ↓
Backend Logs:
    [2025-11-13T10:30:00.000Z] GET /api/places/autocomplete
    IP: 123.45.67.89
    Input: "Makati"
    ↓
Google API
    ↓
Backend Logs:
    [2025-11-13T10:30:01.000Z] ✓ 200 OK
    Response Time: 450ms
    Predictions: 5 results
    ↓
Flutter App

Accessible in: Render Dashboard → Logs Tab
```

---

## 🎯 Configuration Points

### One-Time Setup (Render.com):
```
Environment Variables:
  • GOOGLE_MAPS_API_KEY = AIzaSy...
  • GOOGLE_STATIC_MAPS_API_KEY = AIzaSy...
  • NODE_ENV = production
  • PORT = 3001
  • ALLOWED_ORIGINS = https://xicarv2.web.app,...
  • RATE_LIMIT_MAX_REQUESTS = 100
```

### Update After Deployment:
```
1. lib/config/api_config.dart (Line 11)
   MAPS_BACKEND_URL = "https://YOUR-URL.onrender.com"

2. functions/index.js (Line 1050)
   backendUrl = "https://YOUR-URL.onrender.com"
```

---

## 🎉 Result

**Single Backend URL Controls Everything:**
- ✅ Places search
- ✅ Route calculations
- ✅ Static maps for emails
- ✅ All API keys
- ✅ Rate limiting
- ✅ Security

**Update API keys in seconds, not hours! 🚀**
