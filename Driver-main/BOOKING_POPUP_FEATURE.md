# Global Booking Pop-up Modal Feature

## Overview
This feature implements a **global booking notification system** that displays a beautiful pop-up modal whenever a new booking arrives, regardless of which page the driver is currently on.

## Features

### 🔔 Real-time Notifications
- Listens for new bookings in real-time using Firebase Firestore snapshots
- Automatically detects when new bookings with `status: pending` are created
- Works on **any screen** in the app - drivers don't need to be on a specific page

### 🎨 Beautiful Animated Modal
- **Smooth entrance animation** with elastic scale effect and fade-in
- **Gradient background** with blue theme matching the app design
- **30-second countdown timer** - booking auto-declines if no action is taken
- Color-coded timer (orange → red in last 10 seconds)

### 📋 Booking Information Display
- **Estimated Fare** prominently displayed
- **Trip Distance** shown below fare
- **Pickup Location** with green pin icon
- **Destination** with red pin icon
- Clean, easy-to-read card layout

### 🎯 Smart Filtering
- **City-based filtering** - only shows bookings from the driver's current city
- Prevents notification spam from distant bookings
- Improves driver experience and reduces irrelevant notifications

### 🔊 Audio & Haptic Feedback
- **Sound notification** when booking arrives
- **Haptic vibration** for tactile feedback
- Fallback to system sounds if custom sound unavailable

### ✅ Accept/Decline Actions
- **Large "ACCEPT" button** (2x width) - primary action
- **"DECLINE" button** - dismisses the modal
- Loading state shown while accepting
- Success/error messages via SnackBar

### 💾 Smart Duplicate Prevention
- Tracks already-shown bookings using SharedPreferences
- Prevents the same booking from appearing multiple times
- Clears after booking is accepted or declined

## How It Works

### 1. Initialization
When driver goes **ONLINE**:
```dart
await GlobalBookingNotifier().initialize(context);
GlobalBookingNotifier().startListening(context);
```

### 2. Real-time Listening
The service listens to Firestore:
```dart
FirebaseFirestore.instance
  .collection('bookings')
  .where('status', isEqualTo: 'pending')
  .snapshots()
```

### 3. Pop-up Display
When a new booking is detected:
1. Play notification sound
2. Trigger haptic feedback
3. Show animated modal dialog
4. Start 30-second countdown

### 4. Driver Action
Driver can:
- **Accept** → Updates booking status to 'accepted', adds riderId, sets acceptedAt timestamp
- **Decline** → Simply closes the modal
- **Wait 30s** → Auto-declines

### 5. Going Offline
When driver goes **OFFLINE**:
```dart
GlobalBookingNotifier().stopListening();
```

## File Structure

### New Files Created
- `lib/global_booking_notifier.dart` - Main service and modal widget

### Modified Files
- `lib/main.dart` - Added global navigation key
- `lib/home_page.dart` - Integrated booking notifier on online/offline toggle
- `pubspec.yaml` - Added `audioplayers` dependency

## Usage

### For Drivers
1. **Toggle Online** - Booking notifications automatically start
2. **Wait for pop-ups** - New bookings appear as modals
3. **Accept or Decline** - Take action within 30 seconds
4. **Toggle Offline** - Notifications automatically stop

### For Developers

#### Testing the Feature
```dart
// Clear processed bookings for testing
await GlobalBookingNotifier().clearProcessedBookings();
```

#### Customizing the Modal
Edit `BookingPopupModal` widget in `global_booking_notifier.dart`:
- Change colors in gradient
- Adjust countdown duration (default: 30 seconds)
- Modify layout and styling

#### Adding Custom Sound
1. Add sound file to `assets/sounds/notification.mp3`
2. Update `pubspec.yaml`:
```yaml
assets:
  - assets/sounds/
```

## Technical Implementation

### Global Navigation
Uses `NavigationService.navigatorKey` to access navigator context from anywhere:
```dart
class NavigationService {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
}
```

### Singleton Pattern
`GlobalBookingNotifier` uses singleton to ensure one instance:
```dart
static final GlobalBookingNotifier _instance = GlobalBookingNotifier._internal();
factory GlobalBookingNotifier() => _instance;
```

### Stream Management
Properly manages Firestore stream subscriptions:
- Starts when driver goes online
- Stops when driver goes offline
- Cancels on dispose to prevent memory leaks

## Benefits

✅ **Never Miss a Booking** - Pop-ups appear on any screen
✅ **Beautiful UX** - Smooth animations and professional design
✅ **Clear Information** - All booking details at a glance
✅ **Quick Actions** - Accept/decline with one tap
✅ **Smart Filtering** - Only relevant bookings shown
✅ **Audio Feedback** - Sound and vibration alerts
✅ **Auto-decline** - Prevents stale bookings from cluttering

## Future Enhancements

Potential improvements:
- [ ] Add booking priority/urgency indicator
- [ ] Show customer rating in modal
- [ ] Display distance to pickup location
- [ ] Add "View on Map" button
- [ ] Implement queue for multiple simultaneous bookings
- [ ] Add custom notification sounds per urgency level
- [ ] Include customer photo if available

## Notes

- Modal is **non-dismissible** by tapping outside (must use buttons)
- Countdown prevents indefinite pending bookings
- City filtering requires location permissions
- Audio requires `audioplayers` package
- Works seamlessly with existing booking flow
