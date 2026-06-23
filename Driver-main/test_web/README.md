# XICAR Test Booking System

A simple web-based test interface for creating bookings in the XICAR rider app.

## Features

- ✅ **Firebase Authentication** - Login with email/password
- ✅ **Create Bookings** - Test immediate or scheduled bookings
- ✅ **Pre-filled Data** - Sample booking data based on your Firestore example
- ✅ **Real-time Updates** - Bookings appear instantly in the driver app
- ✅ **Beautiful UI** - Modern, responsive design

## How to Use

1. **Open the Test Page**
   - Simply open `index.html` in your web browser
   - Or use a local server: `python -m http.server 8000`

2. **Login**
   - Enter your Firebase user credentials
   - Email: (your test user email)
   - Password: (your test user password)

3. **Create a Booking**
   - Adjust pickup/destination locations if needed
   - Choose "Book Now" or "Book Later"
   - Add optional notes
   - Click "Create Booking"

4. **Test Notifications**
   - The booking will trigger the Cloud Function
   - All online drivers will receive notifications
   - Test both app states (open/closed)

## Default Values

The form is pre-filled with sample data:
- **Pickup**: Selected Location (10.299742, 123.9631454)
- **Destination**: Ompad Street Poblacion, Lapu-Lapu (10.3114065, 123.9519785)
- **Fare**: ₱89
- **Distance**: 1.78 km
- **Estimated Time**: 4.27 minutes

## Booking Types

### Book Now
- Creates a `pending` booking immediately
- Drivers receive instant notifications
- Status: `pending` → ready for acceptance

### Book Later
- Creates a `scheduled` booking
- Select date and time
- Cloud Function will convert to `pending` 30 minutes before scheduled time
- Status: `scheduled` → `pending` (at scheduled time)

## Firebase Configuration

The app is configured to connect to:
- **Project**: xicarv2
- **Database**: Firestore
- **Auth**: Email/Password

## Testing Workflow

1. **Login** to the test page
2. **Create booking** with desired parameters
3. **Check driver app** - notification should appear
4. **Accept booking** in driver app
5. **Monitor status** changes in Firestore

## Troubleshooting

- **Can't login?** - Ensure Firebase user exists with email/password
- **No notifications?** - Check Cloud Function logs in Firebase Console
- **Booking not appearing?** - Verify driver is online and approved

## Files

- `index.html` - Main test booking interface
- `README.md` - This documentation

---

Created for testing the XICAR rider notification system.
