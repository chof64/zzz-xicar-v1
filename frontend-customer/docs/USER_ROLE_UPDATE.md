# 👥 User Role System - Booker Role Added

## ✅ What Was Updated

Added a **`role`** field to all new user registrations, automatically set to **`"booker"`** since this is the passenger/booking app!

---

## 🎯 Why Add Role?

This prepares your system for:
- ✅ **Multi-app architecture** (User app vs Driver app)
- ✅ **Role-based access control**
- ✅ **Different features per role**
- ✅ **Future scalability**

---

## 📊 Firestore Schema Update

### **User Document (NEW):**
```javascript
{
  "uid": "abc123",
  "email": "user@example.com",
  "fullName": "John Doe",
  "phoneNumber": "+63 912 345 6789",
  "profileImageUrl": "https://...",
  "role": "booker",  // ⬅️ NEW FIELD!
  "emailVerified": false,
  "phoneVerified": false,
  "walletBalance": 0.0,
  "reviews": [],
  "rating": 0.0,
  "totalRatings": 0,
  "createdAt": timestamp,
  "lastLogin": timestamp
}
```

---

## 🔧 What Changed

### **1. Signup Method** (`lib/services/auth_service.dart`)

**Added `role: 'booker'` to Firestore document:**
```dart
await _firestore.collection('users').doc(credential.user!.uid).set({
  'uid': credential.user!.uid,
  'email': email,
  'fullName': fullName,
  'phoneNumber': phoneNumber,
  'profileImageUrl': profileImageUrl,
  'role': 'booker',  // ⬅️ NEW!
  'emailVerified': false,
  'phoneVerified': false,
  'walletBalance': 0.0,
  'reviews': [],
  'rating': 0.0,
  'totalRatings': 0,
  'createdAt': FieldValue.serverTimestamp(),
  'lastLogin': FieldValue.serverTimestamp(),
});
```

### **2. Cached User Data**

**Also added to cache:**
```dart
_cachedUserData = {
  'uid': credential.user!.uid,
  'email': email,
  'fullName': fullName,
  'phoneNumber': phoneNumber,
  'profileImageUrl': profileImageUrl,
  'role': 'booker',  // ⬅️ NEW!
  'reviews': [],
  'rating': 0.0,
  'totalRatings': 0,
};
```

---

## 🎭 Role Types (Future-Proof)

Your system is now ready for multiple roles:

| Role | App | Description |
|------|-----|-------------|
| **booker** | Xicar User | Books rides, pays drivers |
| **driver** | Xicar Driver | Accepts rides, earns money |
| **admin** | Xicar Admin | Manages platform |

---

## 🔐 How to Use Roles

### **Check User Role:**
```dart
final userData = await authService.getUserData();
final role = userData?['role'];

if (role == 'booker') {
  // Show passenger/booking features
} else if (role == 'driver') {
  // Show driver features
}
```

### **Role-Based Navigation:**
```dart
// After login
if (userData['role'] == 'booker') {
  Navigator.pushReplacement(
    context,
    MaterialPageRoute(builder: (context) => HomeScreen()),
  );
} else if (userData['role'] == 'driver') {
  Navigator.pushReplacement(
    context,
    MaterialPageRoute(builder: (context) => DriverHomeScreen()),
  );
}
```

### **Firestore Security Rules:**
```javascript
// Only bookers can book rides
match /bookings/{bookingId} {
  allow create: if request.auth != null && 
                   get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'booker';
}

// Only drivers can accept rides
match /rides/{rideId} {
  allow update: if request.auth != null && 
                   get(/databases/$(database)/documents/users/$(request.auth.uid)).data.role == 'driver';
}
```

---

## 🧪 Testing

### **Test Signup:**
```bash
1. Run app: flutter run -d chrome
2. Click "Sign Up"
3. Fill in details
4. Create account
5. Check Firestore
6. ✅ User document has "role": "booker"
```

### **Verify in Firestore Console:**
```
Firebase Console → Firestore Database → users → {userId}
```

**You'll see:**
```json
{
  "uid": "...",
  "fullName": "...",
  "role": "booker"  ← This!
}
```

---

## 🚀 Future Enhancements

### **1. Driver App (Separate App)**
```dart
// In driver app signup
await _firestore.collection('users').doc(userId).set({
  ...userData,
  'role': 'driver',  // Different role!
});
```

### **2. Role Switching (Optional)**
```dart
// If a user can be both booker and driver
'roles': ['booker', 'driver'],
'activeRole': 'booker',
```

### **3. Admin Panel**
```dart
// Admin can change roles
await _firestore.collection('users').doc(userId).update({
  'role': 'admin',
});
```

---

## 📱 User Experience

### **What Users See:**
- ✅ **No change** - signup works exactly the same
- ✅ Role is added **automatically** in background
- ✅ Users don't need to select role
- ✅ They're always "booker" in this app

### **What Happens Behind the Scenes:**
1. User signs up
2. `role: 'booker'` added to Firestore
3. Cache includes role
4. Future features can check role

---

## 🔥 Use Cases

### **1. Ride Booking (Booker Only):**
```dart
if (userData['role'] == 'booker') {
  // Allow booking rides
  Navigator.push(context, MaterialPageRoute(
    builder: (context) => BookRideScreen(),
  ));
} else {
  // Show error: "Only passengers can book rides"
}
```

### **2. Earnings (Driver Only):**
```dart
if (userData['role'] == 'driver') {
  // Show earnings, trip history
  Navigator.push(context, MaterialPageRoute(
    builder: (context) => EarningsScreen(),
  ));
}
```

### **3. Settings Display:**
```dart
// Show different settings based on role
if (userData['role'] == 'booker') {
  _buildSettingsItem('Wallet Balance', ...),
  _buildSettingsItem('Ride History', ...),
} else if (userData['role'] == 'driver') {
  _buildSettingsItem('Earnings', ...),
  _buildSettingsItem('Vehicle Info', ...),
}
```

---

## 🎯 Implementation Checklist

✅ **Done:**
- [x] Add `role: 'booker'` to signup
- [x] Add to Firestore document
- [x] Add to cache
- [x] All new users get "booker" role

🔜 **Optional (Future):**
- [ ] Role-based navigation
- [ ] Role-based features
- [ ] Driver app with `role: 'driver'`
- [ ] Admin panel with `role: 'admin'`
- [ ] Firestore security rules by role

---

## 📊 Database Structure

### **Current:**
```
users/
  └── {userId}/
      ├── uid
      ├── email
      ├── fullName
      ├── phoneNumber
      ├── role: "booker"  ← NEW!
      ├── emailVerified
      ├── phoneVerified
      └── ...
```

### **Future (Multi-App):**
```
users/
  ├── {bookerId}/
  │   ├── role: "booker"
  │   └── ...
  ├── {driverId}/
  │   ├── role: "driver"
  │   └── ...
  └── {adminId}/
      ├── role: "admin"
      └── ...
```

---

## ✨ Summary

### **What's New:**
- ✅ Every new user gets `role: "booker"`
- ✅ Stored in Firestore
- ✅ Cached for performance
- ✅ Ready for multi-app architecture

### **What It Means:**
- 👥 **Clear user types** (booker vs driver)
- 🔐 **Better security** (role-based rules)
- 🚀 **Future-proof** (easy to add driver app)
- 📊 **Analytics** (track bookers vs drivers)

### **What Changed:**
- ✅ Signup adds `role` field automatically
- ✅ All users in this app are "booker"
- ✅ No UI changes needed
- ✅ Backward compatible

---

## 🧪 Quick Test

```bash
# 1. Create new account
flutter run -d chrome

# 2. Sign up with new email
# 3. Check Firestore:
Firebase Console → Firestore → users → {new user}

# Should see:
{
  "role": "booker",  ✅
  "fullName": "...",
  ...
}
```

---

**✅ Role system implemented! All users are now "booker" by default!** 🎉👥

Perfect for multi-app architecture when you build the driver app! 🚗✨
