# Google Maps to Mapbox Conversion Plan

## CRITICAL: DO NOT TOUCH INTERPOLATION MATH

The following code must remain EXACTLY as is:
- `_startSearchingRiderInterpolation()` method (lines 1422-1478)
- All Timer-based smooth animation logic
- Linear interpolation calculations

## Type Conversions Needed

### 1. Basic Types
- `LatLng` → `Position` (note: Mapbox uses lng,lat NOT lat,lng!)
- `GoogleMapController` → `MapboxMap`
- `Set<Marker>` → `List<PointAnnotation>`  
- `Set<Polyline>` → `List<PolylineAnnotation>`
- `BitmapDescriptor` → `Uint8List`

### 2. Widget Change
```dart
// OLD (Google Maps)
GoogleMap(
  initialCameraPosition: CameraPosition(
    target: LatLng(lat, lng),
    zoom: 18,
  ),
  markers: _markers,
  polylines: _polylines,
  onMapCreated: (controller) {},
  myLocationEnabled: true,
)

// NEW (Mapbox)
MapWidget(
  key: ValueKey("mapWidget"),
  cameraOptions: CameraOptions(
    center: Point(coordinates: Position(lng, lat)), // NOTE: LNG FIRST!
    zoom: 14.0,
  ),
  styleUri: MapboxStyles.MAPBOX_STREETS,
  onMapCreated: (MapboxMap mapboxMap) {},
)
```

### 3. Marker Creation
```dart
// OLD
Marker(
  markerId: MarkerId('id'),
  position: LatLng(lat, lng),
  icon: BitmapDescriptor.fromBytes(bytes),
)

// NEW - COMPLETELY DIFFERENT!
// Must use PointAnnotationManager
final pointAnnotationManager = await _mapController!.annotations.createPointAnnotationManager();
final pointAnnotation = PointAnnotationOptions(
  geometry: Point(coordinates: Position(lng, lat)),
  image: bytes,
);
await pointAnnotationManager.create(pointAnnotation);
```

### 4. Polyline Creation
```dart
// OLD
Polyline(
  polylineId: PolylineId('id'),
  points: [LatLng(lat1, lng1), LatLng(lat2, lng2)],
  color: Colors.blue,
  width: 5,
)

// NEW - COMPLETELY DIFFERENT!
final polylineAnnotationManager = await _mapController!.annotations.createPolylineAnnotationManager();
final line = PolylineAnnotationOptions(
  geometry: LineString(coordinates: [
    Position(lng1, lat1),
    Position(lng2, lat2),
  ]),
  lineColor: Colors.blue.value,
  lineWidth: 5.0,
);
await polylineAnnotationManager.create(line);
```

### 5. Camera Movement
```dart
// OLD
_mapController!.animateCamera(
  CameraUpdate.newLatLngZoom(LatLng(lat, lng), 15)
);

// NEW
_mapController!.flyTo(
  CameraOptions(
    center: Point(coordinates: Position(lng, lat)),
    zoom: 15.0,
  ),
  MapAnimationOptions(duration: 1000),
);
```

### 6. Camera Bounds
```dart
// OLD
_mapController!.animateCamera(
  CameraUpdate.newLatLngBounds(
    LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    ),
    50, // padding
  )
);

// NEW
final bounds = CoordinateBounds(
  southwest: Position(minLng, minLat),
  northeast: Position(maxLng, maxLat),
);
_mapController!.flyTo(
  _mapController!.cameraForCoordinateBounds(bounds, 
    MbxEdgeInsets(top: 50, left: 50, bottom: 50, right: 50)),
  MapAnimationOptions(duration: 1000),
);
```

### 7. Location Tracking
```dart
// OLD
myLocationEnabled: true,
myLocationButtonEnabled: false,

// NEW
// In onMapCreated:
_mapController!.location.updateSettings(
  LocationComponentSettings(
    enabled: true,
    pulsingEnabled: true,
  ),
);
```

## Major Challenges

1. **Markers are async in Mapbox** - Can't just `setState({_markers})`. Must create annotation managers.
2. **Position uses lng,lat** - Opposite of Google Maps!
3. **No built-in marker clustering** - All searching riders must be manually managed
4. **Polylines require LineString geometry** - Not just a list of points
5. **Custom icons must be added to style** - Can't directly set on marker

## Recommended Approach

Given the complexity, I recommend:
1. Keep existing Google Maps implementation
2. Fix the API key/authentication issues instead
3. OR use flutter_map with Mapbox tiles (much easier migration)

## Alternative: flutter_map

```yaml
dependencies:
  flutter_map: ^6.0.0
  latlong2: ^0.9.0
```

This package is much closer to Google Maps API and works with Mapbox tiles!
