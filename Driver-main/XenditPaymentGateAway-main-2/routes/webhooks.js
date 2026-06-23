const express = require('express');
const admin = require('firebase-admin');
const router = express.Router();

// Initialize Firebase Admin if not already done
if (!admin.apps.length) {
  try {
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
    console.log('✅ Firebase Admin initialized with hardcoded credentials');
  } catch (error) {
    console.error('❌ Failed to initialize Firebase Admin:', error.message);
  }
}

const db = admin.firestore();

/**
 * Update payment status in Firebase
 */
async function updatePaymentStatus(paymentId, status, additionalData = {}) {
  try {
    // Find payment by paymentId (Xendit payment ID)
    const paymentsRef = db.collection('payments');
    const snapshot = await paymentsRef
      .where('paymentId', '==', paymentId)
      .limit(1)
      .get();

    if (snapshot.empty) {
      console.log(`⚠️ Payment record not found for paymentId: ${paymentId}`);
      return false;
    }

    const paymentDoc = snapshot.docs[0];
    const updateData = {
      status: status,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      ...additionalData
    };

    if (status === 'paid' || status === 'completed') {
      updateData.processedAt = admin.firestore.FieldValue.serverTimestamp();
    }

    await paymentDoc.ref.update(updateData);
    console.log(`✅ Payment status updated: ${paymentId} -> ${status}`);
    return true;
  } catch (error) {
    console.error('❌ Error updating payment status:', error);
    return false;
  }
}

/**
 * Add wallet balance to driver (riders collection)
 */
async function addDriverWalletBalance(driverId, amount, paymentData = {}) {
  try {
    // Update wallet balance in riders collection
    const riderRef = db.collection('riders').doc(driverId);
    const riderDoc = await riderRef.get();
    
    if (!riderDoc.exists) {
      console.error(`❌ Driver document not found for driverId: ${driverId}`);
      return false;
    }
    
    const driverData = riderDoc.data();
    const currentBalance = driverData.walletBalance || 0;
    const driverName = driverData.fullName || driverData.name || 'Unknown Driver';
    
    await riderRef.update({
      walletBalance: admin.firestore.FieldValue.increment(amount),
      availableBalance: admin.firestore.FieldValue.increment(amount), // Also update availableBalance for UI
      lastTopUp: admin.firestore.FieldValue.serverTimestamp(),
      lastTopUpAmount: amount
    });
    
    console.log(`✅ Driver wallet balance updated: ${driverId} (₱${currentBalance.toFixed(2)} → ₱${(currentBalance + amount).toFixed(2)})`);
    
    // Record transaction in DriversWallet collection using driver's UID as document ID
    try {
      const walletRef = db.collection('DriversWallet').doc(driverId);
      const walletDoc = await walletRef.get();
      
      // Get current transactions array or initialize empty array
      const currentTransactions = walletDoc.exists ? (walletDoc.data().transactions || []) : [];
      
      // Create new transaction object - use regular Date() instead of serverTimestamp() for array
      const newTransaction = {
        type: 'topup',
        amount: amount,
        description: `Wallet Top-up via ${paymentData.paymentMethod || 'Online Payment'}`,
        paymentMethod: paymentData.paymentMethod || 'online_payment',
        paymentId: paymentData.paymentId || null,
        orderId: paymentData.orderId || null,
        previousBalance: currentBalance,
        newBalance: currentBalance + amount,
        timestamp: new Date().toISOString(),
        createdAt: new Date().toISOString(),
        status: 'completed'
      };
      
      // Update or create the driver's wallet document
      await walletRef.set({
        driverId: driverId,
        driverName: driverName,
        currentBalance: currentBalance + amount,
        totalTopUps: admin.firestore.FieldValue.increment(amount),
        lastTopUpAmount: amount,
        lastTopUpDate: admin.firestore.FieldValue.serverTimestamp(),
        transactions: admin.firestore.FieldValue.arrayUnion(newTransaction),
        updatedAt: admin.firestore.FieldValue.serverTimestamp()
      }, { merge: true });
      
      console.log(`💰 DriversWallet transaction recorded for ${driverName} (${driverId}): +₱${amount.toFixed(2)}`);
    } catch (walletError) {
      console.error('❌ Error recording DriversWallet transaction:', walletError);
    }
    
    // Record to DriversWalletTransactions collection (separate documents for each transaction)
    try {
      await db.collection('DriversWalletTransactions').add({
        driverId: driverId,
        driverName: driverName,
        type: 'topup',
        amount: amount,
        description: `Wallet Top-up via ${paymentData.paymentMethod || 'Online Payment'}`,
        paymentMethod: paymentData.paymentMethod || 'online_payment',
        paymentId: paymentData.paymentId || null,
        orderId: paymentData.orderId || null,
        previousBalance: currentBalance,
        newBalance: currentBalance + amount,
        timestamp: admin.firestore.Timestamp.now(),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        status: 'completed'
      });
      console.log(`📝 DriversWalletTransactions recorded: +₱${amount.toFixed(2)} for ${driverName}`);
    } catch (txError) {
      console.error('❌ Error recording DriversWalletTransactions:', txError);
    }
    
    // Record to Revenue collection (similar to passenger payments)
    try {
      await db.collection('Revenue').add({
        type: 'driver_topup',
        amount: amount,
        driverId: driverId,
        driverName: driverName,
        description: `Driver Wallet Top-up via ${paymentData.paymentMethod || 'Online Payment'}`,
        paymentMethod: paymentData.paymentMethod || 'online_payment',
        paymentId: paymentData.paymentId || null,
        orderId: paymentData.orderId || null,
        previousBalance: currentBalance,
        newBalance: currentBalance + amount,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        status: 'completed'
      });
      console.log(`💰 Revenue recorded: Driver top-up ₱${amount.toFixed(2)} from ${driverName} (${driverId})`);
    } catch (revenueError) {
      console.error(`⚠️ Error recording revenue for driver top-up:`, revenueError);
    }
    
    return true;
  } catch (error) {
    console.error('❌ Error updating driver wallet balance:', error);
    return false;
  }
}

/**
 * Add wallet balance to user (users collection) - for passengers
 */
async function addWalletBalance(userId, amount) {
  try {
    const userRef = db.collection('users').doc(userId);
    await userRef.update({
      walletBalance: admin.firestore.FieldValue.increment(amount),
      lastTopUp: admin.firestore.FieldValue.serverTimestamp(),
      lastTopUpAmount: amount
    });
    
    // Create transaction record
    await userRef.collection('transactions').add({
      type: 'topup',
      amount: amount,
      description: `Wallet Top-up - ₱${amount.toFixed(2)}`,
      timestamp: admin.firestore.FieldValue.serverTimestamp(),
      method: 'online_payment'
    });
    
    console.log(`✅ Wallet balance updated for ${userId}: +₱${amount.toFixed(2)}`);
    return true;
  } catch (error) {
    console.error('❌ Error updating wallet balance:', error);
    return false;
  }
}

/**
 * Process successful payment
 */
async function processSuccessfulPayment(data) {
  try {
    const { id, amount, external_id, payment_method, paid_at } = data;

    // Update payment status
    await updatePaymentStatus(id, 'paid', {
      paymentMethod: payment_method,
      processedAmount: amount,
      paidAt: paid_at
    });

    // Extract userId from external_id (format: topup_userId_timestamp or xicar-orderId-uuid)
    let userId = null;
    
    if (external_id.startsWith('topup_')) {
      const parts = external_id.split('_');
      if (parts.length >= 2) {
        userId = parts[1];
      }
    } else if (external_id.startsWith('xicar-')) {
      // For ride payments, extract from the orderId
      const parts = external_id.split('-');
      if (parts.length >= 2) {
        const orderId = parts[1];
        if (orderId.startsWith('topup_')) {
          const orderParts = orderId.split('_');
          if (orderParts.length >= 2) {
            userId = orderParts[1];
          }
        }
      }
    }

    if (userId) {
      // Add amount to wallet balance
      await addWalletBalance(userId, amount);
      console.log(`✅ Payment processed successfully: ${id} for user ${userId}`);
    } else {
      console.log(`⚠️ Could not extract userId from external_id: ${external_id}`);
    }

    return true;
  } catch (error) {
    console.error('❌ Error processing successful payment:', error);
    return false;
  }
}

/**
 * Xendit Webhook Handler
 */
router.post('/xendit', async (req, res) => {
  console.log('🔔 Webhook received from Xendit:');
  console.log('Headers:', req.headers);
  console.log('Body:', JSON.stringify(req.body, null, 2));
  
  // Xendit sends different formats, handle both
  const event = req.body.event || req.body.status;
  const data = req.body.data || req.body;
  
  try {
    // Handle invoice.paid or payment.paid or SUCCEEDED events or ewallet.capture
    if (event === 'invoice.paid' || event === 'payment.paid' || event === 'ewallet.capture' || data.status === 'PAID' || data.status === 'SUCCEEDED') {
      const amount = data.amount || data.charge_amount || data.capture_amount;
      const orderId = data.external_id || data.reference_id;
      
      console.log('✅ Payment SUCCESS:', {
        id: data.id,
        amount: amount,
        status: data.status,
        orderId: orderId,
        timestamp: new Date().toISOString()
      });
      
      // Update payment status in Firebase
      await updatePaymentStatus(data.id, 'completed', {
        paymentMethod: data.payment_method || data.channel_code,
        processedAmount: amount,
        paidAt: data.paid_at || data.updated
      });
      
      // Check if this is a wallet top-up or a ride payment or booking fees
      const description = data.description || '';
      const metadata = data.metadata || {};
      const metadataDescription = metadata.description || '';
      const metadataOrderId = metadata.order_id || '';
      
      // Check for top-up: can be in description, metadata description, orderId, or metadata user_type
      const isTopUp = description.includes('Wallet Top-up') || 
                      description.toLowerCase().includes('top-up') ||
                      metadataDescription.includes('Wallet Top-up') || 
                      metadataDescription.toLowerCase().includes('top-up') ||
                      (orderId && orderId.includes('topup_')) ||
                      (metadataOrderId && metadataOrderId.includes('topup_')) ||
                      (metadata.user_type === 'driver' && metadata.isDriver === true);
      const isRidePayment = description.includes('Ride Payment') || metadataDescription.includes('Ride Payment');
      const isBookingFees = description.includes('Booking Fees') || metadataDescription.includes('Booking Fees') || 
                            (orderId && orderId.includes('booking-fees-')) || 
                            (metadataOrderId && metadataOrderId.includes('booking-fees-'));
      
      console.log(`📝 Payment type check:`, {
        description: description,
        metadataDescription: metadataDescription,
        orderId: orderId,
        metadataOrderId: metadataOrderId,
        metadata: metadata,
        isTopUp: isTopUp,
        isRidePayment: isRidePayment,
        isBookingFees: isBookingFees,
        fullData: JSON.stringify(data, null, 2)
      });
      
      // Handle booking fees payment
      if (isBookingFees) {
        console.log(`💳 Processing booking fees payment...`);
        
        let driverId = metadata.user_id || metadata.userId;
        
        // Also check data.userId or data.user_id directly
        if (!driverId) {
          driverId = data.userId || data.user_id;
        }
        
        // Extract driverId from orderId if not in metadata (format: booking-fees-driverId-timestamp or xicar-booking-fees-driverId-timestamp)
        if (!driverId && orderId) {
          // Handle format: xicar-booking-fees-driverId-timestamp-timestamp
          if (orderId.includes('booking-fees-')) {
            const bookingFeesIndex = orderId.indexOf('booking-fees-');
            const afterBookingFees = orderId.substring(bookingFeesIndex + 'booking-fees-'.length);
            const parts = afterBookingFees.split('-');
            console.log(`🔍 Extracting driverId from orderId: ${orderId}, afterBookingFees: ${afterBookingFees}, parts:`, parts);
            if (parts.length >= 1) {
              driverId = parts[0]; // First part after "booking-fees-" is the driverId
            }
          }
        }
        
        // Also try metadata.order_id if still not found
        if (!driverId && metadataOrderId && metadataOrderId.includes('booking-fees-')) {
          const bookingFeesIndex = metadataOrderId.indexOf('booking-fees-');
          const afterBookingFees = metadataOrderId.substring(bookingFeesIndex + 'booking-fees-'.length);
          const parts = afterBookingFees.split('-');
          console.log(`🔍 Extracting driverId from metadata.order_id: ${metadataOrderId}, parts:`, parts);
          if (parts.length >= 1) {
            driverId = parts[0];
          }
        }
        
        console.log(`👤 Extracted driverId: ${driverId}`);
        
        if (driverId && driverId !== 'unknown') {
          try {
            // Clear booking fees in riders collection
            const riderRef = db.collection('riders').doc(driverId);
            
            // First check if document exists
            const riderDoc = await riderRef.get();
            if (!riderDoc.exists) {
              console.error(`❌ Rider document not found for driverId: ${driverId}`);
            } else {
              const currentFees = riderDoc.data().bookingFeesOwed || 0;
              console.log(`💰 Current booking fees owed: ₱${currentFees}`);
              
              await riderRef.update({
                bookingFeesOwed: 0,
                lastBookingFeePayment: admin.firestore.FieldValue.serverTimestamp(),
                lastBookingFeeAmount: amount
              });
              
              console.log(`✅ Booking fees cleared for driver: ${driverId} (₱${amount})`);
              
              // Add to Revenue collection
              try {
                await db.collection('Revenue').add({
                  type: 'booking_fee',
                  amount: amount,
                  driverId: driverId,
                  description: `Booking Fee Payment from Driver`,
                  paymentMethod: data.payment_method || data.channel_code || 'online',
                  paymentId: data.id,
                  orderId: orderId,
                  metadata: metadata,
                  createdAt: admin.firestore.FieldValue.serverTimestamp(),
                  timestamp: admin.firestore.FieldValue.serverTimestamp(),
                  status: 'completed'
                });
                console.log(`💰 Revenue recorded: ₱${amount} from driver ${driverId}`);
              } catch (revenueError) {
                console.error(`⚠️ Error recording revenue:`, revenueError);
              }
            }
          } catch (error) {
            console.error(`❌ Error clearing booking fees for driver ${driverId}:`, error);
            console.error(`Full error:`, error.stack);
          }
        } else {
          console.log(`⚠️ No driverId found for booking fees payment`);
          console.log(`⚠️ OrderId: ${orderId}`);
          console.log(`⚠️ Metadata:`, JSON.stringify(metadata, null, 2));
          console.log(`⚠️ Full data:`, JSON.stringify(data, null, 2));
        }
      }
      // Only add to wallet if it's a TOP-UP, not a ride payment
      else if (isTopUp && !isRidePayment) {
        let userId = null;
        let isDriver = false;
        
        // Check metadata for driver identification
        if (data.metadata && data.metadata.user_id && data.metadata.user_id !== 'unknown') {
          userId = data.metadata.user_id;
          isDriver = data.metadata.user_type === 'driver' || data.metadata.isDriver === true;
        } 
        
        // If userId not found in metadata or is 'unknown', extract from orderId
        if (!userId || userId === 'unknown') {
          // Check metadata.order_id first (more reliable)
          const metadataOrderId = data.metadata?.order_id;
          const extractOrderId = metadataOrderId || orderId;
          
          if (extractOrderId && extractOrderId.includes('topup_')) {
            // Extract from orderId format: topup_userId_timestamp or xicar-topup_userId_timestamp-extraTimestamp
            const topupMatch = extractOrderId.match(/topup_([a-zA-Z0-9]+)_/);
            if (topupMatch && topupMatch[1]) {
              userId = topupMatch[1];
              console.log(`✅ Extracted userId from orderId: ${userId}`);
              
              // Check if this is a driver by looking up in riders collection
              try {
                const riderDoc = await db.collection('riders').doc(userId).get();
                if (riderDoc.exists) {
                  isDriver = true;
                  console.log(`✅ Confirmed driver: ${userId}`);
                } else {
                  console.log(`ℹ️ User ${userId} not found in riders, assuming passenger`);
                }
              } catch (error) {
                console.log(`⚠️ Error checking if user is driver: ${error.message}`);
              }
            }
          }
        }
        
        if (userId && userId !== 'unknown') {
          // Use different function based on user type
          if (isDriver) {
            await addDriverWalletBalance(userId, amount, {
              paymentMethod: data.payment_method || data.channel_code,
              paymentId: data.id,
              orderId: orderId
            });
            console.log(`💰 Driver wallet credited (TOP-UP): ${userId} +₱${amount}`);
          } else {
            await addWalletBalance(userId, amount);
            console.log(`💰 Passenger wallet credited (TOP-UP): ${userId} +₱${amount}`);
          }
        } else {
          console.log(`⚠️ No userId found in metadata or orderId: ${orderId}`);
        }
      } else if (isRidePayment) {
        console.log(`🚗 Ride payment processed - wallet NOT credited (amount: ₱${amount})`);
      } else {
        console.log(`⚠️ Unknown payment type - wallet NOT credited`);
      }
      
    } 
    // Handle failed or expired payments
    else if (event === 'invoice.failed' || event === 'invoice.expired' || event === 'payment.failed' || data.status === 'FAILED' || data.status === 'EXPIRED') {
      console.log('❌ Payment FAILED/EXPIRED:', {
        id: data.id,
        amount: data.amount || data.charge_amount,
        status: data.status,
        orderId: data.external_id || data.reference_id,
        timestamp: new Date().toISOString()
      });
      
      const failureStatus = (event === 'invoice.expired' || data.status === 'EXPIRED') ? 'expired' : 'failed';
      await updatePaymentStatus(data.id, failureStatus, {
        failureReason: data.failure_code || data.failure_message || 'Payment failed or expired'
      });
    }
    // Handle pending status
    else if (data.status === 'PENDING' || data.status === 'ACTIVE') {
      console.log('⏳ Payment PENDING:', {
        id: data.id,
        amount: data.amount || data.charge_amount,
        status: data.status,
        orderId: data.external_id || data.reference_id
      });
      
      await updatePaymentStatus(data.id, 'pending');
    }
    
    // Always respond with 200 to acknowledge receipt
    res.status(200).json({ 
      received: true,
      processed: true,
      timestamp: new Date().toISOString()
    });
    
  } catch (error) {
    console.error('❌ Webhook processing error:', error);
    // Still acknowledge to prevent retries
    res.status(200).json({ 
      received: true, 
      processed: false,
      error: error.message 
    });
  }
});

/**
 * Check payment status endpoint (for app to poll)
 */
router.get('/payment-status/:paymentId', async (req, res) => {
  try {
    const { paymentId } = req.params;
    
    // Find payment in Firebase
    const paymentsRef = db.collection('payments');
    const snapshot = await paymentsRef
      .where('paymentId', '==', paymentId)
      .limit(1)
      .get();

    if (snapshot.empty) {
      return res.status(404).json({
        success: false,
        error: 'Payment not found',
        status: 'not_found'
      });
    }

    const paymentData = snapshot.docs[0].data();
    
    res.status(200).json({
      success: true,
      status: paymentData.status,
      amount: paymentData.amount,
      paymentMethod: paymentData.paymentMethod,
      orderId: paymentData.orderId,
      createdAt: paymentData.createdAt,
      updatedAt: paymentData.updatedAt,
      processedAt: paymentData.processedAt
    });
    
  } catch (error) {
    console.error('❌ Payment status check error:', error);
    res.status(500).json({
      success: false,
      error: error.message,
      status: 'error'
    });
  }
});

/**
 * Test endpoint to verify webhook is working
 */
router.get('/test', (req, res) => {
  res.status(200).json({
    message: 'Webhook endpoint is working!',
    timestamp: new Date().toISOString(),
    firebaseConnected: admin.apps.length > 0
  });
});

/**
 * Xendit Payout Webhook Handler (for driver withdrawals v2 API)
 * Events: payout.succeeded, payout.failed, payout.reversed
 */
router.post('/xendit/payout', async (req, res) => {
  console.log('🔔 Payout Webhook received from Xendit:');
  console.log('Headers:', req.headers);
  console.log('Body:', JSON.stringify(req.body, null, 2));
  
  const event = req.body.event;
  const data = req.body.data || req.body;
  
  try {
    const payoutId = data.id;
    const referenceId = data.reference_id; // This is the withdrawalId from Firestore
    const status = data.status;
    const amount = data.amount;
    const failureCode = data.failure_code;
    const metadata = data.metadata || {};
    const driverId = metadata.driverId;
    
    console.log(`📤 Payout Event: ${event}`, {
      payoutId,
      referenceId,
      status,
      amount,
      driverId,
      failureCode
    });
    
    // Find the withdrawal request in Firestore
    let withdrawalRef;
    let withdrawalDoc;
    
    if (referenceId) {
      withdrawalRef = db.collection('payoutRequest').doc(referenceId);
      withdrawalDoc = await withdrawalRef.get();
    }
    
    if (!withdrawalDoc || !withdrawalDoc.exists) {
      // Try to find by xenditPayoutId
      const snapshot = await db.collection('payoutRequest')
        .where('xenditPayoutId', '==', payoutId)
        .limit(1)
        .get();
      
      if (!snapshot.empty) {
        withdrawalRef = snapshot.docs[0].ref;
        withdrawalDoc = snapshot.docs[0];
      }
    }
    
    // Handle payout.succeeded
    if (event === 'payout.succeeded' || status === 'SUCCEEDED') {
      console.log(`✅ Payout SUCCEEDED: ${payoutId}`);
      
      if (withdrawalDoc && withdrawalDoc.exists) {
        const withdrawalData = withdrawalDoc.data();
        
        // Update withdrawal request status
        await withdrawalRef.update({
          status: 'completed',
          xenditStatus: 'SUCCEEDED',
          completedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp()
        });
        
        // Determine if this is a driver (riders) or passenger (bookers)
        const driverIdFromData = withdrawalData.driverId || driverId;
        const userIdFromData = withdrawalData.userId || metadata.userId;
        
        // Try to update driver's balance first (riders collection)
        if (driverIdFromData) {
          try {
            const riderRef = db.collection('riders').doc(driverIdFromData);
            const riderDoc = await riderRef.get();
            if (riderDoc.exists) {
              await riderRef.update({
                pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
              });
              
              // Record transaction in DriversWalletTransactions
              await db.collection('DriversWalletTransactions').add({
                driverId: driverIdFromData,
                type: 'withdrawal',
                amount: -withdrawalData.amount,
                description: `Withdrawal to ${withdrawalData.paymentMethod || withdrawalData.channelCode}`,
                status: 'completed',
                withdrawalId: referenceId,
                xenditPayoutId: payoutId,
                channelCode: data.channel_code,
                timestamp: admin.firestore.FieldValue.serverTimestamp(),
                createdAt: admin.firestore.FieldValue.serverTimestamp()
              });
              
              console.log(`✅ Driver withdrawal completed: ${driverIdFromData} - ₱${withdrawalData.amount}`);
            }
          } catch (driverError) {
            console.log(`ℹ️ Not a driver or driver doc not found: ${driverIdFromData}`);
          }
        }
        
        // Try to update passenger's balance (users collection - NOT bookers!)
        if (userIdFromData) {
          try {
            const userRef = db.collection('users').doc(userIdFromData);
            const userDoc = await userRef.get();
            if (userDoc.exists) {
              await userRef.update({
                pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
              });
              
              // Record transaction in user's transactions subcollection
              await db.collection('users').doc(userIdFromData).collection('transactions').add({
                type: 'withdrawal',
                amount: -withdrawalData.amount,
                description: `Withdrawal to ${withdrawalData.paymentMethod || withdrawalData.channelCode}`,
                status: 'completed',
                withdrawalId: referenceId,
                xenditPayoutId: payoutId,
                channelCode: data.channel_code,
                timestamp: admin.firestore.FieldValue.serverTimestamp(),
                createdAt: admin.firestore.FieldValue.serverTimestamp()
              });
              
              console.log(`✅ Passenger withdrawal completed: ${userIdFromData} - ₱${withdrawalData.amount}`);
            }
          } catch (userError) {
            console.log(`ℹ️ User doc not found: ${userIdFromData}`, userError.message);
          }
        }
      }
    }
    
    // Handle payout.failed
    else if (event === 'payout.failed' || status === 'FAILED') {
      console.log(`❌ Payout FAILED: ${payoutId}, Reason: ${failureCode}`);
      
      if (withdrawalDoc && withdrawalDoc.exists) {
        const withdrawalData = withdrawalDoc.data();
        
        // Update withdrawal request status
        await withdrawalRef.update({
          status: 'failed',
          xenditStatus: 'FAILED',
          failureCode: failureCode,
          rejectionReason: getPayoutFailureReason(failureCode),
          updatedAt: admin.firestore.FieldValue.serverTimestamp()
        });
        
        // Determine if this is a driver (riders) or passenger (bookers)
        const driverIdFromData = withdrawalData.driverId || driverId;
        const userIdFromData = withdrawalData.userId || metadata.userId;
        
        // Try to refund to driver's balance first (riders collection)
        if (driverIdFromData) {
          try {
            const riderRef = db.collection('riders').doc(driverIdFromData);
            const riderDoc = await riderRef.get();
            if (riderDoc.exists) {
              await riderRef.update({
                availableBalance: admin.firestore.FieldValue.increment(withdrawalData.amount),
                pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
              });
              console.log(`💰 Refunded ₱${withdrawalData.amount} to driver ${driverIdFromData} due to failed payout`);
            }
          } catch (driverError) {
            console.log(`ℹ️ Not a driver or driver doc not found: ${driverIdFromData}`);
          }
        }
        
        // Try to refund to passenger's balance (users collection - NOT bookers!)
        if (userIdFromData) {
          try {
            const userRef = db.collection('users').doc(userIdFromData);
            const userDoc = await userRef.get();
            if (userDoc.exists) {
              await userRef.update({
                walletBalance: admin.firestore.FieldValue.increment(withdrawalData.amount),
                pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
              });
              console.log(`💰 Refunded ₱${withdrawalData.amount} to passenger ${userIdFromData} due to failed payout`);
            }
          } catch (userError) {
            console.log(`ℹ️ User doc not found: ${userIdFromData}`, userError.message);
          }
        }
      }
    }
    
    // Handle payout.reversed
    else if (event === 'payout.reversed' || status === 'REVERSED') {
      console.log(`🔄 Payout REVERSED: ${payoutId}`);
      
      if (withdrawalDoc && withdrawalDoc.exists) {
        const withdrawalData = withdrawalDoc.data();
        
        // Update withdrawal request status
        await withdrawalRef.update({
          status: 'reversed',
          xenditStatus: 'REVERSED',
          reversedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp()
        });
        
        // Determine if this is a driver (riders) or passenger (bookers)
        const driverIdFromData = withdrawalData.driverId || driverId;
        const userIdFromData = withdrawalData.userId || metadata.userId;
        
        // Try to refund to driver's balance first (riders collection)
        if (driverIdFromData) {
          try {
            const riderRef = db.collection('riders').doc(driverIdFromData);
            const riderDoc = await riderRef.get();
            if (riderDoc.exists) {
              await riderRef.update({
                availableBalance: admin.firestore.FieldValue.increment(withdrawalData.amount),
                pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
              });
              
              // Record reversal transaction
              await db.collection('DriversWalletTransactions').add({
                driverId: driverIdFromData,
                type: 'withdrawal_reversed',
                amount: withdrawalData.amount,
                description: `Withdrawal reversed - funds returned`,
                status: 'completed',
                withdrawalId: referenceId,
                xenditPayoutId: payoutId,
                timestamp: admin.firestore.FieldValue.serverTimestamp(),
                createdAt: admin.firestore.FieldValue.serverTimestamp()
              });
              
              console.log(`💰 Refunded ₱${withdrawalData.amount} to driver ${driverIdFromData} due to reversed payout`);
            }
          } catch (driverError) {
            console.log(`ℹ️ Not a driver or driver doc not found: ${driverIdFromData}`);
          }
        }
        
        // Try to refund to passenger's balance (users collection - NOT bookers!)
        if (userIdFromData) {
          try {
            const userRef = db.collection('users').doc(userIdFromData);
            const userDoc = await userRef.get();
            if (userDoc.exists) {
              await userRef.update({
                walletBalance: admin.firestore.FieldValue.increment(withdrawalData.amount),
                pendingWithdrawal: admin.firestore.FieldValue.increment(-withdrawalData.amount)
              });
              
              // Record reversal transaction
              await db.collection('users').doc(userIdFromData).collection('transactions').add({
                type: 'withdrawal_reversed',
                amount: withdrawalData.amount,
                description: `Withdrawal reversed - funds returned`,
                status: 'completed',
                withdrawalId: referenceId,
                xenditPayoutId: payoutId,
                timestamp: admin.firestore.FieldValue.serverTimestamp(),
                createdAt: admin.firestore.FieldValue.serverTimestamp()
              });
              
              console.log(`💰 Refunded ₱${withdrawalData.amount} to passenger ${userIdFromData} due to reversed payout`);
            }
          } catch (userError) {
            console.log(`ℹ️ User doc not found: ${userIdFromData}`, userError.message);
          }
        }
      }
    }
    
    // Acknowledge webhook
    res.status(200).json({
      received: true,
      processed: true,
      event: event,
      payoutId: payoutId,
      timestamp: new Date().toISOString()
    });
    
  } catch (error) {
    console.error('❌ Payout webhook processing error:', error);
    res.status(200).json({
      received: true,
      processed: false,
      error: error.message
    });
  }
});

/**
 * Get human-readable payout failure reason
 */
function getPayoutFailureReason(failureCode) {
  const reasons = {
    'INSUFFICIENT_BALANCE': 'Platform has insufficient balance. Please try again later.',
    'INVALID_DESTINATION': 'The account number is invalid or does not exist. Please check your account details.',
    'DESTINATION_MAXIMUM_LIMIT': 'The recipient account has reached its maximum limit.',
    'REJECTED_BY_CHANNEL': 'The transfer was rejected by the bank/e-wallet. Please try again.',
    'TEMPORARY_TRANSFER_ERROR': 'Temporary network error. Please try again in a few hours.',
    'TRANSFER_ERROR': 'Transfer failed. Please check your account details and try again.'
  };
  return reasons[failureCode] || `Withdrawal failed: ${failureCode}`;
}

module.exports = router;
