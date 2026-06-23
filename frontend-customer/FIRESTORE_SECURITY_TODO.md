# Firestore Security Fixes (TODO)

## CRITICAL
1. **Admin self-promotion** — Any auth user can create `/Admin/{theirUid}` with `role: "admin"` → full DB access
   - Fix: `allow create: if false;` (only admin SDK/Cloud Functions should create admins)

2. **ApiKeys readable by any user** — `ApiKeys/{doc}` allows read for any auth user
   - Fix: `allow read: if false;` or restrict to admin only, fetch keys via Cloud Functions instead

## HIGH
3. **Wide-open collections** — `trips`, `feedback`, `reports`, `passengers`, `locationHistory`, `behaviorMetrics` allow read/write to any auth user
4. **Messages** — Any auth user can read/write all messages and chat subcollections
5. **History creates** — `RiderHistory`, `UserHistory`, `CustomerHistory` create only checks auth, no userId validation
6. **SavedCards create** — No userId validation on create

## MEDIUM
7. **Booking hijack** — Any user can update bookings when `riderId` is null
8. **live_tracking public read** — `allow read: if true` (no auth required)
9. **live_tracking open write** — Any auth user can write fake location data
10. **analytics readable** — Business data exposed to any auth user
11. **driverAlerts/qrBookings** — Any auth user can create (should be semi-admin only)

## LOW
12. No field validation on most updates
13. Duplicate rider rules
14. RidersRegistration owner can delete
