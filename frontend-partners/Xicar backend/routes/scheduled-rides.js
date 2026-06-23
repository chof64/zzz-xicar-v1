const express = require('express');
const admin = require('../config/firebase');
const cron = require('node-cron');
const moment = require('moment');
const router = express.Router();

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
