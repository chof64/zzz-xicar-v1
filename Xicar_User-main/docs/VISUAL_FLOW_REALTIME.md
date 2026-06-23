# Visual Flow Diagram - Real-Time Rider Tracking

## 🗺️ System Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        USER APP                                  │
│                                                                  │
│  ┌────────────────────────────────────────────────────────┐    │
│  │           BookingFlowScreen Widget                      │    │
│  │                                                          │    │
│  │  [State Variables]                                       │    │
│  │  • _mapboxMap: MapboxMap?                               │    │
│  │  • _suvIconLoaded: bool                                 │    │
│  │  • _ridersAnnotationManager: PointAnnotationManager?    │    │
│  │  • _allRidersLocations: List<Map<String, dynamic>>      │    │
│  │  • _isSearching: bool                                   │    │
│  └────────────────────────────────────────────────────────┘    │
│                                                                  │
│  ┌────────────────────────────────────────────────────────┐    │
│  │           Map Lifecycle                                  │    │
│  │                                                          │    │
│  │  1. onMapCreated(MapboxMap mapboxMap)                   │    │
│  │     ↓                                                    │    │
│  │  2. _loadSuvIcon()                                       │    │
│  │     • Load assets/images/suvicon.png                    │    │
│  │     • Convert to Uint8List                              │    │
│  │     • addStyleImage('suv-icon')                         │    │
│  │     • Set _suvIconLoaded = true                         │    │
│  │     ↓                                                    │    │
│  │  3. _updateAllRidersMarkers()                           │    │
│  │     • Delete old markers                                │    │
│  │     • Create PointAnnotationManager                     │    │
│  │     • For each rider in _allRidersLocations:            │    │
│  │       - Check distance (< 50km)                         │    │
│  │       - Create PointAnnotation with iconImage           │    │
│  │       - Position at GPS coordinates                     │    │
│  └────────────────────────────────────────────────────────┘    │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
                              ↕ ↕ ↕
                    Real-time StreamSubscription
                              ↕ ↕ ↕
┌─────────────────────────────────────────────────────────────────┐
│                      FIREBASE FIRESTORE                          │
│                                                                  │
│  ┌────────────────────────────────────────────────────────┐    │
│  │        riders_location Collection                       │    │
│  │                                                          │    │
│  │  Document: "45MmzwrnE9ZbHQopLMOSeoYko0p2"              │    │
│  │  {                                                       │    │
│  │    riderId: "45MmzwrnE9ZbHQopLMOSeoYko0p2",            │    │
│  │    latitude: 10.7281763,                                │    │
│  │    longitude: 122.5538305,                              │    │
│  │    accuracy: 4.797999858856201,                         │    │
│  │    lastUpdated: 1759821550912,                          │    │
│  │    timestamp: Timestamp                                 │    │
│  │  }                                                       │    │
│  │                                                          │    │
│  │  Document: "rider_2_id" ...                             │    │
│  │  Document: "rider_3_id" ...                             │    │
│  └────────────────────────────────────────────────────────┘    │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
                              ↕ ↕ ↕
                    Location Updates from Rider App
                              ↕ ↕ ↕
┌─────────────────────────────────────────────────────────────────┐
│                        RIDER APP                                 │
│                                                                  │
│  • GPS tracking enabled                                          │
│  • Updates location every 5-10 seconds                           │
│  • Writes to riders_location/{riderId}                          │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

---

## 🔄 Real-Time Update Flow

```
┌──────────────┐
│ Rider Moves  │
│ (GPS Update) │
└──────┬───────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ Rider App Updates Firestore             │
│ riders_location/{riderId}                │
│ { latitude: NEW_LAT, longitude: NEW_LNG }│
└──────┬──────────────────────────────────┘
       │
       ↓ (< 200ms)
┌─────────────────────────────────────────┐
│ Firestore Triggers StreamSubscription   │
│ in User App                              │
└──────┬──────────────────────────────────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ _listenToAllRidersLocations()           │
│ receives snapshot update                │
└──────┬──────────────────────────────────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ setState(() {                            │
│   _allRidersLocations = newData;        │
│ })                                       │
└──────┬──────────────────────────────────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ if (_isSearching) {                      │
│   _updateAllRidersMarkers();            │
│ }                                        │
└──────┬──────────────────────────────────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ Map Updates:                             │
│ • Delete old markers                     │
│ • Create new markers at new positions   │
│ • Display updated SUV icons              │
└──────┬──────────────────────────────────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ User sees SUV icon move to new location │
└─────────────────────────────────────────┘
```

---

## 📍 Marker Creation Process

```
┌─────────────────────────────────────────┐
│ _updateAllRidersMarkers() Called        │
└──────┬──────────────────────────────────┘
       │
       ↓
┌─────────────────────────────────────────┐
│ Check: Is _suvIconLoaded?               │
└──────┬──────────────────────────────────┘
       │
       ├── NO → _loadSuvIcon()
       │         ↓
       │         Load PNG from assets
       │         ↓
       │         addStyleImage('suv-icon')
       │         ↓
       │         _suvIconLoaded = true
       │
       └── YES → Continue
                 ↓
       ┌─────────────────────────────────────────┐
       │ Delete existing markers                  │
       │ _ridersAnnotationManager?.deleteAll()   │
       └──────┬──────────────────────────────────┘
              │
              ↓
       ┌─────────────────────────────────────────┐
       │ Create new PointAnnotationManager       │
       └──────┬──────────────────────────────────┘
              │
              ↓
       ┌─────────────────────────────────────────┐
       │ FOR EACH rider in _allRidersLocations   │
       └──────┬──────────────────────────────────┘
              │
              ↓
       ┌─────────────────────────────────────────┐
       │ Calculate distance from pickup          │
       │ distance = _calculateDistance(...)      │
       └──────┬──────────────────────────────────┘
              │
              ↓
       ┌─────────────────────────────────────────┐
       │ Check: distance <= 50km?                │
       └──────┬──────────────────────────────────┘
              │
              ├── NO → Skip this rider (too far)
              │
              └── YES → Create Marker
                        ↓
              ┌─────────────────────────────────────────┐
              │ PointAnnotationOptions(                  │
              │   geometry: Point(lng, lat),            │
              │   iconImage: 'suv-icon',                │
              │   iconSize: 0.8,                        │
              │   iconAnchor: IconAnchor.BOTTOM         │
              │ )                                        │
              └──────┬──────────────────────────────────┘
                     │
                     ↓
              ┌─────────────────────────────────────────┐
              │ manager.create(annotationOptions)       │
              └──────┬──────────────────────────────────┘
                     │
                     ↓
              ┌─────────────────────────────────────────┐
              │ SUV Icon appears on map at (lat, lng)   │
              └─────────────────────────────────────────┘
```

---

## 🎯 Icon Positioning on Map

```
Map View:

                    North (↑)
                      
    ┌─────────────────────────────────────┐
    │                                     │
    │         [SUV Icon 1]                │
    │             ▼                       │
    │        (10.7282, 122.5538)         │
    │                                     │
    │                                     │
    │    [Pickup]──────────[Destination] │
    │       🟢                  🔴        │
    │                                     │
    │                                     │
    │              [SUV Icon 2]           │
    │                  ▼                  │
    │            (10.7302, 122.5558)     │
    │                                     │
    └─────────────────────────────────────┘
    
    Legend:
    🟢 = Pickup Location (Green Circle)
    🔴 = Destination (Red Circle)
    [SUV Icon] = Available Rider (suvicon.png)
    ▼ = Icon anchor point (bottom center)
```

---

## 🔧 Component Relationships

```
BookingFlowScreen
├── State Management
│   ├── _mapboxMap (MapboxMap)
│   ├── _suvIconLoaded (bool)
│   ├── _ridersAnnotationManager (PointAnnotationManager)
│   ├── _allRidersLocations (List)
│   └── _isSearching (bool)
│
├── Lifecycle Methods
│   ├── initState()
│   │   ├── _fetchRoute()
│   │   ├── _listenToBookingUpdates()
│   │   └── _listenToAllRidersLocations() ← Firestore Stream
│   │
│   └── dispose()
│       ├── _bookingListener?.cancel()
│       ├── _allRidersLocationListener?.cancel()
│       └── _riderLocationListener?.cancel()
│
├── Icon Management
│   └── _loadSuvIcon()
│       ├── rootBundle.load('assets/images/suvicon.png')
│       ├── Convert to Uint8List
│       └── addStyleImage('suv-icon')
│
├── Marker Management
│   └── _updateAllRidersMarkers()
│       ├── Load icon (if needed)
│       ├── Delete old markers
│       ├── Create PointAnnotationManager
│       ├── Filter by distance (50km)
│       └── Create PointAnnotations
│
└── Widget Tree
    └── MapWidget
        ├── onMapCreated → _loadSuvIcon()
        └── Renders all markers
```

---

## 📊 Data Flow Timeline

```
Time    Event                           Action
─────────────────────────────────────────────────────────────
T+0s    User opens BookingFlowScreen   → initState() called
                                        → _listenToAllRidersLocations()

T+0.1s  Map created                     → onMapCreated() triggered
                                        → _loadSuvIcon() starts

T+0.2s  Icon loaded                     → addStyleImage('suv-icon')
                                        → _suvIconLoaded = true

T+0.3s  Firestore snapshot received     → 3 riders in collection

T+0.4s  _updateAllRidersMarkers()       → Calculate distances
                                        → Rider 1: 0.5km ✅
                                        → Rider 2: 1.2km ✅
                                        → Rider 3: 450km ❌

T+0.5s  Markers created                 → 2 SUV icons on map
                                        → User sees icons

─── ⏰ Real-time Updates ───

T+10s   Rider 1 moves                   → Firestore updated
                                        → New lat: 10.7292

T+10.2s StreamSubscription triggered    → Snapshot received
                                        → _allRidersLocations updated

T+10.3s _updateAllRidersMarkers()       → Markers recreated
                                        → Icon moves to new position

T+10.4s User sees update                → Icon at new location

─── 🎯 Rider Assigned ───

T+30s   Rider accepts booking           → status: 'accepted'
                                        → _isSearching = false

T+30.1s _updateAllRidersMarkers()       → Skipped (not searching)
                                        → All icons removed

T+30.2s UI updates                      → "Rider Found" displayed
                                        → Only assigned rider tracked
```

---

## 🎨 Visual State Diagram

```
┌────────────────────────────────────────────────────────────┐
│                    BOOKING FLOW STATES                      │
└────────────────────────────────────────────────────────────┘

    ┌──────────────────┐
    │  User Confirms   │
    │    Booking       │
    └────────┬─────────┘
             │
             ↓
    ┌──────────────────────────────────┐
    │  STATE: Finding Your Rider       │
    │  _isSearching = true             │
    │                                  │
    │  Map Shows:                      │
    │  • Pickup (green)                │
    │  • Destination (red)             │
    │  • Route (blue line)             │
    │  • ALL RIDER ICONS (SUV) ← NEW! │
    │                                  │
    │  Real-time Updates: ACTIVE       │
    └────────┬─────────────────────────┘
             │
             │ Rider Accepts
             ↓
    ┌──────────────────────────────────┐
    │  STATE: Rider Found              │
    │  _isSearching = false            │
    │                                  │
    │  Map Shows:                      │
    │  • Pickup (green)                │
    │  • Destination (red)             │
    │  • Route (blue line)             │
    │  • ASSIGNED RIDER ONLY           │
    │                                  │
    │  Real-time Updates: SINGLE       │
    └────────┬─────────────────────────┘
             │
             ↓
    ┌──────────────────┐
    │  Trip In Progress │
    └──────────────────┘
```

---

## 🔍 Debugging Flow

```
Problem: Icons don't appear
         ↓
┌─────────────────────────────────────┐
│ Check Console Logs                  │
└────────┬────────────────────────────┘
         │
         ├─ "🚗 Loading SUV icon..." present?
         │   └─ NO → Icon loading not triggered
         │           Check onMapCreated()
         │
         ├─ "✅ SUV icon loaded" present?
         │   └─ NO → Icon load failed
         │           Check asset path
         │           Check pubspec.yaml
         │
         ├─ "🚕 Updating all riders markers" present?
         │   └─ NO → Marker update not triggered
         │           Check _isSearching value
         │           Check _allRidersLocations
         │
         ├─ "🚖 Adding marker for rider..." present?
         │   └─ NO → No riders in range
         │           Check distance calculation
         │           Check Firestore data
         │
         └─ "✅ Rider marker created" present?
             └─ NO → Marker creation failed
                     Check Mapbox API
                     Check icon registration
```

---

## 📈 Performance Optimization Flow

```
┌────────────────────────────────────┐
│ Optimization Strategy              │
└────────────────────────────────────┘

1. Icon Caching
   ┌─────────────────────────────────┐
   │ Load icon ONCE on map creation  │
   │ Reuse for ALL markers           │
   │ Check _suvIconLoaded flag       │
   └─────────────────────────────────┘
   
2. Marker Management
   ┌─────────────────────────────────┐
   │ Single PointAnnotationManager   │
   │ Batch create all markers        │
   │ Delete old before creating new  │
   └─────────────────────────────────┘
   
3. Distance Filtering
   ┌─────────────────────────────────┐
   │ Calculate distance once         │
   │ Skip riders > 50km              │
   │ Reduce marker count             │
   └─────────────────────────────────┘
   
4. Conditional Updates
   ┌─────────────────────────────────┐
   │ Only update if _isSearching     │
   │ Skip when rider assigned        │
   │ Prevent unnecessary renders     │
   └─────────────────────────────────┘
   
5. Resource Cleanup
   ┌─────────────────────────────────┐
   │ Cancel streams in dispose()     │
   │ Delete markers when done        │
   │ Prevent memory leaks            │
   └─────────────────────────────────┘
```

---

This visual guide helps understand the complete flow of the real-time rider tracking implementation! 🚀
