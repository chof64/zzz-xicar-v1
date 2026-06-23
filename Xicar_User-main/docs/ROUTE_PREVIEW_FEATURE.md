# Route Preview Feature

## Overview
Added a route preview button on the home screen that displays both pickup and destination locations with a blue route line connecting them, similar to Google Maps navigation.

## Features

### Route Preview Screen (`route_preview_screen.dart`)
- **Blue Route Line**: Shows the driving route between pickup and destination using Mapbox Directions API
- **Route Information**: Displays:
  - Estimated duration (e.g., "15 min" or "1 hr 20 min")
  - Total distance (e.g., "2.5 km" or "850 m")
- **Location Markers**:
  - Green circle for pickup location
  - Red circle for destination location
- **Address Display**: Shows full addresses for both locations
- **Auto-fit Bounds**: Automatically zooms to show the entire route
- **Close Button**: User can close preview and return to home screen

### User Flow
1. User sets pickup location on map
2. User sets destination location on map
3. **"View Route Preview" button appears** on home screen (outlined blue button with route icon)
4. User clicks button to see route preview showing:
   - Complete route with blue line
   - Duration and distance
   - Both locations marked
5. User reviews the route
6. User clicks "Close Preview" to return to home
7. User clicks "Book a Ride" to proceed with booking

### Technical Implementation

#### Mapbox Directions API
- Uses `https://api.mapbox.com/directions/v5/mapbox/driving/`
- Gets route geometry as GeoJSON LineString
- Calculates duration and distance

#### Map Components
- **LineLayer**: Draws the blue route line
  - Color: Blue (#2196F3)
  - Width: 5px
  - Rounded caps and joins
- **Point Annotations**: Pickup (green) and destination (red) markers
- **Camera Bounds**: Automatically fits route with padding

#### Integration with Main App
- Modified `_navigateToMap()` in `main.dart`
- Route preview shows automatically after destination is set
- Only proceeds to booking after user confirms route
- User can go back to adjust locations if needed

## Files Modified
1. **Created**: `lib/route_preview_screen.dart` - New route preview screen
2. **Modified**: `lib/main.dart` - Added route preview flow

## How It Works

### When Destination is Set
```dart
// After user sets destination, check if both locations exist
if (_pickupLatLng != null && _destinationLatLng != null) {
  _showRoutePreview(context); // Show route preview
}
```

### Route Preview Flow
```dart
// Fetch route from Mapbox API
_fetchRoute() -> Get route coordinates, duration, distance

// Draw on map
_drawRouteOnMap() -> Draw blue line + markers

// User confirms
onPressed: () {
  Navigator.pop(context, true); // Return to home
  _showBookingDialog(); // Open booking flow
}
```

## Visual Design
- **Top Bar**: White background with back button and "Route Preview" title
- **Map Area**: Full screen Mapbox map with route overlay
- **Bottom Card**: 
  - Rounded top corners
  - White background with shadow
  - Duration/distance icons and text
  - Pickup and destination addresses with colored dots
  - Blue "Confirm Route" button

## Benefits
- ✅ User can see the complete route before booking
- ✅ Clear visualization of pickup and destination
- ✅ Estimated time and distance for informed decisions
- ✅ Professional GPS-like experience
- ✅ Prevents booking errors with route confirmation
- ✅ Uses Mapbox Directions API for accurate routing
