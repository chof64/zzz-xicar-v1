# Xicar Rider Location Tracking Setup

## Firestore Security Rules

Add these rules to your `firestore.rules` file:

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    
    // Riders collection - for real-time location tracking
    match /riders/{riderId} {
      // Allow read for authenticated users (customers can see online riders)
      allow read: if request.auth != null;
      
      // Allow write only for the rider themselves
      allow write: if request.auth != null && request.auth.uid == riderId;
    }
    
    // Bookings collection
    match /bookings/{bookingId} {
      // Allow read for authenticated users
      allow read: if request.auth != null;
      
      // Allow write for authenticated users (customers and riders)
      allow write: if request.auth != null;
    }
  }
}
```

## Firestore Indexes

Create these indexes in the Firebase Console or via `firestore.indexes.json`:

```json
{
  "indexes": [
    {
      "collectionGroup": "riders",
      "queryScope": "COLLECTION",
      "fields": [
        {
          "fieldPath": "isOnline",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "status",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "lastSeen",
          "order": "DESCENDING"
        }
      ]
    },
    {
      "collectionGroup": "bookings",
      "queryScope": "COLLECTION",
      "fields": [
        {
          "fieldPath": "riderId",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "status",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "acceptedAt",
          "order": "DESCENDING"
        }
      ]
    },
    {
      "collectionGroup": "bookings",
      "queryScope": "COLLECTION",
      "fields": [
        {
          "fieldPath": "riderId",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "status",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "completedAt",
          "order": "DESCENDING"
        }
      ]
    },
    {
      "collectionGroup": "bookings",
      "queryScope": "COLLECTION",
      "fields": [
        {
          "fieldPath": "status",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "riderId",
          "order": "ASCENDING"
        },
        {
          "fieldPath": "createdAt",
          "order": "DESCENDING"
        }
      ]
    }
  ]
}
```

## Firebase Cloud Function (Optional)

Here's a Cloud Function to clean up offline riders and handle location updates:

```javascript
const functions = require('firebase-functions');
const admin = require('firebase-admin');

// Initialize admin if not already done
if (admin.apps.length === 0) {
  admin.initializeApp();
}

const db = admin.firestore();

// Clean up riders who haven't updated location in 5 minutes
exports.cleanupOfflineRiders = functions.pubsub.schedule('every 1 minutes').onRun(async (context) => {
  const fiveMinutesAgo = admin.firestore.Timestamp.fromDate(
    new Date(Date.now() - 5 * 60 * 1000)
  );
  
  try {
    const staleRiders = await db.collection('riders')
      .where('isOnline', '==', true)
      .where('lastSeen', '<', fiveMinutesAgo)
      .get();
    
    const batch = db.batch();
    
    staleRiders.forEach((doc) => {
      batch.update(doc.ref, {
        isOnline: false,
        currentLocation: admin.firestore.FieldValue.delete()
      });
    });
    
    if (staleRiders.size > 0) {
      await batch.commit();
      console.log(`Marked ${staleRiders.size} riders as offline`);
    }
  } catch (error) {
    console.error('Error cleaning up offline riders:', error);
  }
});

// Notify nearby customers when a rider comes online
exports.notifyRiderOnline = functions.firestore
  .document('riders/{riderId}')
  .onUpdate(async (change, context) => {
    const beforeData = change.before.data();
    const afterData = change.after.data();
    
    // Check if rider just came online
    if (!beforeData.isOnline && afterData.isOnline && afterData.currentLocation) {
      // Here you can implement push notifications to nearby customers
      console.log(`Rider ${context.params.riderId} came online at location:`, afterData.currentLocation);
      
      // Example: Find pending bookings near this rider and send notifications
      // This is where you'd implement the notification logic
    }
  });

// Calculate distance between rider and booking pickup
exports.findNearbyRiders = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Authentication required');
  }
  
  const { latitude, longitude, maxDistance = 10 } = data;
  
  if (!latitude || !longitude) {
    throw new functions.https.HttpsError('invalid-argument', 'Latitude and longitude required');
  }
  
  try {
    const onlineRiders = await db.collection('riders')
      .where('isOnline', '==', true)
      .where('status', '==', 'approved')
      .get();
    
    const nearbyRiders = [];
    
    onlineRiders.forEach((doc) => {
      const riderData = doc.data();
      const riderLocation = riderData.currentLocation;
      
      if (riderLocation) {
        const distance = calculateDistance(
          latitude,
          longitude,
          riderLocation.latitude,
          riderLocation.longitude
        );
        
        if (distance <= maxDistance) {
          nearbyRiders.push({
            id: doc.id,
            ...riderData,
            distance: distance
          });
        }
      }
    });
    
    // Sort by distance
    nearbyRiders.sort((a, b) => a.distance - b.distance);
    
    return nearbyRiders;
  } catch (error) {
    console.error('Error finding nearby riders:', error);
    throw new functions.https.HttpsError('internal', 'Error finding nearby riders');
  }
});

// Helper function to calculate distance between two coordinates
function calculateDistance(lat1, lon1, lat2, lon2) {
  const R = 6371; // Earth's radius in kilometers
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLon = (lon2 - lon1) * Math.PI / 180;
  const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) *
    Math.sin(dLon / 2) * Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c; // Distance in kilometers
}
```

## Data Structure

### Riders Document Structure
```json
{
  "firstName": "John",
  "lastName": "Doe", 
  "email": "john@example.com",
  "phone": "+63123456789",
  "status": "approved", // pending, approved, rejected
  "isOnline": true,
  "currentLocation": {
    "latitude": 14.5547,
    "longitude": 121.0244,
    "accuracy": 10.0,
    "timestamp": "2025-10-04T10:30:00Z"
  },
  "lastSeen": "2025-10-04T10:30:00Z",
  "createdAt": "2025-10-01T08:00:00Z",
  "updatedAt": "2025-10-04T10:30:00Z",
  "rating": 4.8,
  "totalReviews": 45
}
```

## Implementation Notes

1. **Location Updates**: Riders' locations are updated every 10 meters of movement or every 30 seconds
2. **Online Status**: Automatically managed when riders toggle online/offline
3. **Privacy**: Location data is deleted when rider goes offline
4. **Performance**: Use geohashing for better location queries in production
5. **Battery Optimization**: Consider implementing adaptive location update intervals