# XICAR Scheduled Rides Backend

This backend service handles scheduled rides for the XICAR app. It uses Node.js, Express, Firebase Admin SDK, and node-cron for scheduling.

## Features

- ✅ Create scheduled rides
- ✅ Automatic ride triggering at scheduled times
- ✅ Cancel scheduled rides
- ✅ View user's scheduled rides
- ✅ Firebase Firestore integration
- ✅ Cron job management

## Quick Deploy to Render

### 1. Prepare Firebase Configuration

1. Go to [Firebase Console](https://console.firebase.google.com/)
2. Select your project
3. Go to Project Settings > Service Accounts
4. Click "Generate new private key"
5. Save the JSON file as `serviceAccountKey.json`

### 2. Deploy to Render

1. Push this backend folder to a GitHub repository
2. Go to [Render Dashboard](https://dashboard.render.com/)
3. Click "New +" → "Web Service"
4. Connect your GitHub repository
5. Configure the service:

```
Name: xicar-scheduler-backend
Runtime: Node
Build Command: npm install
Start Command: npm start
```

### 3. Environment Variables

Add these environment variables in Render:

```
NODE_ENV=production
PORT=10000
FRONTEND_URL=exp://your-expo-url
GOOGLE_APPLICATION_CREDENTIALS=./config/serviceAccountKey.json
FIREBASE_PROJECT_ID=your-firebase-project-id
```

### 4. Upload Service Account Key

1. In Render, go to your service settings
2. Go to "Files" tab
3. Upload your `serviceAccountKey.json` to the path: `config/serviceAccountKey.json`

## API Endpoints

### Create Scheduled Ride
```http
POST /api/scheduled-rides/create
Content-Type: application/json

{
  "customerId": "user123",
  "customerName": "John Doe",
  "customerPhone": "+1234567890",
  "customerEmail": "john@example.com",
  "pickupLocation": {
    "address": "123 Main St",
    "latitude": 14.5995,
    "longitude": 120.9842
  },
  "destinationLocation": {
    "address": "456 Oak Ave",
    "latitude": 14.6042,
    "longitude": 120.9822
  },
  "scheduledDateTime": "2025-09-12T15:30:00.000Z",
  "fare": 150,
  "rideType": "standard",
  "specialInstructions": "Please call when you arrive"
}
```

### Get User's Scheduled Rides
```http
GET /api/scheduled-rides/user/{userId}?status=scheduled
```

### Cancel Scheduled Ride
```http
PUT /api/scheduled-rides/{rideId}/cancel
Content-Type: application/json

{
  "reason": "Plans changed"
}
```

## How It Works

1. **Create Schedule**: When a user schedules a ride, it's stored in Firestore
2. **Cron Job**: A cron job is created for the exact scheduled time
3. **Auto Trigger**: At the scheduled time, the job creates a regular ride order
4. **Driver Notification**: The ride appears in the CustomerOrders collection for drivers

## Firestore Collections

### ScheduledRides
```javascript
{
  customerId: string,
  customerName: string,
  pickupLocation: {
    address: string,
    latitude: number,
    longitude: number
  },
  destinationLocation: {
    address: string,
    latitude: number,
    longitude: number
  },
  scheduledDateTime: timestamp,
  status: 'scheduled' | 'triggered' | 'cancelled' | 'failed',
  createdAt: timestamp,
  // ... other fields
}
```

### CustomerOrders (created when triggered)
```javascript
{
  customerId: string,
  pickupLocation: object,
  destinationLocation: object,
  status: 'pending',
  rideStatus: 'pending',
  scheduledRideId: string,
  isScheduledRide: true,
  createdAt: timestamp,
  // ... other fields
}
```

## Development

### Local Development

1. Install dependencies:
```bash
npm install
```

2. Create `.env` file:
```bash
cp .env.example .env
# Edit .env with your values
```

3. Add Firebase service account key:
```bash
# Copy your serviceAccountKey.json to config/
cp path/to/your/serviceAccountKey.json config/
```

4. Start development server:
```bash
npm run dev
```

### Testing

Test the scheduled ride creation:

```bash
curl -X POST http://localhost:3000/api/scheduled-rides/create \
  -H "Content-Type: application/json" \
  -d '{
    "customerId": "test123",
    "pickupLocation": {"address": "Test Pickup", "latitude": 0, "longitude": 0},
    "destinationLocation": {"address": "Test Destination", "latitude": 0, "longitude": 0},
    "scheduledDateTime": "2025-09-12T15:30:00.000Z"
  }'
```

## Important Notes

- ⏰ Minimum scheduling time: 30 minutes in advance
- 🕒 Timezone: Set to Asia/Manila (configurable in code)
- 🔄 Jobs are loaded on server restart
- 💾 In production, consider using Redis for job persistence
- 📱 Add push notifications for better user experience

## Frontend Integration

Update your frontend `BACKEND_URL` in `app/schedule-ride.tsx`:

```javascript
const BACKEND_URL = 'https://your-render-app-name.onrender.com';
```

## Support

For issues or questions, contact the XICAR development team.
