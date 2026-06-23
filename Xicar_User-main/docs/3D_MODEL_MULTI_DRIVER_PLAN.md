# Complete 3D Model Implementation Plan

## USER REQUIREMENTS:
1. ❌ **REMOVE ALL SUV ICONS** - No 2D markers at all
2. 🗺️ **FIX BENT MAP** - Flat top-down view (pitch: 0)
3. 🚗 **3D MODELS FOR ALL SEARCHING DRIVERS** - Multiple 3D models when searching
4. 🎯 **FOCUS ON ACCEPTED DRIVER** - Remove other models when driver accepted
5. ✨ **INTERPOLATION ON ALL 3D MODELS** - Smooth movement

## IMPLEMENTATION STRATEGY:

### Problem:
- Current code uses ONE ModelLayer for the accepted driver
- Need MULTIPLE ModelLayers for searching drivers
- Mapbox ModelLayer approach: One layer per model OR use GeoJSON FeatureCollection

### Solution:
Use **GeoJSON FeatureCollection** with multiple features, one per driver. Each feature has:
- Unique ID (riderId)
- Point geometry (location)
- Properties (metadata)

### Code Changes Needed:

#### 1. Map Initialization (onMapCreated):
```dart
// Create ONE source for ALL drivers using FeatureCollection
await mapboxMap.style.addSource(GeoJsonSource(
  id: 'all-drivers-source',
  data: jsonEncode({
    'type': 'FeatureCollection',
    'features': [] // Start empty
  }),
));

// Create ONE ModelLayer that references this source
var driversModelLayer = ModelLayer(
  id: 'all-drivers-layer',
  sourceId: 'all-drivers-source',
);
driversModelLayer.modelId = 'asset://assets/images/driver.glb';
driversModelLayer.modelScale = [0.5, 0.5, 0.5];
driversModelLayer.modelRotation = [0.0, 0.0, 0.0];
driversModelLayer.modelType = ModelType.COMMON_3D;
await mapboxMap.style.addLayer(driversModelLayer);
```

#### 2. Add/Update Driver Positions:
```dart
// Build FeatureCollection with all drivers
List<Map<String, dynamic>> features = [];

// Add searching drivers
for (var rider in _allRidersLocations) {
  if (rider['riderId'] != null && rider['latitude'] != null && rider['longitude'] != null) {
    features.add({
      'type': 'Feature',
      'id': rider['riderId'],
      'geometry': {
        'type': 'Point',
        'coordinates': [rider['longitude'], rider['latitude']]
      },
      'properties': {
        'type': 'searching'
      }
    });
  }
}

// Add accepted driver (if exists)
if (_currentRiderLocation != null) {
  features.add({
    'type': 'Feature',
    'id': 'accepted-driver',
    'geometry': {
      'type': 'Point',
      'coordinates': [_currentRiderLocation['longitude'], _currentRiderLocation['latitude']]
    },
    'properties': {
      'type': 'accepted'
    }
  });
}

// Update source
await _mapController!.style.setStyleSourceProperty(
  'all-drivers-source',
  'data',
  jsonEncode({
    'type': 'FeatureCollection',
    'features': features
  }),
);
```

#### 3. Interpolation:
Keep existing interpolation logic but update the FeatureCollection instead of creating markers.

#### 4. When Driver Accepted:
Filter features to show ONLY the accepted driver:
```dart
// Show only accepted driver
await _mapController!.style.setStyleSourceProperty(
  'all-drivers-source',
  'data',
  jsonEncode({
    'type': 'FeatureCollection',
    'features': [{
      'type': 'Feature',
      'id': 'accepted-driver',
      'geometry': {
        'type': 'Point',
        'coordinates': [acceptedDriverLng, acceptedDriverLat]
      }
    }]
  }),
);
```

## STEP-BY-STEP IMPLEMENTATION:

### Step 1: Fix Map (pitch: 0) ✅ DONE
### Step 2: Remove _suvIcon variable ✅ DONE
### Step 3: Disable _loadCustomMarker() ✅ DONE
### Step 4: Create FeatureCollection-based ModelLayer
### Step 5: Update _updateAllRidersMarkers() to use FeatureCollection
### Step 6: Update _updateRiderMarker() to update FeatureCollection
### Step 7: Keep interpolation logic but update FeatureCollection
### Step 8: Test with multiple drivers

## CURRENT STATUS:
- ✅ Map pitch fixed to 0.0 (flat view)
- ✅ _suvIcon variable commented out
- ✅ _loadCustomMarker() disabled
- ⏳ Need to implement FeatureCollection approach

## NEXT: Implement FeatureCollection ModelLayer
