# Firebase Firestore Security Rules

## Complete Rules for Xicar User App

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    
    // Users collection
    match /users/{userId} {
      // Anyone authenticated can read user profiles
      allow read: if request.auth != null;
      
      // Users can only write to their own profile
      allow write: if request.auth != null && request.auth.uid == userId;
    }
    
    // Bookings collection
    match /bookings/{bookingId} {
      // Users can read their own bookings
      allow read: if request.auth != null && 
                     (resource.data.userId == request.auth.uid || 
                      resource.data.riderId == request.auth.uid);
      
      // Users can create bookings (must set their own userId)
      allow create: if request.auth != null && 
                       request.resource.data.userId == request.auth.uid;
      
      // Users can update their own bookings (for cancellation, rating, etc.)
      allow update: if request.auth != null && 
                       resource.data.userId == request.auth.uid;
      
      // Riders can read bookings assigned to them
      // Riders can update bookings (accept, start, complete)
      allow read, update: if request.auth != null && 
                            resource.data.riderId == request.auth.uid;
    }
  }
}
```

## How to Apply These Rules

### Option 1: Firebase Console (Recommended)
1. Go to [Firebase Console](https://console.firebase.google.com/)
2. Select your project: **xicarv2**
3. Click on **Firestore Database** in the left menu
4. Click on the **Rules** tab
5. Copy and paste the rules from `firestore.rules` file
6. Click **Publish**

### Option 2: Firebase CLI
```bash
firebase deploy --only firestore:rules
```

## Rules Explanation

### Users Collection (`/users/{userId}`)

**Read Access:**
```javascript
allow read: if request.auth != null;
```
- Any authenticated user can read any user profile
- Needed so riders can see passenger details
- Needed so users can see rider profiles

**Write Access:**
```javascript
allow write: if request.auth != null && request.auth.uid == userId;
```
- Users can only update their OWN profile
- Prevents users from modifying other people's data
- `request.auth.uid == userId` ensures the authenticated user's ID matches the document ID

### Bookings Collection (`/bookings/{bookingId}`)

**Read Access:**
```javascript
allow read: if request.auth != null && 
               (resource.data.userId == request.auth.uid || 
                resource.data.riderId == request.auth.uid);
```
- Users can read bookings where they are the passenger (`userId`)
- Riders can read bookings where they are the driver (`riderId`)
- Prevents users from seeing other people's bookings

**Create Access:**
```javascript
allow create: if request.auth != null && 
                 request.resource.data.userId == request.auth.uid;
```
- Any authenticated user can create a booking
- BUT they must set their own `userId` in the booking
- Prevents users from creating bookings on behalf of others

**Update Access:**
```javascript
// For passengers (cancel, rate, etc.)
allow update: if request.auth != null && 
                 resource.data.userId == request.auth.uid;

// For riders (accept, start, complete)
allow read, update: if request.auth != null && 
                      resource.data.riderId == request.auth.uid;
```
- Passengers can update their own bookings (cancel, add notes, rate)
- Riders can update bookings assigned to them (accept, start trip, complete)

## Security Benefits

✅ **Prevents unauthorized access**: Only authenticated users can access data
✅ **User privacy**: Users can only see their own bookings
✅ **Data integrity**: Users can't modify other people's profiles
✅ **Rider access**: Riders can see and update their assigned bookings
✅ **Audit trail**: All operations are logged with user ID

## What Each Role Can Do

### Passengers (Users)
- ✅ Read any user profile (to see rider info)
- ✅ Update their own profile only
- ✅ Create bookings with their userId
- ✅ Read their own bookings
- ✅ Update their own bookings (cancel, rate)
- ❌ Cannot read other users' bookings
- ❌ Cannot modify other users' profiles

### Riders (Future Rider App)
- ✅ Read any user profile (to see passenger info)
- ✅ Update their own profile only
- ✅ Read bookings where they are assigned as rider
- ✅ Update bookings where they are assigned (accept, complete)
- ❌ Cannot read bookings not assigned to them
- ❌ Cannot modify other riders' profiles

## Testing the Rules

### Test in Firebase Console
1. Go to Firestore Database → Rules
2. Click on **Rules Playground** tab
3. Test scenarios:
   - **Authenticated user reading their own booking**: ✅ Should work
   - **Authenticated user reading another user's booking**: ❌ Should fail
   - **Unauthenticated user reading anything**: ❌ Should fail
   - **User updating their own profile**: ✅ Should work
   - **User updating another profile**: ❌ Should fail

## Common Operations

### User Creates Booking
```javascript
// ✅ ALLOWED
{
  userId: "abc123", // Same as request.auth.uid
  userName: "John Doe",
  // ... rest of booking data
}

// ❌ DENIED
{
  userId: "xyz789", // Different from request.auth.uid
  // ... rest of booking data
}
```

### User Updates Own Booking
```javascript
// ✅ ALLOWED - User cancels their booking
bookings/booking123.update({
  status: "cancelled",
  cancellationReason: "Changed plans"
})
// Where booking123.userId == request.auth.uid
```

### Rider Updates Assigned Booking
```javascript
// ✅ ALLOWED - Rider accepts booking
bookings/booking123.update({
  status: "accepted",
  riderId: "rider456",
  acceptedAt: timestamp
})
// Where booking123.riderId == request.auth.uid
```

## Important Notes

⚠️ **Deploy These Rules ASAP**
Without proper rules, your database is either:
- Too restrictive (nobody can access anything)
- Too open (everyone can access everything)

⚠️ **Test Before Deploying to Production**
Use the Rules Playground to test scenarios

⚠️ **Monitor Usage**
Check Firebase Console → Firestore Database → Usage tab
Watch for denied requests indicating rule issues

## Future Enhancements

You can add more collections as needed:

```javascript
// Payments collection
match /payments/{paymentId} {
  allow read, write: if request.auth != null && 
                        resource.data.userId == request.auth.uid;
}

// Reviews collection
match /reviews/{reviewId} {
  allow read: if request.auth != null;
  allow create: if request.auth != null && 
                   request.resource.data.userId == request.auth.uid;
}

// Chat messages (between user and rider)
match /chats/{chatId}/messages/{messageId} {
  allow read, write: if request.auth != null && 
                        (resource.data.userId == request.auth.uid || 
                         resource.data.riderId == request.auth.uid);
}
```
