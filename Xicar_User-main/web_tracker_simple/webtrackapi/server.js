const express = require('express');
const cors = require('cors');
const admin = require('firebase-admin');

const app = express();
const PORT = process.env.PORT || 3000;

// Middleware
app.use(cors());
app.use(express.json());

// Firebase Admin configuration with your actual credentials
const serviceAccount = {
  "type": "service_account",
  "project_id": "xicarv2",
  "private_key_id": "1e9f2d81f4d5400dc8a040d6539c48c5f8dcb982",
  "private_key": "-----BEGIN PRIVATE KEY-----\nMIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQDzMKApJJl4zobF\nEPNMTiTrABl9BCx9ufgjP8A4cpGRp4Q4RimgLBCn7U/LcULjQMXbjpGUVeI/PK5B\nd0IkeR35PLfiTVnwcsEqwHec/dSAdXZH+0xp78mafSXs3W9iRemKnDM0LUDxv9Zu\n0wvhq2Qb5FbIJz77qkPp2x9VdypfN3VoOHSqW1AHYpGAHohSlbdFt3LCf02z51mt\n0ZcxpnweAKeCTfcDqymZ8bCllHrD3pc/jz6F11nbNvt5k4PtMBEU/0UpfVTu22uC\nfKjXMe78NTtI56vXUIhP+5gDn20qS6kT8qaaVKQOPw3gqCKUd7fWXq2rwbgmEJTu\nSTYr6mnHAgMBAAECggEAJdlzk/O2Ty8VmqZAt6eR52FkliiIJClFjXbmm+J49Yp0\n8a053Uv+a6RrvuYp2uTB5qIR1lxnkiAHnvjIupR/LcNde0M+tEWn+tdpxm1bHYMq\nnZlnEzXW0syXkn4ET+9Boekdrwk8CmQpI6aFOuJJ+m1XdF9nVhPx7fvErLCXT6os\nVZ7IOUdrYDo21U+vxo4SeMxbMkxKOUvPaYmHBLh0i1BFqGJksKIUQfvUAlVwM1/7\nHKULhm6bb1WcFu4jKb7Fx459Oaw7TiMGQkNd8wjpcu7+oRRjP0/JXE5PWRgOvrAZ\nDdYQhMLUXqcW8vSGmL4Mvl5a/nK6dBYsGniIGtQmwQKBgQD99J+L5yoqDeCoJrm/\nDpjiPbj+mrXkOkSF3l/CtamtJVftb1L1J+5LKpfWMBm70x0RCC23BeyyJ2UahgtU\nbEdC3Yh0PD4IMi+5uJThD8hYIm647sJeU86DKY8+70yAKE9sGyqfqHWgUs3G/xBs\nalmAM5Rm3HGM7Kg8LI3gTZFOCwKBgQD1JdDICHi2JYoq0Rkp4xAU6LN1/wpaRq+o\n6LhKluflKe5f58+Cr5ia3pVV/MWTJij3V7QMIX6WFca/6KI8J+nSRjcMJ3Aqi1HV\nZUWKlHEbRZXhUj1JzoZrpe32gl5f40taifh1Gr9DJJEPnT0ecK1wjDl6FwziKyLe\n3VLc6Xw0tQKBgQCUU7qUNjJUWcKrs+KtitMU4UQZwTcX1EiNf/KigQRXkwYmMe1c\nLzRpRrlkare9EnNZrVM2IQm8jHHq6fvYFV4R2d6HNWBt3RIvAXZDdbpob8QH07xG\n5+Aoj6+Q7Kfb+q9Yzw04L2Z0e6ig3/0xtXQNAxNceMkBrIAelU9QgT2rPQKBgDDq\nc8eGUTffM7upb4D5KttRN4YC9vjeg+yLS0Ku6+TBQixm3/Quv5+fbGL1BiN/iMsZ\n9/Y3tL+T5s2iSMUCHdj0Y8WMFQiYNiMDiyXEyvDrKKYGN+6DRDU0rc/zYYt2mjGd\nuDL9vE5UfJGGCY0KZMFBabKf6NU0UEfyF7e26y7FAoGBAPBRkS3CMwVn+khDHsid\nhbYgG5X7bqx9lgbZt2ZICEGSUTb+P0ympZmFN0uyrYPGVc2K9qnTKQoK/ojjWm73\nirjbCsBJjPQnfI6Q9j7Lx8AhmYYQPDpmrSysYPR8x/QvWrLU82jnk/Alb0sgQ6F5\nSyWTvCt6qZf0SxcaUBD+LHXF\n-----END PRIVATE KEY-----\n",
  "client_email": "firebase-adminsdk-fbsvc@xicarv2.iam.gserviceaccount.com",
  "client_id": "102423228799040430677",
  "auth_uri": "https://accounts.google.com/o/oauth2/auth",
  "token_uri": "https://oauth2.googleapis.com/token",
  "auth_provider_x509_cert_url": "https://www.googleapis.com/oauth2/v1/certs",
  "client_x509_cert_url": "https://www.googleapis.com/robot/v1/metadata/x509/firebase-adminsdk-fbsvc%40xicarv2.iam.gserviceaccount.com",
  "universe_domain": "googleapis.com"
};

// Initialize Firebase Admin
try {
  admin.initializeApp({
    credential: admin.credential.cert(serviceAccount),
    projectId: "xicarv2"
  });
  console.log('✅ Firebase Admin initialized successfully for xicarv2');
} catch (error) {
  console.error('❌ Error initializing Firebase Admin:', error);
}

const db = admin.firestore();

// Health check endpoint
app.get('/health', (req, res) => {
  res.json({ 
    status: 'OK', 
    message: 'Xicar Web Track API is running',
    timestamp: new Date().toISOString(),
    project: 'xicarv2'
  });
});

// Get tracking data for a booking
app.get('/api/track/:bookingId', async (req, res) => {
  try {
    const { bookingId } = req.params;
    
    if (!bookingId) {
      return res.status(400).json({
        error: 'Booking ID is required'
      });
    }

    console.log(`📍 Fetching tracking data for booking: ${bookingId}`);

    // Get the tracking document from Firestore
    const trackingDoc = await db.collection('live_tracking').doc(bookingId).get();

    if (!trackingDoc.exists) {
      return res.status(404).json({
        error: 'Ride not found or tracking has ended',
        bookingId: bookingId
      });
    }

    const trackingData = trackingDoc.data();
    
    // Format the response - include ALL live tracking fields
    const response = {
      bookingId: bookingId,
      latitude: trackingData.latitude || null,
      longitude: trackingData.longitude || null,
      riderLatitude: trackingData.riderLatitude || null,
      riderLongitude: trackingData.riderLongitude || null,
      pickupLat: trackingData.pickupLat || null,
      pickupLng: trackingData.pickupLng || null,
      destLat: trackingData.destLat || null,
      destLng: trackingData.destLng || null,
      pickupLocation: trackingData.pickupLocation || 'Unknown',
      destination: trackingData.destination || 'Unknown',
      status: trackingData.status || 'pending',
      riderName: trackingData.riderName || null,
      riderId: trackingData.riderId || null,
      estimatedTimeToPickup: trackingData.estimatedTimeToPickup || null,
      estimatedTimeToDestination: trackingData.estimatedTimeToDestination || null,
      heading: trackingData.heading || 0,
      timestamp: trackingData.timestamp ? trackingData.timestamp.toDate().toISOString() : null,
      riderTimestamp: trackingData.riderTimestamp ? trackingData.riderTimestamp.toDate().toISOString() : null,
      lastUpdate: new Date().toISOString()
    };

    console.log(`✅ Successfully fetched tracking data for ${bookingId}`);
    res.json(response);

  } catch (error) {
    console.error('❌ Error fetching tracking data:', error);
    res.status(500).json({
      error: 'Internal server error',
      message: 'Unable to fetch tracking data'
    });
  }
});

// Get booking details (optional - for additional info)
app.get('/api/booking/:bookingId', async (req, res) => {
  try {
    const { bookingId } = req.params;
    
    console.log(`📋 Fetching booking details for: ${bookingId}`);

    const bookingDoc = await db.collection('bookings').doc(bookingId).get();

    if (!bookingDoc.exists) {
      return res.status(404).json({
        error: 'Booking not found'
      });
    }

    const bookingData = bookingDoc.data();
    
    const response = {
      bookingId: bookingId,
      pickupLocation: bookingData.pickupLocation,
      destination: bookingData.destination,
      fare: bookingData.fare,
      status: bookingData.status,
      bookingType: bookingData.bookingType,
      paymentMethod: bookingData.paymentMethod,
      createdAt: bookingData.createdAt ? bookingData.createdAt.toDate().toISOString() : null,
      scheduledDateTime: bookingData.scheduledDateTime ? bookingData.scheduledDateTime.toDate().toISOString() : null
    };

    res.json(response);

  } catch (error) {
    console.error('❌ Error fetching booking details:', error);
    res.status(500).json({
      error: 'Internal server error',
      message: 'Unable to fetch booking details'
    });
  }
});

// Error handling middleware
app.use((err, req, res, next) => {
  console.error('❌ Unhandled error:', err);
  res.status(500).json({
    error: 'Internal server error',
    message: 'Something went wrong'
  });
});

// 404 handler
app.use('*', (req, res) => {
  res.status(404).json({
    error: 'Endpoint not found',
    message: 'The requested endpoint does not exist'
  });
});

// Start server
app.listen(PORT, () => {
  console.log(`🚀 Xicar Web Track API running on port ${PORT}`);
  console.log(`📡 Health check: http://localhost:${PORT}/health`);
  console.log(`📍 Track endpoint: http://localhost:${PORT}/api/track/{bookingId}`);
});

module.exports = app;