# Xicar App - Firebase/Firestore Structure

This document describes the complete Firebase structure used by the Xicar passenger app.

---

## 📊 Firestore Collections Overview

```
Firestore Database
├── users/                    # User accounts & profiles
├── bookings/                 # All ride bookings
├── riders/                   # Driver information (from driver app)
├── payments/                 # Payment records (top-ups, ride payments)
├── walletTransactions/       # Wallet transaction history
├── savedRides/               # User's saved/favorite locations
├── savedPlaces/              # User's saved places
├── DriversRating/            # Driver ratings from users
├── RatingsAndReview/         # Ratings and reviews
├── DriverCleanliness/        # Driver cleanliness ratings
├── FareSettings/             # Dynamic fare configuration
├── CancellationFees/         # Cancellation fee settings
├── Payments/                 # Capital P - alternate payment records
├── Admin/                    # Admin users & settings
└── riderBookingSettings/     # Driver booking preferences
```

---

## 👤 `users` Collection

Stores all passenger/booker user accounts.

**Document ID:** `{userId}` (Firebase Auth UID)

| Field | Type | Description |
|-------|------|-------------|
| `uid` | string | User's Firebase Auth UID |
| `email` | string | User's email address |
| `fullName` | string | Full name of user |
| `phoneNumber` | string | Phone number (verified) |
| `profileImageUrl` | string | URL to profile photo in Firebase Storage |
| `role` | string | Always `"booker"` for passenger app |
| `emailVerified` | boolean | Whether email is verified |
| `phoneVerified` | boolean | Whether phone is verified |
| `phoneVerifiedAt` | timestamp | When phone was verified |
| **`walletBalance`** | number | 💰 **User's current wallet balance (₱)** |
| `reviews` | array | Array of review objects |
| `rating` | number | User's average rating |
| `totalRatings` | number | Total number of ratings received |
| `fcmToken` | string | Firebase Cloud Messaging token for push notifications |
| `createdAt` | timestamp | Account creation date |
| `lastLogin` | timestamp | Last login timestamp |
| `hasSeenWelcome` | boolean | Whether user has seen welcome message |
| `lastTopUp` | timestamp | Last wallet top-up time |
| `lastTopUpAmount` | number | Amount of last top-up |

### Subcollections under `users/{userId}/`:

#### `transactions/`
**User's wallet transaction history**

| Field | Type | Description |
|-------|------|-------------|
| `type` | string | `"payment"`, `"topup"`, `"refund"` |
| `amount` | number | Transaction amount (negative for payments) |
| `description` | string | Transaction description |
| `bookingId` | string | Related booking ID (if applicable) |
| `paymentMethod` | string | Payment method used |
| `createdAt` | timestamp | Transaction timestamp |

#### `saved_cards/`
**Saved credit/debit cards (tokenized)**

| Field | Type | Description |
|-------|------|-------------|
| `cardNumber` | string | Masked card number (e.g., "****1234") |
| `cardType` | string | Card type (Visa, Mastercard) |
| `tokenId` | string | Xendit card token |
| `expiryMonth` | string | Expiry month |
| `expiryYear` | string | Expiry year |
| `isDefault` | boolean | Default card flag |
| `createdAt` | timestamp | When card was saved |

#### `linked_ewallets/`
**Linked e-wallet accounts**

| Field | Type | Description |
|-------|------|-------------|
| `type` | string | `"gcash"`, `"maya"` |
| `accountNumber` | string | Linked phone number |
| `isLinked` | boolean | Link status |
| `linkedAt` | timestamp | When linked |

#### `booking_history/`
**Quick access to frequently used routes**

| Field | Type | Description |
|-------|------|-------------|
| `pickupLocation` | string | Pickup address |
| `destination` | string | Destination address |
| `pickupLatitude` | number | Pickup latitude |
| `pickupLongitude` | number | Pickup longitude |
| `destinationLatitude` | number | Destination latitude |
| `destinationLongitude` | number | Destination longitude |
| `frequency` | number | Times this route was used |
| `lastUsed` | timestamp | Last time this route was used |

---

## 🚗 `bookings` Collection

Stores all ride bookings (pending, active, completed, cancelled, expired).

**Document ID:** Auto-generated

| Field | Type | Description |
|-------|------|-------------|
| **User Info** | | |
| `userId` | string | Booker's user ID |
| `userName` | string | Booker's name |
| `userEmail` | string | Booker's email |
| `userPhone` | string | Booker's phone |
| `userProfileImage` | string | Booker's profile image URL |
| `userRating` | number | Booker's rating |
| `userFcmToken` | string | For push notifications |
| **Location** | | |
| `pickupLocation` | string | Pickup address text |
| `pickupLatitude` | number | Pickup latitude |
| `pickupLongitude` | number | Pickup longitude |
| `pickupDetails` | string | Pickup instructions |
| `destination` | string | Destination address |
| `destinationLatitude` | number | Destination latitude |
| `destinationLongitude` | number | Destination longitude |
| `destinationDetails` | string | Destination instructions |
| `stops` | array | Multi-stop coordinates |
| `stopAddresses` | array | Multi-stop addresses |
| **Booking Details** | | |
| `fare` | number | Total fare amount |
| `fareBreakdown` | map | Detailed fare breakdown |
| `bookingType` | string | `"now"` or `"later"` |
| `scheduledDateTime` | timestamp | Scheduled ride time (if later) |
| `scheduledDate` | timestamp | Date portion only |
| `scheduledTime` | string | Time string "HH:mm" |
| **`status`** | string | `"pending"`, `"scheduled"`, `"accepted"`, `"started"`, `"completed"`, `"cancelled"`, **`"expired"`** |
| `notes` | string | Special instructions |
| `quietRide` | boolean | Quiet ride preference |
| **Payment** | | |
| `paymentMethod` | string | `"cash"`, `"wallet"`, `"gcash"`, `"maya"`, `"card"` |
| `chargeId` | string | Xendit charge ID (for refunds) |
| `isPaid` | boolean | Whether ride is pre-paid |
| `paymentStatus` | string | `"paid"`, `"unpaid"` |
| **`refundStatus`** | string | `null`, `"refunded"`, `"pending_manual"`, `"failed"` |
| `refundId` | string | Xendit refund ID |
| `refundAmount` | number | Amount refunded |
| `refundedAt` | timestamp | When refunded |
| `refundReason` | string | Reason for refund |
| `refundRequired` | boolean | Flag for manual refund needed |
| `refundError` | string | Error if refund failed |
| **Driver Info** (filled when accepted) | | |
| `riderId` | string | Driver's user ID |
| `riderName` | string | Driver's name |
| `riderPhone` | string | Driver's phone |
| `riderPlateNumber` | string | Vehicle plate number |
| `riderCarModel` | string | Vehicle model |
| `riderRating` | number | Driver's rating |
| `riderProfileImage` | string | Driver's profile image |
| **Timestamps** | | |
| `createdAt` | timestamp | Booking creation |
| `updatedAt` | timestamp | Last update |
| `acceptedAt` | timestamp | When driver accepted |
| `startedAt` | timestamp | When ride started |
| `completedAt` | timestamp | When ride completed |
| `cancelledAt` | timestamp | When cancelled |
| `cancellationReason` | string | Why cancelled |
| **Rating** | | |
| `userRating` | number | Rating given by user |
| `userReview` | string | Review text |
| `ratedAt` | timestamp | When rated |
| **Notifications** | | |
| `notificationSent` | boolean | 30-min reminder sent |
| `notificationSentAt` | timestamp | When sent |
| `rideReadyNotificationSent` | boolean | Ride time notification |
| `rideReadyNotificationSentAt` | timestamp | When sent |

---

## 💳 `payments` Collection

Records of all payments (wallet top-ups, ride payments).

**Document ID:** Auto-generated

| Field | Type | Description |
|-------|------|-------------|
| `userId` | string | User who made payment |
| `orderId` | string | Internal order ID |
| `amount` | number | Payment amount |
| `paymentMethod` | string | `"gcash"`, `"maya"`, `"card"` |
| `status` | string | `"pending"`, `"paid"`, `"failed"`, `"expired"` |
| `paymentId` | string | Xendit payment ID |
| `externalId` | string | External reference ID |
| `description` | string | Payment description |
| `createdAt` | timestamp | Payment creation |
| `updatedAt` | timestamp | Last update |
| `processedAt` | timestamp | When payment completed |

---

## 💰 `walletTransactions` Collection

Global wallet transaction records (used by Firebase Functions for refunds).

| Field | Type | Description |
|-------|------|-------------|
| `userId` | string | User ID |
| `type` | string | `"topup"`, `"payment"`, `"refund"` |
| `amount` | number | Transaction amount |
| `description` | string | Description |
| `bookingId` | string | Related booking |
| `createdAt` | timestamp | Transaction time |

---

## 🏠 `savedRides` Collection

User's saved/favorite ride locations.

**Document ID:** `{userId}`

| Field | Type | Description |
|-------|------|-------------|
| `homeLocation` | map | `{address, latitude, longitude}` |
| `workLocation` | map | `{address, latitude, longitude}` |
| `otherLocations` | array | Array of saved location maps |
| `updatedAt` | timestamp | Last update |

---

## 🚕 `riders` Collection

Driver information (managed by driver app).

**Document ID:** `{riderId}`

| Field | Type | Description |
|-------|------|-------------|
| `uid` | string | Driver's UID |
| `fullName` | string | Driver's name |
| `phoneNumber` | string | Phone number |
| `email` | string | Email |
| `profileImageUrl` | string | Profile photo |
| `plateNumber` | string | Vehicle plate number |
| `carModel` | string | Vehicle model |
| `rating` | number | Average rating |
| `totalRatings` | number | Number of ratings |
| `isOnline` | boolean | Currently accepting rides |
| `location` | geopoint | Current GPS location |
| `fcmToken` | string | Push notification token |

---

## ⭐ `DriversRating` Collection

Aggregated driver ratings from passengers.

**Document ID:** `{riderId}`

| Field | Type | Description |
|-------|------|-------------|
| `riderId` | string | Driver ID |
| `ratings` | array | Array of individual ratings |
| `averageRating` | number | Calculated average |
| `totalRatings` | number | Total count |
| `updatedAt` | timestamp | Last update |

---

## 🧹 `DriverCleanliness` Collection

Driver cleanliness ratings (separate metric).

**Document ID:** `{riderId}`

| Field | Type | Description |
|-------|------|-------------|
| `riderId` | string | Driver ID |
| `ratings` | array | Cleanliness ratings |
| `average` | number | Average cleanliness score |

---

## ⚙️ `FareSettings` Collection

Dynamic fare configuration (fetched from Firebase).

**Document ID:** `settings` (singleton)

| Field | Type | Description |
|-------|------|-------------|
| `baseFare` | number | Base fare (₱) |
| `perKmRate` | number | Rate per kilometer |
| `perMinuteRate` | number | Rate per minute |
| `minimumFare` | number | Minimum fare |
| `bookingFee` | number | Platform booking fee |
| `nightSurchargePercent` | number | Night surcharge % |
| `peakSurchargePercent` | number | Peak hours surcharge % |
| `updatedAt` | timestamp | Last update |

---

## 🚫 `CancellationFees` Collection

Cancellation fee structure.

**Document ID:** `settings`

| Field | Type | Description |
|-------|------|-------------|
| `feePercentage` | number | % of fare as cancellation fee |
| `minimumFee` | number | Minimum cancellation fee |
| `freeWindowMinutes` | number | Free cancellation window |
| `enabled` | boolean | Whether fees are enabled |

---

## 🔔 `riderBookingSettings` Collection

Driver-specific booking preferences.

**Document ID:** `{riderId}`

| Field | Type | Description |
|-------|------|-------------|
| `acceptScheduledRides` | boolean | Accept scheduled bookings |
| `maxDistance` | number | Max pickup distance (km) |
| `preferredAreas` | array | Preferred pickup areas |

---

## 👨‍💼 `Admin` Collection

Admin users for dashboard access.

**Document ID:** `{adminId}`

| Field | Type | Description |
|-------|------|-------------|
| `email` | string | Admin email |
| `role` | string | Admin role level |
| `fcmToken` | string | For admin notifications |

---

## 🔥 Firebase Cloud Functions

| Function | Trigger | Description |
|----------|---------|-------------|
| `notifyDriversNewBooking` | Firestore onCreate (bookings) | Notify nearby drivers of new booking |
| `notifyUserOrderAccepted` | Firestore onUpdate (bookings) | Notify user when driver accepts |
| `notifyUserPickedUp` | Firestore onUpdate (bookings) | Notify user when picked up |
| `notifyUserRideCompleted` | Firestore onUpdate (bookings) | Notify user when ride completed |
| `checkScheduledBookings` | Pub/Sub (every 5 min) | Check and notify for scheduled rides |
| `notifyRidersScheduledBookings` | Pub/Sub (every 5 min) | Notify drivers of upcoming scheduled rides |
| `notifyRideReady` | Pub/Sub (every 1 min) | Notify when scheduled ride time arrives |
| **`expirePendingBookings`** | Pub/Sub (every 5 min) | **Expire bookings after 30 min, process refunds** |
| `notifyUserOnChatReply` | Firestore onCreate (messages) | Chat message notifications |
| `notifyAdminsAgentRequested` | Firestore onCreate | Admin notification for agent requests |
| `notifyDriverTipAdded` | Firestore onUpdate (bookings) | Notify driver of tip |
| `keepRenderAlive` | Pub/Sub (every 10 min) | Keep Render backend active |
| `sendTestNotification` | HTTPS callable | Test push notifications |

---

## 📱 Firebase Storage Structure

```
Firebase Storage
├── profile_images/
│   └── {userId}/
│       └── profile.jpg
├── booking_receipts/
│   └── {bookingId}/
│       └── receipt.pdf
└── chat_media/
    └── {chatId}/
        └── {messageId}.jpg
```

---

## 🔐 Firestore Security Rules

Key rules applied:

```javascript
// Users can only read/write their own data
match /users/{userId} {
  allow read, write: if request.auth != null && request.auth.uid == userId;
}

// Bookings - users can create and read their own
match /bookings/{bookingId} {
  allow create: if request.auth != null;
  allow read, update: if request.auth != null && 
    (resource.data.userId == request.auth.uid || resource.data.riderId == request.auth.uid);
}

// Payments - users can read their own
match /payments/{paymentId} {
  allow read: if request.auth != null && resource.data.userId == request.auth.uid;
}
```

---

## 🔄 Data Flow Examples

### Wallet Top-Up Flow:
```
1. User initiates top-up in app
2. App calls Xendit backend → creates payment link
3. User pays via GCash/Maya
4. Xendit webhook → updates payment status
5. Firebase Function → updates users/{userId}/walletBalance
6. users/{userId}/transactions → records transaction
```

### Booking with Wallet Payment:
```
1. User creates booking with paymentMethod: "wallet"
2. App deducts from users/{userId}/walletBalance
3. users/{userId}/transactions → records deduction
4. bookings/{bookingId} created with isPaid: true
5. Driver accepts → ride proceeds
```

### Booking Cancellation with Refund:
```
1. User cancels booking
2. bookings/{bookingId}.status → "cancelled"
3. If isPaid && (gcash|maya|card):
   a. App calls Xendit backend /api/payments/refunds/auto
   b. Backend processes Xendit refund
   c. bookings/{bookingId}.refundStatus → "refunded"
4. User notified of refund
```

### Booking Expiration (30 min):
```
1. expirePendingBookings function runs every 5 min
2. Finds bookings with status:"pending" older than 30 min
3. Updates status to "expired"
4. Sends push notification to user
5. If isPaid:
   - wallet → refunds to walletBalance
   - gcash/maya → calls Xendit refund API
6. Records in walletTransactions (for wallet refunds)
```

---

## 📊 Quick Reference: Where is Data Stored?

| Data | Location |
|------|----------|
| **User wallet balance** | `users/{userId}.walletBalance` |
| **Wallet transaction history** | `users/{userId}/transactions/` |
| **Booking history** | `bookings/` (query by userId) |
| **Frequent routes** | `users/{userId}/booking_history/` |
| **Saved cards** | `users/{userId}/saved_cards/` |
| **Linked e-wallets** | `users/{userId}/linked_ewallets/` |
| **Saved places (home/work)** | `savedRides/{userId}` |
| **Payment records** | `payments/` |
| **Driver ratings** | `DriversRating/{riderId}` |
| **Fare settings** | `FareSettings/settings` |
| **FCM tokens** | `users/{userId}.fcmToken` |
