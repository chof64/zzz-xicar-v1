# 🚀 Installation & Setup Guide

## Quick Start

Follow these steps to install and test the global booking pop-up feature:

### Step 1: Install Dependencies

Open a terminal in your project directory and run:

```bash
flutter pub get
```

This will install the new `audioplayers` package and ensure all dependencies are up to date.

### Step 2: Verify Installation

Check that there are no errors:

```bash
flutter doctor
```

### Step 3: Run the App

```bash
flutter run
```

Or use the VS Code Flutter extension:
- Press `F5` to start debugging
- Or use "Run > Start Debugging" from the menu

---

## Testing the Feature

### 1. Login as a Driver

- Open the app
- Login with your driver credentials
- Make sure your account is approved

### 2. Go Online

- Tap the **"Go Online"** button on the home screen
- You should see a message: "You are now online and visible to customers"
- The global booking notifier is now active

### 3. Create a Test Booking

#### Option A: Use the Customer App
- Have someone create a booking from the customer app
- Make sure the pickup location is in the same city as the driver

#### Option B: Create Manually in Firebase Console
1. Go to Firebase Console → Firestore Database
2. Navigate to the `bookings` collection
3. Click "Add Document" and use this data:

```json
{
  "status": "pending",
  "fare": 250,
  "distance": 5.2,
  "pickupLocation": {
    "address": "123 Main Street, Makati City",
    "city": "Makati",
    "latitude": 14.5547,
    "longitude": 121.0244
  },
  "destination": {
    "address": "456 Business Ave, BGC",
    "latitude": 14.5515,
    "longitude": 121.0515
  },
  "pickupLatitude": 14.5547,
  "pickupLongitude": 121.0244,
  "userId": "test-user-123",
  "userName": "Test Customer",
  "createdAt": [SERVER_TIMESTAMP]
}
```

### 4. See the Pop-up!

- **The modal should appear immediately** on your screen
- You should hear a notification sound
- Feel a vibration (on physical devices)
- See a 30-second countdown timer

### 5. Test Actions

**Accept:**
- Tap the "ACCEPT" button
- Modal closes
- Success message appears
- Booking status changes to "accepted" in Firestore

**Decline:**
- Tap the "DECLINE" button
- Modal closes immediately

**Timeout:**
- Wait 30 seconds without tapping
- Modal auto-closes

### 6. Navigate Away

- While online, navigate to different screens:
  - Bookings page
  - Earnings page
  - Settings page
- Create another test booking
- **The pop-up should still appear!** (This proves it works globally)

### 7. Go Offline

- Return to home screen
- Tap **"Go Offline"** button
- Global notifier stops listening
- No more pop-ups will appear

---

## Troubleshooting

### Pop-up Not Appearing?

1. **Check if driver is online:**
   ```
   Make sure you toggled to "Online" status
   ```

2. **Check console logs:**
   ```
   Look for: "✅ Global booking notifier started"
   ```

3. **Verify booking status:**
   ```
   Booking must have status: "pending"
   ```

4. **Check city filtering:**
   ```
   Pickup city should match driver's current city
   Or set _riderCurrentCity to null to disable filtering
   ```

5. **Clear processed bookings:**
   ```dart
   await GlobalBookingNotifier().clearProcessedBookings();
   ```

### No Sound Playing?

1. **Check device volume** - Make sure it's not muted

2. **Test on physical device** - Sound may not work on simulator/emulator

3. **Check permissions** - Some devices require notification permissions

4. **Fallback is working** - System sound should play if custom sound fails

### Errors After Installation?

1. **Run flutter clean:**
   ```bash
   flutter clean
   flutter pub get
   ```

2. **Restart IDE** - Close and reopen VS Code

3. **Check Flutter version:**
   ```bash
   flutter --version
   # Should be 3.9.2 or higher
   ```

---

## Firebase Console Monitoring

### Watch Real-time Updates

1. Go to Firebase Console → Firestore
2. Open the `bookings` collection
3. Create a test booking
4. Watch for status change from `pending` → `accepted`
5. Check `riderId` and `acceptedAt` fields are populated

### Check Logs

In Firebase Console → Functions → Logs:
- Look for booking notification triggers
- Verify cloud functions are running

---

## Customization Tips

### Change Countdown Duration

In `global_booking_notifier.dart`, line 268:
```dart
int _countdown = 30; // Change to desired seconds
```

### Customize Colors

In `BookingPopupModal` widget:
```dart
// Gradient colors (line 337-341)
colors: [
  Color(0xFF1E3A8A),  // Change to your primary color
  Color(0xFF3B82F6),  // Change to your secondary color
],
```

### Adjust City Filtering

In `global_booking_notifier.dart`, line 96-104:
```dart
// To disable city filtering, comment out these lines:
if (_riderCurrentCity != null && 
    bookingCity != null && 
    _riderCurrentCity != bookingCity) {
  continue;
}
```

### Add Custom Sound

1. Create folder: `assets/sounds/`
2. Add file: `notification.mp3`
3. Update `pubspec.yaml`:
```yaml
assets:
  - assets/sounds/
```

---

## Performance Notes

- ✅ Minimal battery impact (only listens when online)
- ✅ No memory leaks (proper stream disposal)
- ✅ Efficient filtering (city-based, duplicate prevention)
- ✅ Smooth animations (hardware accelerated)

---

## Next Steps

After successful testing:

1. ✅ Test with real users
2. ✅ Monitor Firebase usage
3. ✅ Gather feedback on UX
4. ✅ Consider adding more booking details
5. ✅ Implement analytics tracking

---

## Support

If you encounter issues:

1. Check console logs for error messages
2. Verify Firebase configuration
3. Test with simplified booking data
4. Review `BOOKING_POPUP_FEATURE.md` for detailed documentation

**Happy testing! 🎉**
