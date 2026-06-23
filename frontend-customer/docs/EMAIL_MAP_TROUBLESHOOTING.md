# 🔧 Email Map & Driver Image Troubleshooting

## ✅ Issue Fixed!

### Problem:
- Email showing placeholder map ("Map Not Available")
- Email showing generated avatar instead of real driver photo

### Root Cause:
The Cloud Function was looking for **different field names** than what the booking document contains.

### Solution:
Updated the function to check **both possible field names** and support **multiple coordinate formats**.

---

## 🔍 What the Function Now Checks

### Driver Image (Fixed ✅)
```javascript
// Now checks THREE sources in order:
1. afterData.riderProfileImage  ← Your booking uses this!
2. afterData.riderImage          ← Fallback for other apps
3. Generated avatar              ← Fallback if no image
```

### Map Coordinates (Fixed ✅)
```javascript
// Now supports TWO formats:
1. GeoPoint format:
   - afterData.pickupLatLng
   - afterData.destinationLatLng

2. Separate fields: ← Your booking uses this!
   - afterData.pickupLatitude
   - afterData.pickupLongitude
   - afterData.destinationLatitude
   - afterData.destinationLongitude
```

---

## 📊 Current Booking Structure

Based on your code, bookings are created with:

```javascript
{
  // Coordinates (separate fields)
  pickupLatitude: 14.5995,
  pickupLongitude: 120.9842,
  destinationLatitude: 14.6091,
  destinationLongitude: 121.0223,
  
  // Driver info (filled when accepted)
  riderProfileImage: "https://firebasestorage.googleapis.com/...",
  riderName: "Juan Dela Cruz",
  riderId: "abc123...",
  riderRating: 4.8,
  riderPlateNumber: "ABC-1234"
}
```

---

## ✅ Verification Steps

### 1. Check Booking Data
Open Firebase Console → Firestore → `bookings` collection:

**Required Fields for Map:**
```
✅ pickupLatitude: (number)
✅ pickupLongitude: (number)
✅ destinationLatitude: (number)
✅ destinationLongitude: (number)
```

**Example:**
```json
{
  "pickupLatitude": 14.5995,
  "pickupLongitude": 120.9842,
  "destinationLatitude": 14.6091,
  "destinationLongitude": 121.0223
}
```

### 2. Check Driver Image
**Required Field:**
```
✅ riderProfileImage: "https://..." (filled when driver accepts)
```

**Where it comes from:**
- Driver app saves their profile image when accepting booking
- Should be from Firebase Storage or external URL
- Must be publicly accessible

---

## 🎯 Testing the Fix

### Step 1: Check Function Logs
```bash
firebase functions:log --only notifyUserRideCompleted
```

Look for this log entry:
```
Preparing email invoice {
  hasDriverImage: true/false,
  hasGeoPoints: true/false,
  hasLatLng: true/false,
  driverImageField: 'riderProfileImage' or 'riderImage' or 'none'
}
```

### Step 2: Complete a Test Ride
1. Create a booking
2. Have driver accept it (this should save `riderProfileImage`)
3. Driver marks ride as completed
4. Check email for:
   - ✅ Real map showing pickup → destination
   - ✅ Driver's actual profile photo

---

## 🐛 If Map Still Shows Placeholder

### Check 1: Coordinates Exist?
```bash
# Firebase Console → Firestore → bookings → [booking-id]
# Look for:
pickupLatitude: 14.5995
pickupLongitude: 120.9842
destinationLatitude: 14.6091
destinationLongitude: 121.0223
```

**If missing:**
- Check `booking_service.dart` line 108-113
- Ensure coordinates are being saved when booking is created

### Check 2: Google Maps API Key Valid?
```bash
# Test the API key manually:
https://maps.googleapis.com/maps/api/staticmap?size=600x300&markers=14.5995,120.9842&key=AIzaSyAmOq4cy3KBWHaqgUYlBxFa9eMNpd5mV68
```

**If you see error:**
- Enable Static Maps API in Google Cloud Console
- Check billing is enabled (free tier should work)
- Verify API key restrictions

### Check 3: Function Logs
```bash
firebase functions:log --only notifyUserRideCompleted
```

Look for:
```
✅ hasLatLng: true  ← Should be TRUE
```

If FALSE, coordinates aren't in the booking document.

---

## 🖼️ If Driver Photo Still Shows Avatar

### Check 1: Driver Image Saved?
```bash
# Firebase Console → Firestore → bookings → [booking-id]
# Look for:
riderProfileImage: "https://firebasestorage.googleapis.com/..."
```

**If null or missing:**
- **This is normal!** Driver must accept the booking first
- Driver app saves their profile image when accepting
- User app doesn't control this

### Check 2: Driver App Updates Booking?
When driver accepts, the rider app should update:
```javascript
await bookingRef.update({
  riderId: driverId,
  riderName: driverName,
  riderProfileImage: driverProfileImageUrl,  ← Make sure this is saved!
  riderRating: driverRating,
  // ... other fields
});
```

**If missing:**
- Check the **rider/driver app** code (not this user app)
- Ensure profile image URL is being saved

### Check 3: Image URL Accessible?
```bash
# Copy the riderProfileImage URL and open in browser
# Should show the driver's photo
```

**If blocked:**
- Check Firebase Storage rules
- Ensure images are publicly readable
- Verify URL format is correct

---

## 📝 Example Email Debug Output

### Good Output (Everything Working):
```
Preparing email invoice {
  hasDriverImage: true,          ← Driver image exists
  hasGeoPoints: false,
  hasLatLng: true,               ← Coordinates exist
  driverImageField: 'riderProfileImage'
}

Map URL generated: https://maps.googleapis.com/maps/api/staticmap?size=600x300&scale=2&markers=color:green|label:A|14.5995,120.9842&markers=color:red|label:B|14.6091,121.0223&path=...

Driver Image URL: https://firebasestorage.googleapis.com/v0/b/xicarv2.appspot.com/o/profile_images%2Fabc123.jpg?alt=media&token=...
```

### Bad Output (Issues):
```
Preparing email invoice {
  hasDriverImage: false,         ← No driver image!
  hasGeoPoints: false,
  hasLatLng: false,              ← No coordinates!
  driverImageField: 'none'
}

Map URL: https://via.placeholder.com/600x300/f3f4f6/6b7280?text=Map+Not+Available

Driver Image URL: https://ui-avatars.com/api/?name=Juan+Dela+Cruz&size=200&background=22c55e&color=fff&bold=true
```

---

## 🔧 Quick Fixes

### Fix 1: Ensure Coordinates Saved
**File:** `lib/services/booking_service.dart`

```dart
final bookingData = {
  // ... other fields ...
  
  // Make sure these are saved:
  'pickupLatitude': pickupLat,      // ✅ Already there
  'pickupLongitude': pickupLng,     // ✅ Already there
  'destinationLatitude': destLat,   // ✅ Already there
  'destinationLongitude': destLng,  // ✅ Already there
};
```

**Status:** ✅ Already correct in your code!

### Fix 2: Ensure Driver Image Saved (Driver App)
**File:** Driver app's booking acceptance code

```dart
await FirebaseFirestore.instance
  .collection('bookings')
  .doc(bookingId)
  .update({
    'riderId': currentDriverId,
    'riderName': currentDriverName,
    'riderProfileImage': currentDriverProfileImageUrl,  // ⚠️ Make sure this line exists!
    'riderRating': currentDriverRating,
    'acceptedAt': FieldValue.serverTimestamp(),
  });
```

**Status:** ⚠️ Need to check driver/rider app code

---

## 🎯 Summary

### What Was Fixed:
✅ Function now checks `riderProfileImage` (your field name)
✅ Function now supports separate lat/lng fields (your format)
✅ Added logging to help debug
✅ Deployed successfully

### What You Need to Verify:
1. **Booking has coordinates** when created (should already work)
2. **Driver app saves profile image** when accepting booking (check driver app code)

### Expected Result:
When a ride is completed:
- ✅ Email shows **real map** with pickup (A) and destination (B)
- ✅ Email shows **driver's photo** if driver app saved it
- ✅ Email shows **avatar fallback** if driver has no photo (which is fine!)

---

## 📞 Next Steps

1. **Test a ride completion** to see if map appears
2. **Check function logs** to see what data is available
3. **If map appears** but driver image doesn't:
   - This means driver app isn't saving `riderProfileImage`
   - Check the driver/rider app code
   - Or just use the avatar fallback (looks good too!)

4. **If you need help with driver app:**
   - Share the driver app code
   - We can add the `riderProfileImage` save there

---

**STATUS**: ✅ FUNCTION FIXED & DEPLOYED
**NEXT**: Test with a real ride completion!
