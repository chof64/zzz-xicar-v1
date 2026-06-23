# Firebase Fare Settings Configuration

## Overview
The fare calculation system now fetches pricing settings from Firebase Firestore instead of hardcoding them in the app. This allows you to update fares dynamically without rebuilding and redeploying the app.

## Firebase Collection Structure

**Collection:** `FareSettings`  
**Document ID:** `Fare_Settings`

### Document Fields

```javascript
{
  "baseFare": 50,                    // (number) Base fare in PHP
  "bookingFee": 10,                  // (number) Booking fee added to user fare
  "distanceDeductionPercent": 15,    // (number) Discount % on distance (0-100)
  "perKilometer": 13.5,              // (number) Rate per kilometer
  "perMinute": 2,                    // (number) Rate per minute
  "timeDeductionPercent": 30,        // (number) Discount % on time (0-100)
  "updatedAt": "2025-11-22T10:16:32.652Z",  // (string) Last update timestamp
  "updatedBy": "admin"               // (string) Who updated the settings
}
```

## Current Settings (from Firebase)

- **Base Fare:** ₱50
- **Per Kilometer:** ₱13.50
- **Per Minute:** ₱2.00
- **Booking Fee:** ₱10
- **Distance Deduction:** 15% (means 85% of actual distance is charged)
- **Time Deduction:** 30% (means 70% of actual time is charged)

## How It Works

1. **Caching:** Settings are cached for 5 minutes to reduce Firebase reads and improve performance
2. **Fallback:** If Firebase is unreachable, the app uses default hardcoded values
3. **Auto-refresh:** Cache automatically refreshes every 5 minutes or when cleared manually

## Updating Fares

### Via Firebase Console
1. Go to Firebase Console → Firestore Database
2. Navigate to `FareSettings` collection
3. Open the `Fare_Settings` document
4. Update any field values
5. Update the `updatedAt` field with current timestamp
6. Update the `updatedBy` field with your identifier
7. Save changes

### Changes Take Effect
- Existing users: Within 5 minutes (cache refresh)
- New app sessions: Immediately
- To force immediate refresh: Clear cache using `FareCalculationService.clearCache()`

## Example Scenarios

### Scenario 1: Increase Base Fare
```javascript
{
  "baseFare": 60,  // Changed from 50 to 60
  "updatedAt": "2025-11-23T08:00:00.000Z",
  "updatedBy": "admin"
}
```

### Scenario 2: Remove Distance Discount
```javascript
{
  "distanceDeductionPercent": 0,  // Changed from 15 to 0 (no discount)
  "updatedAt": "2025-11-23T08:00:00.000Z",
  "updatedBy": "admin"
}
```

### Scenario 3: Increase Time Discount for Promotion
```javascript
{
  "timeDeductionPercent": 50,  // Changed from 30 to 50 (bigger discount)
  "updatedAt": "2025-11-23T08:00:00.000Z",
  "updatedBy": "admin"
}
```

## Implementation Details

### Affected Features
✅ Fare Breakdown Card (preview)
✅ Confirm Your Ride Modal
✅ Stop Feature (all segments)
✅ Booking creation
✅ Payment processing

### Code Changes
- `lib/services/fare_calculation_service.dart` - Now fetches from Firebase
- `lib/services/booking_service.dart` - Updated to async/await
- `lib/main.dart` - All fare calculations now use async methods

## Testing

To test fare updates:
1. Update settings in Firebase Console
2. Wait 5 minutes OR restart the app
3. Check fare preview to see new calculations
4. Verify all segments (pickup → destination, stops) use new rates

## Important Notes

⚠️ **Always update both `updatedAt` and `updatedBy` fields** when changing settings
⚠️ **Percentages** should be between 0-100 (not decimal)
⚠️ **Prices** should be positive numbers
⚠️ **Cache duration** is set to 5 minutes in the code
⚠️ **Minimum fare** is still hardcoded at ₱50 (can be made dynamic if needed)
