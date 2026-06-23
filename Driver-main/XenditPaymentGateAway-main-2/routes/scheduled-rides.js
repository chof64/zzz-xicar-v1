const express = require('express');
const admin = require('firebase-admin');
const cron = require('node-cron');
const moment = require('moment');
const router = express.Router();

// Initialize Firebase Admin if not already done
if (!admin.apps.length) {
  // Hardcoded Firebase Admin credentials - CHANGE BEFORE PUSHING TO GITHUB!
  const serviceAccount = {
    "type": "service_account",
    "project_id": "xicarv2",
    "private_key_id": "b0319748dccf42e49db902e3942b1c6a0afccc7b",
    "private_key": "-----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQDrE7MapWlC0rk2\nwiEhgj+Zj8rLoceU6rCqrp+8tVS/L6/bkmIoouUSw6M6PMkm7yivZFBS9hxs4O0c\nbsMepkMWQxDbpiuFsUxdM5D9uJnqgusiCJ2Ws2nnCuSo2pd/ynwqXrwtJOi17iGl\nJBP81Ztz35c8sBcsG2FTaTeSpOMc8ZrleBOl0ATsumSaKIysddaDeKMElt7fXjfV\n6bY37Bb4F2UH1XxRbnUxezY3agIam9ZyFz297IWORittSaA0zG0qJnR994WxC1Mc\nbv8djZonQ1JFVEhCJ5RrVB8kD+8hSIZF/0BA/EiJdc5EjFaPCQUop2aMcQ2BI27X\nQPJKwxnzAgMBAAECggEACnmsQRzrd3pwanJBvuTqjjgMIprcJYfeK4NW9uliepdW\nnNA4s44R6ye9cSDrgPxAGEcke5RTNYuoXtxiSxrzLl2UTyI05xY8sujs8xsNlzFF\ngEfyzcspuVpdtvCJ6iKzYCf5XRs7i3yuRYk5ospAZrkPjwX0+/z6wn7HAGMWNvni\nihhc1JJlAumlzQ3KMfU7fyjrq7YLDnv8BHWmaS7HVOezCf1rB3wpiax0vZp0qpiS\nAXe/+bhu1GMri9/wwBMIjOj7JyW9rbbXUZ5NYpdPElb1Fk97v65BfltyQ/jESaIs\n3R9pRVhlYAAmAKji2Y8cUf0iuaLwPrg2CM+XbyvVQQKBgQD7SvEZF7TZ4rkIUdJ7\nRM0hN4eMyLrnsVucDWvuZ0LZ5iXj4Aq5ib8U8WRcG6oJMXSOYPDRrQsA3IPTZwSl\nV/H1cMeZgQaYOXiTBmmQYmwr/PcU3EXD1k0m3lxuCDhC1Xo21lqvI0Uk/KbbN+Ja\nYJcO7+IcahgWsNEntRwx4Q6iAwKBgQDvev79oQDWNerbbqBmEh5lCVqyLUNEGSlG\nXTnANBFMLNofNvg4IRAq0+IdbOwy9EPyKFk+P8KmLaycM6/VlrW8fSwT4pmd4py5\nGmb/OGMrVF8nhlHnjKwlZ+2S71OHwn2wurCqFdH4Niw38utjBO7ngPq79A7Qltjb\nORKsHUKdUQKBgQDoBW8NKx1Z3IPZ0aqVFJaOJ/ZpH+GrEdAzCxVvvzozdNPhTji4\nzR14GdX/Ua+y403qNEnGX478UZ8KL2FTxRrr8yDodACBxva0UcRggu+7wcrlIOjt\nhE4iKEeRdNd1piQ8w7hhYyBxoTHy0OuXZP201fqhH7h0IvhLQGbzCwj2vwKBgG2J\nPIiV0+Qm1T145DTLpMth8/H7cgD74T0l9vxK1H6bJUmRwwcpWFO+hnYfFApaX5mr\niuZGE6oeygzIN2ziek20kyylQM5OkJC52tJx4Co5dSyG63+VgEe7uZazkOlPtF3Z\nhmTFhjyZyq/slG2+G+gXvpepkf0mghoDiN7go0+BAoGADyA+emnkO9d6oszqN5iA\nR91Xok2PFoxRBv24NV0LlCGjunpijAhTKlpzXWqAbRpt9vEzpar6bp3B3rn8R5M7\nyD5TFYDdS1it+9rtX6DWJeOM6A8fWrrJfDMQEf8NutHbs83J7MKcreeCi3b9GJn7\nIlogNhm+stgEcebZ5/q1vME=\n-----END PRIVATE KEY-----\n",
    "client_email": "firebase-adminsdk-fbsvc@xicarv2.iam.gserviceaccount.com",
    "client_id": "102423228799040430677",
    "auth_uri": "https://accounts.google.com/o/oauth2/auth",
    "token_uri": "https://oauth2.googleapis.com/token",
    "auth_provider_x509_cert_url": "https://www.googleapis.com/oauth2/v1/certs",
    "client_x509_cert_url": "https://www.googleapis.com/robot/v1/metadata/x509/firebase-adminsdk-fbsvc%40xicarv2.iam.gserviceaccount.com",
    "universe_domain": "googleapis.com"
  };
  
  admin.initializeApp({
    credential: admin.credential.cert(serviceAccount)
  });
}

const db = admin.firestore();

// In-memory storage for scheduled jobs (in production, use Redis or database)
const scheduledJobs = new Map();

/**
 * @route POST /api/scheduled-rides/create
 * @desc Create a new scheduled ride
 * @access Public
 */
router.post('/create', async (req, res) => {
  try {
    const {
      customerId,
      customerName,
      customerPhone,
      customerEmail,
      pickupLocation,
      destinationLocation,
      scheduledDateTime,
      fare,
      rideType,
      specialInstructions,
      profilePicture
    } = req.body;

    // Validate required fields
    if (!customerId || !pickupLocation || !destinationLocation || !scheduledDateTime) {
      return res.status(400).json({
        success: false,
        message: 'Missing required fields: customerId, pickupLocation, destinationLocation, scheduledDateTime'
      });
    }

    // Validate scheduled time is in the future
    const scheduledTime = moment(scheduledDateTime);
    const currentTime = moment();
    
    if (scheduledTime.isBefore(currentTime)) {
      return res.status(400).json({
        success: false,
        message: 'Scheduled time must be in the future'
      });
    }

    // Create scheduled ride document
    const scheduledRideData = {
      customerId,
      customerName: customerName || '',
      customerPhone: customerPhone || '',
      customerEmail: customerEmail || '',
      pickupLocation: {
        address: pickupLocation.address,
        latitude: pickupLocation.latitude,
        longitude: pickupLocation.longitude
      },
      destinationLocation: {
        address: destinationLocation.address,
        latitude: destinationLocation.latitude,
        longitude: destinationLocation.longitude
      },
      scheduledDateTime: admin.firestore.Timestamp.fromDate(scheduledTime.toDate()),
      fare: fare || 0,
      rideType: rideType || 'standard',
      specialInstructions: specialInstructions || '',
      profilePicture: profilePicture || '',
      status: 'scheduled',
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    };

    // Save to Firestore
    const docRef = await db.collection('ScheduledRides').add(scheduledRideData);
    const scheduledRideId = docRef.id;

    // Schedule the job to trigger the ride
    scheduleRideJob(scheduledRideId, scheduledTime.toDate(), scheduledRideData);

    console.log(`✅ Scheduled ride created: ${scheduledRideId} for ${scheduledTime.format('YYYY-MM-DD HH:mm:ss')}`);

    res.status(201).json({
      success: true,
      message: 'Scheduled ride created successfully',
      data: {
        scheduledRideId,
        scheduledDateTime: scheduledTime.toISOString(),
        status: 'scheduled'
      }
    });

  } catch (error) {
    console.error('❌ Error creating scheduled ride:', error);
    res.status(500).json({
      success: false,
      message: 'Failed to create scheduled ride',
      error: error.message
    });
  }
});

/**
 * @route GET /api/scheduled-rides/user/:userId
 * @desc Get scheduled rides for a specific user
 * @access Public
 */
router.get('/user/:userId', async (req, res) => {
  try {
    const { userId } = req.params;
    const { status } = req.query;

    console.log(`🔍 Fetching scheduled rides for user: ${userId}, status: ${status || 'all'}`);

    let query = db.collection('ScheduledRides').where('customerId', '==', userId);
    
    if (status) {
      query = query.where('status', '==', status);
    }

    const snapshot = await query.orderBy('scheduledDateTime', 'desc').get();
    
    const scheduledRides = [];
    snapshot.forEach(doc => {
      const data = doc.data();
      scheduledRides.push({
        id: doc.id,
        ...data,
        scheduledDateTime: data.scheduledDateTime?.toDate?.()?.toISOString() || data.scheduledDateTime
      });
    });

    console.log(`✅ Found ${scheduledRides.length} scheduled rides for user ${userId}`);

    res.status(200).json({
      success: true,
      rides: scheduledRides,
      total: scheduledRides.length
    });

  } catch (error) {
    console.error('❌ Error fetching scheduled rides:', error);
    res.status(500).json({
      success: false,
      message: 'Failed to fetch scheduled rides',
      error: error.message
    });
  }
});

/**
 * @route PUT /api/scheduled-rides/:id/cancel
 * @desc Cancel a scheduled ride
 * @access Public
 */
router.put('/:id/cancel', async (req, res) => {
  try {
    const { id } = req.params;
    const { reason } = req.body;

    // Update the scheduled ride status
    await db.collection('ScheduledRides').doc(id).update({
      status: 'cancelled',
      cancelReason: reason || 'User cancelled',
      cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    });

    // Cancel the scheduled job
    if (scheduledJobs.has(id)) {
      scheduledJobs.get(id).destroy();
      scheduledJobs.delete(id);
      console.log(`🚫 Cancelled scheduled job for ride: ${id}`);
    }

    res.status(200).json({
      success: true,
      message: 'Scheduled ride cancelled successfully'
    });

  } catch (error) {
    console.error('❌ Error cancelling scheduled ride:', error);
    res.status(500).json({
      success: false,
      message: 'Failed to cancel scheduled ride',
      error: error.message
    });
  }
});

/**
 * Schedule a cron job to trigger a ride at the specified time
 */
function scheduleRideJob(rideId, scheduledTime, rideData) {
  // Calculate cron expression for the exact time
  const momentTime = moment(scheduledTime);
  const cronExpression = `${momentTime.second()} ${momentTime.minute()} ${momentTime.hour()} ${momentTime.date()} ${momentTime.month() + 1} *`;

  console.log(`🕐 Scheduling job for ride ${rideId}: ${cronExpression} (${momentTime.format('YYYY-MM-DD HH:mm:ss')})`);

  const task = cron.schedule(cronExpression, async () => {
    try {
      console.log(`🚗 Triggering scheduled ride: ${rideId}`);
      
      // Create the actual ride order
      await createRideOrder(rideId, rideData);
      
      // Update scheduled ride status
      await db.collection('ScheduledRides').doc(rideId).update({
        status: 'triggered',
        triggeredAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp()
      });

      // Remove from scheduled jobs
      scheduledJobs.delete(rideId);
      task.destroy();

      console.log(`✅ Successfully triggered scheduled ride: ${rideId}`);
      
    } catch (error) {
      console.error(`❌ Error triggering scheduled ride ${rideId}:`, error);
      
      // Update to failed status
      await db.collection('ScheduledRides').doc(rideId).update({
        status: 'failed',
        errorMessage: error.message,
        updatedAt: admin.firestore.FieldValue.serverTimestamp()
      });
    }
  }, {
    scheduled: true,
    timezone: 'Asia/Manila' // Adjust timezone as needed
  });

  // Store the job reference
  scheduledJobs.set(rideId, task);
}

/**
 * Create the actual ride order when scheduled time arrives
 */
async function createRideOrder(scheduledRideId, rideData) {
  try {
    const orderData = {
      customerId: rideData.customerId,
      customerName: rideData.customerName,
      customerPhone: rideData.customerPhone,
      customerEmail: rideData.customerEmail,
      pickupLocation: rideData.pickupLocation,
      destinationLocation: rideData.destinationLocation,
      fare: rideData.fare,
      rideType: rideData.rideType,
      specialInstructions: rideData.specialInstructions,
      profilePicture: rideData.profilePicture,
      status: 'pending',
      rideStatus: 'pending',
      scheduledRideId: scheduledRideId,
      isScheduledRide: true,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    };

    // Create the order in CustomerOrders collection
    const orderRef = await db.collection('CustomerOrders').add(orderData);
    
    console.log(`📱 Created ride order: ${orderRef.id} from scheduled ride: ${scheduledRideId}`);
    
    // TODO: Send push notification to customer
    // TODO: Notify available drivers
    
    return orderRef.id;
    
  } catch (error) {
    console.error('❌ Error creating ride order:', error);
    throw error;
  }
}

/**
 * Load existing scheduled rides on server startup
 */
async function loadExistingScheduledRides() {
  try {
    console.log('🔄 Loading existing scheduled rides...');
    
    const now = moment();
    const snapshot = await db.collection('ScheduledRides')
      .where('status', '==', 'scheduled')
      .where('scheduledDateTime', '>', admin.firestore.Timestamp.fromDate(now.toDate()))
      .get();

    let loaded = 0;
    snapshot.forEach(doc => {
      const data = doc.data();
      const scheduledTime = data.scheduledDateTime.toDate();
      
      if (moment(scheduledTime).isAfter(now)) {
        scheduleRideJob(doc.id, scheduledTime, data);
        loaded++;
      }
    });

    console.log(`✅ Loaded ${loaded} existing scheduled rides`);
    
  } catch (error) {
    console.error('❌ Error loading existing scheduled rides:', error);
  }
}

// Load existing scheduled rides when the server starts
loadExistingScheduledRides();

/**
 * @route DELETE /api/scheduled-rides/:id
 * @desc Cancel a scheduled ride
 * @access Public
 */
router.delete('/:id', async (req, res) => {
  try {
    const { id } = req.params;

    if (!id) {
      return res.status(400).json({
        success: false,
        message: 'Ride ID is required'
      });
    }

    console.log(`🛑 Cancelling scheduled ride: ${id}`);

    // Debug: Check what's in Firestore
    console.log(`🔍 Looking for document with ID: ${id}`);

    // Cancel the scheduled job if it exists
    if (scheduledJobs.has(id)) {
      const job = scheduledJobs.get(id);
      job.destroy();
      scheduledJobs.delete(id);
      console.log(`✅ Cancelled scheduled job for ride: ${id}`);
    } else {
      console.log(`⚠️ No scheduled job found for ride: ${id}`);
    }

    // Delete from Firestore
    const rideRef = db.collection('ScheduledRides').doc(id);
    const rideDoc = await rideRef.get();
    
    console.log(`🔍 Document exists: ${rideDoc.exists}`);
    if (rideDoc.exists) {
      console.log(`🔍 Document data:`, rideDoc.data());
    }
    
    if (!rideDoc.exists) {
      console.log(`❌ Document not found in Firestore with ID: ${id}`);
      return res.status(404).json({
        success: false,
        message: 'Scheduled ride not found'
      });
    }

    await rideRef.delete();
    console.log(`✅ Deleted scheduled ride from Firestore: ${id}`);

    res.json({
      success: true,
      message: 'Scheduled ride cancelled successfully',
      rideId: id
    });

  } catch (error) {
    console.error('❌ Error cancelling scheduled ride:', error);
    res.status(500).json({
      success: false,
      message: 'Failed to cancel scheduled ride',
      error: error.message
    });
  }
});

module.exports = router;
