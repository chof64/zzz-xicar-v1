# Booking Confirmation & Firestore Integration

## Overview
Implemented a comprehensive booking confirmation modal that displays all trip details and saves complete booking information to Firestore, including user data, fare calculation, and trip details.

## Features

### 1. Booking Confirmation Modal
Beautiful bottom sheet modal that shows:

#### User Information
- Profile picture
- Full name
- Phone number
- User rating with star icon
- All data fetched from Firestore users collection

#### Trip Details
- **Pickup Location**: Green dot with full address
- **Destination**: Red dot with full address
- Visual connector line between locations

#### Pricing & Time
- **Estimated Time**: Calculated based on distance (assumes 30 km/h average speed)
- **Fare**: Auto-calculated using:
  - Base fare: ₱40.00
  - Per km rate: ₱15.00
  - Minimum fare: ₱40.00
  - Formula: `₱40 + (distance_km × ₱15)`

#### Payment Information
- Payment method indicator (defaults to "Cash")
- Ready for future payment integrations

#### Actions
- **Confirm & Book Ride**: Creates booking in Firestore and proceeds
- **Cancel**: Closes modal without booking
- Loading state with spinner during booking creation

### 2. Booking Service (`booking_service.dart`)

#### Core Functions

**`calculateFare()`**
- Uses Haversine formula to calculate distance
- Accurate distance calculation considering Earth's curvature
- Returns fare in PHP (₱)

**`calculateEstimatedTime()`**
- Calculates trip duration based on distance
- Assumes 30 km/h average city speed
- Returns formatted string (e.g., "15 mins", "1 hr 20 mins")

**`createBooking()`**
- Creates booking document in Firestore
- Saves to `bookings` collection
- Returns booking ID for tracking

#### Firestore Structure

**Collection**: `bookings`

**Document Fields**:
```dart
{
  // User Information (from users collection)
  'userId': 'user_firebase_uid',
  'userName': 'Full Name',
  'userEmail': 'user@example.com',
  'userPhone': '+63 123 456 7890',
  'userProfileImage': 'https://...',
  'userRating': 4.5,
  
  // Location Information
  'pickupLocation': 'Full pickup address',
  'pickupLatitude': 14.5995,
  'pickupLongitude': 120.9842,
  'destination': 'Full destination address',
  'destinationLatitude': 14.6091,
  'destinationLongitude': 121.0223,
  
  // Booking Details
  'fare': 125.50,
  'status': 'pending', // pending, accepted, in_progress, completed, cancelled
  'paymentMethod': 'cash',
  'paymentStatus': 'unpaid',
  'notes': '',
  
  // Timestamps
  'createdAt': Timestamp,
  'updatedAt': Timestamp,
  'acceptedAt': null,
  'startedAt': null,
  'completedAt': null,
  'cancelledAt': null,
  
  // Rider Information (filled when rider accepts)
  'riderId': null,
  'riderName': null,
  'riderPhone': null,
  'riderPlateNumber': null,
  'riderCarModel': null,
  'riderRating': null,
  'riderProfileImage': null,
  
  // Trip Information
  'cancellationReason': null,
}
```

### 3. User Flow

1. **User sets pickup and destination**
2. **User clicks "Book a Ride"**
3. **System fetches user data** from Firestore
4. **System calculates**:
   - Distance between locations
   - Fare based on distance
   - Estimated travel time
5. **Confirmation modal appears** showing:
   - User info with profile picture
   - Complete trip details
   - Calculated fare and time
   - Payment method
6. **User reviews all details**
7. **User clicks "Confirm & Book Ride"**
8. **System creates booking** in Firestore with:
   - All user data (name, phone, email, rating, profile image)
   - Complete location details
   - Fare and payment info
   - Timestamps
   - Status set to "pending"
9. **Success message** shown
10. **Navigate to booking flow** screen (rider search)

### 4. Why This Design?

#### Complete User Data in Bookings
All user information is duplicated in the booking document because:
- **Fast rider access**: Rider app can display user details instantly
- **Historical records**: User data preserved even if profile changes
- **No extra queries**: Rider doesn't need to fetch user profile separately
- **Reliability**: Booking data complete and self-contained

#### Calculated Fare
- **Transparent pricing**: Users see exact fare before confirming
- **Distance-based**: Fair pricing based on actual distance
- **Minimum fare**: Ensures drivers earn minimum amount
- **No surprises**: Users know cost upfront

#### Status Tracking
Booking status progression:
1. `pending` - Just created, waiting for rider
2. `accepted` - Rider accepted the booking
3. `in_progress` - Trip started, passenger picked up
4. `completed` - Trip finished successfully
5. `cancelled` - Booking cancelled by user or rider

### 5. Additional Service Methods

**`getUserBookings()`**
- Fetches all bookings for current user
- Ordered by creation date (newest first)
- Used for order history screen

**`cancelBooking()`**
- Updates booking status to "cancelled"
- Records cancellation reason
- Updates timestamp

**`listenToBooking()`**
- Real-time stream of booking updates
- Used to track booking status changes
- Notifies when rider accepts/arrives

**`rateRide()`**
- Allows user to rate completed ride
- Stores rating and review
- Updates rider's rating (to be implemented)

## Benefits

✅ **Complete Data**: All necessary user info saved with booking
✅ **Transparent Pricing**: Users see fare before confirming
✅ **Smooth UX**: Beautiful modal with all details
✅ **Firestore Ready**: Data structure ready for rider app
✅ **Real-time**: Status updates via Firestore listeners
✅ **Scalable**: Easy to add features (payment methods, ride types, etc.)
✅ **Professional**: GPS-accurate distance calculations

## Future Enhancements

- Multiple payment methods (GCash, card, etc.)
- Ride type selection (economy, premium, etc.)
- Promo codes and discounts
- Peak hour pricing
- Ride scheduling (book for later)
- Multiple stops support
- Ride sharing options

## Testing the Flow

1. Set pickup location
2. Set destination location
3. Click "Book a Ride"
4. Verify all details in modal:
   - Your profile shows correctly
   - Pickup and destination are correct
   - Fare is calculated
   - Estimated time is shown
5. Click "Confirm & Book Ride"
6. Check Firestore console:
   - New document in `bookings` collection
   - All fields populated correctly
   - User data included
7. Verify navigation to booking flow screen
8. Check success message appears

## Firestore Security Rules Needed

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /bookings/{bookingId} {
      // Users can read their own bookings
      allow read: if request.auth != null && 
                     resource.data.userId == request.auth.uid;
      
      // Users can create bookings
      allow create: if request.auth != null && 
                       request.resource.data.userId == request.auth.uid;
      
      // Users can update their own bookings (for cancellation)
      allow update: if request.auth != null && 
                       resource.data.userId == request.auth.uid;
      
      // Riders can read and update bookings assigned to them
      allow read, update: if request.auth != null && 
                            resource.data.riderId == request.auth.uid;
    }
  }
}
```
