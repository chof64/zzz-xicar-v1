/**
 * Cloud Functions for Xicar - Scheduled Booking Notifications
 * Checks for upcoming scheduled bookings and sends notifications to users
 */

const {onSchedule} = require("firebase-functions/v2/scheduler");
const {onCall, onRequest, HttpsError} = require("firebase-functions/v2/https");
const {onDocumentCreated, onDocumentUpdated} = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");
const logger = require("firebase-functions/logger");
const sgMail = require("@sendgrid/mail");
const axios = require("axios");

// Initialize Firebase Admin
admin.initializeApp();

// SendGrid Configuration
const SENDGRID_API_KEY = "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";
sgMail.setApiKey(SENDGRID_API_KEY);

// Email sender (verified in SendGrid)
const FROM_EMAIL = "elliewilliams0122@gmail.com"; // Verified sender email
const REPLY_TO_EMAIL = "xicar@xicar.com"; // Reply-to address

// Backend API Configuration (deployed on Render)
const MAPS_BACKEND_URL = process.env.MAPS_BACKEND_URL || "https://googlemap-7ntz.onrender.com";

/**
 * Helper function to call backend API with retry logic for Render free tier wake-up
 * Render free tier sleeps after 15 min - first request wakes it up (takes ~30s)
 * @param {string} endpoint - API endpoint path
 * @param {object} params - Query parameters
 * @param {number} maxRetries - Maximum retry attempts (default: 3)
 * @returns {Promise<any>} API response data
 */
async function callBackendWithRetry(endpoint, params = {}, maxRetries = 3) {
  for (let attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      logger.info(`Calling backend API (attempt ${attempt}/${maxRetries})`, {
        endpoint,
        url: `${MAPS_BACKEND_URL}${endpoint}`,
      });

      const response = await axios.get(`${MAPS_BACKEND_URL}${endpoint}`, {
        params,
        timeout: attempt === 1 ? 45000 : 15000, // First attempt: 45s (wake-up), others: 15s
        headers: {
          "User-Agent": "XICAR-Firebase-Functions/1.0",
        },
      });

      logger.info("Backend API call successful", {
        endpoint,
        attempt,
        status: response.status,
      });

      return response.data;
    } catch (error) {
      const isLastAttempt = attempt === maxRetries;
      const isTimeout = error.code === "ECONNABORTED" || error.code === "ETIMEDOUT";

      logger.warn(`Backend API call failed (attempt ${attempt}/${maxRetries})`, {
        endpoint,
        error: error.message,
        code: error.code,
        isTimeout,
        willRetry: !isLastAttempt,
      });

      if (isLastAttempt) {
        logger.error("Backend API call failed after all retries", {
          endpoint,
          error: error.message,
          attempts: maxRetries,
        });
        throw error;
      }

      // Wait before retry (exponential backoff)
      const waitTime = Math.min(1000 * Math.pow(2, attempt - 1), 10000);
      await new Promise((resolve) => setTimeout(resolve, waitTime));
    }
  }
}

function toNumber(value, fallback = 0) {
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function roundMoney(value) {
  return Math.round(toNumber(value) * 100) / 100;
}

function isOnlinePaidBooking(booking) {
  const paymentMethod = String(booking.paymentMethod || "cash").trim().toLowerCase();
  const paymentStatus = String(booking.paymentStatus || "").trim().toLowerCase();
  return booking.isPaid === true ||
    paymentStatus === "paid" ||
    paymentStatus === "completed" ||
    (paymentMethod && paymentMethod !== "cash" && paymentMethod !== "cod");
}

function sanitizeLocationForFirestore(value) {
  if (value == null) return {address: ""};
  if (typeof value === "string") return {address: value};
  if (typeof value !== "object" || Array.isArray(value)) {
    return {address: String(value)};
  }
  const out = {};
  if (value.address != null) out.address = String(value.address);
  const lat = value.latitude ?? value.lat;
  const lng = value.longitude ?? value.lng ?? value.lon;
  if (Number.isFinite(Number(lat))) out.latitude = Number(lat);
  if (Number.isFinite(Number(lng))) out.longitude = Number(lng);
  return out;
}

/**
 * Callable settlement for completed trips.
 *
 * The driver app may pre-credit online trips before calling this function.
 * This function is idempotent and uses booking flags to avoid double wallet
 * credits while still ensuring earnings and wallet ledger docs are recorded.
 */
exports.completeTrip = onCall(
    {
      region: "asia-southeast1",
    },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError("unauthenticated", "Sign in is required.");
      }

      try {
      const data = request.data || {};
      const bookingId = data.bookingId;
      if (!bookingId || typeof bookingId !== "string") {
        throw new HttpsError("invalid-argument", "bookingId is required.");
      }

      const db = admin.firestore();
      const bookingRef = db.collection("bookings").doc(bookingId);
      const driverRef = db.collection("riders").doc(request.auth.uid);
      const earningRef = db.collection("earnings").doc(bookingId);
      const walletTxRef = db.collection("DriversWalletTransactions")
          .doc(`online_ride_${bookingId}`);

      const result = await db.runTransaction(async (txn) => {
        const [bookingSnap, driverSnap] = await Promise.all([
          txn.get(bookingRef),
          txn.get(driverRef),
        ]);

        if (!bookingSnap.exists) {
          throw new HttpsError("not-found", "Booking not found.");
        }
        if (!driverSnap.exists) {
          throw new HttpsError("not-found", "Driver profile not found.");
        }

        const booking = bookingSnap.data();
        const driver = driverSnap.data();
        const assignedDriverId = booking.riderId || booking.driverId;
        if (assignedDriverId && assignedDriverId !== request.auth.uid) {
          throw new HttpsError(
              "permission-denied",
              "This booking is assigned to another driver.",
          );
        }

        const fare = roundMoney(
            booking.originalFare ?? booking.fare ?? data.fare ?? 0,
        );
        const commissionRate = toNumber(booking.commissionRateValue, 0.15);
        const commissionFee = roundMoney(
            booking.commissionFee ?? fare * commissionRate,
        );
        const tipAmount = roundMoney(booking.tipAmount ?? data.tipAmount ?? 0);
        const driverEarnings = roundMoney(Math.max(fare - commissionFee, 0));
        const walletCredit = roundMoney(driverEarnings + tipAmount);
        const onlinePaid = isOnlinePaidBooking({
          ...booking,
          isPaid: booking.isPaid ?? data.isPaid,
          paymentMethod: booking.paymentMethod ?? data.paymentMethod,
        });

        const bookingUpdate = {
          status: "completed",
          completedAt: booking.completedAt ||
            admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          settlementUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
          commissionFee,
          commissionRateValue: commissionRate,
          driverEarnings,
          tipAmount,
          paymentMethod: booking.paymentMethod || data.paymentMethod || "cash",
          isPaid: onlinePaid,
          paymentStatus: onlinePaid ? "paid" : "cash_collected",
        };

        let walletCreditedNow = false;
        const driverProfileUpdate = {};

        if (onlinePaid && booking.driverWalletCredited !== true && walletCredit > 0) {
          driverProfileUpdate.walletBalance =
            admin.firestore.FieldValue.increment(walletCredit);
          driverProfileUpdate.availableBalance =
            admin.firestore.FieldValue.increment(walletCredit);
          driverProfileUpdate.lastOnlineRideCreditAt =
            admin.firestore.FieldValue.serverTimestamp();
          driverProfileUpdate.lastOnlineRideCreditAmount = walletCredit;

          bookingUpdate.driverWalletCredited = true;
          bookingUpdate.driverWalletCreditAmount = walletCredit;
          bookingUpdate.driverWalletCreditSource = "completeTrip_cloud_function";
          bookingUpdate.driverWalletCreditVersion = 1;
          bookingUpdate.driverWalletCreditedAt =
            admin.firestore.FieldValue.serverTimestamp();
          bookingUpdate.settlementStatus = "driver_wallet_credited";
          walletCreditedNow = true;
        } else if (onlinePaid && booking.driverWalletCredited === true) {
          bookingUpdate.settlementStatus = "driver_wallet_already_credited";
        } else {
          bookingUpdate.settlementStatus = "completed_no_wallet_credit";
        }

        if (booking.earningsRecorded !== true) {
          const pickupLoc = sanitizeLocationForFirestore(
              data.pickupLocation || booking.pickupLocation,
          );
          const destLoc = sanitizeLocationForFirestore(
              data.destination || booking.destination,
          );

          txn.set(earningRef, {
            driverId: request.auth.uid,
            customerId: booking.userId || data.userId || "",
            bookingId,
            totalFare: fare,
            driverEarnings,
            commissionFee,
            commissionRate,
            pickupLocation: pickupLoc,
            destination: destLoc,
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            paymentMethod: bookingUpdate.paymentMethod,
            paymentType: onlinePaid ? "online" : "cash",
            isPaid: onlinePaid,
            paymentStatus: onlinePaid ? "paid" : "cash_collected",
            tip: tipAmount,
          }, {merge: true});

          driverProfileUpdate.totalEarnings =
            admin.firestore.FieldValue.increment(driverEarnings);
          driverProfileUpdate.completedTrips =
            admin.firestore.FieldValue.increment(1);
          driverProfileUpdate.lastEarningAt =
            admin.firestore.FieldValue.serverTimestamp();
          if (onlinePaid) {
            driverProfileUpdate.onlineEarnings =
              admin.firestore.FieldValue.increment(driverEarnings);
          } else {
            driverProfileUpdate.cashEarnings =
              admin.firestore.FieldValue.increment(driverEarnings);
          }

          bookingUpdate.earningsRecorded = true;
          bookingUpdate.earningsRecordedAt =
            admin.firestore.FieldValue.serverTimestamp();
        }

        if (Object.keys(driverProfileUpdate).length > 0) {
          txn.set(driverRef, driverProfileUpdate, {merge: true});
        }

        if (onlinePaid && booking.driverWalletTransactionRecorded !== true) {
          const previousBalance = toNumber(driver.availableBalance, 0);
          txn.set(walletTxRef, {
            driverId: request.auth.uid,
            driverName: driver.fullName || driver.name || "Driver",
            bookingId,
            type: "ride_earning",
            amount: walletCredit,
            description: `Online ride earning for booking ${bookingId}`,
            paymentMethod: bookingUpdate.paymentMethod || "online",
            previousBalance,
            newBalance: walletCreditedNow ?
              roundMoney(previousBalance + walletCredit) :
              previousBalance,
            timestamp: admin.firestore.Timestamp.now(),
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            status: "completed",
            source: walletCreditedNow ?
              "completeTrip_cloud_function" :
              "driver_app_pre_complete_trip",
          }, {merge: true});

          bookingUpdate.driverWalletTransactionRecorded = true;
          bookingUpdate.driverWalletTransactionId = walletTxRef.id;
        }

        txn.update(bookingRef, bookingUpdate);

        return {
          success: true,
          onlinePaid,
          walletCreditedNow,
          walletCredit,
          driverEarnings,
          commissionFee,
        };
      });

      logger.info("completeTrip settled", {
        bookingId,
        driverId: request.auth.uid,
        ...result,
      });

      return result;
      } catch (error) {
        if (error instanceof HttpsError) throw error;
        logger.error("completeTrip failed", {
          error: error.message,
          stack: error.stack,
          uid: request.auth?.uid,
          bookingId: request.data?.bookingId,
        });
        throw new HttpsError(
            "internal",
            "completeTrip failed: " + (error.message || "unknown"),
        );
      }
    },
);

/**
 * Firestore trigger that runs when a new booking is created
 * Sends push notifications to all online drivers about the new ride
 * Only notifies drivers within pickup radius (configured in riderBookingSettings)
 */
exports.notifyDriversNewBooking = onDocumentCreated(
    {
      document: "bookings/{bookingId}",
      region: "us-central1",
      timeoutSeconds: 120,
    },
    async (event) => {
      try {
        const bookingData = event.data.data();
        const bookingId = event.params.bookingId;

        // Only notify for pending bookings (not scheduled ones)
        if (bookingData.status !== "pending") {
          logger.info(`Skipping notification for non-pending booking ${bookingId}`, {
            status: bookingData.status,
          });
          return null;
        }

        // Get pickup location coordinates
        const pickupLat = bookingData.pickupLatitude;
        const pickupLng = bookingData.pickupLongitude;

        if (!pickupLat || !pickupLng) {
          logger.warn(`No pickup coordinates for booking ${bookingId}, skipping radius check`);
          return null;
        }

        logger.info(`New pending booking created: ${bookingId}`, {
          pickup: bookingData.pickupLocation,
          destination: bookingData.destination,
          fare: bookingData.fare,
          pickupLat: pickupLat,
          pickupLng: pickupLng,
        });

        // 🔥 NEW: Fetch pickup radius setting from Firestore
        let pickupRadiusKm = 3.5; // Default value
        try {
          const settingsDoc = await admin.firestore()
              .collection("riderBookingSettings")
              .doc("RiderSettings")
              .get();
          
          if (settingsDoc.exists) {
            pickupRadiusKm = settingsDoc.data().pickupRadiusKm || 3.5;
            logger.info(`Pickup radius loaded: ${pickupRadiusKm} km`);
          }
        } catch (error) {
          logger.warn("Error fetching pickup radius, using default 3.5km", error);
        }

        // Get all online drivers
        const ridersRef = admin.firestore().collection("riders");
        const onlineDriversSnapshot = await ridersRef
            .where("isOnline", "==", true)
            .where("status", "==", "approved")
            .get();

        if (onlineDriversSnapshot.empty) {
          logger.info("No online drivers found to notify");
          return null;
        }

        logger.info(`Found ${onlineDriversSnapshot.size} online driver(s) to check`);

        // 🔥 NEW: Helper function to calculate distance using Haversine formula
        const calculateDistance = (lat1, lon1, lat2, lon2) => {
          const earthRadiusKm = 6371;
          const dLat = toRadians(lat2 - lat1);
          const dLon = toRadians(lon2 - lon1);
          
          const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
                    Math.cos(toRadians(lat1)) * Math.cos(toRadians(lat2)) *
                    Math.sin(dLon / 2) * Math.sin(dLon / 2);
          
          const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
          return earthRadiusKm * c;
        };

        const toRadians = (degrees) => {
          return degrees * Math.PI / 180;
        };

        // Prepare notification message
        const pickup = bookingData.pickupLocation || "Unknown location";
        const destination = bookingData.destination || "Unknown destination";
        const fare = bookingData.fare || 0;

        const messageBody = `A new order is available! Hurry up and take it before others do!\n` +
          `From: ${pickup}\n` +
          `To: ${destination}\n` +
          `Fare: ₱${fare.toFixed(2)}`;

        // Build list of eligible drivers within radius, sorted by distance (closest first)
        const eligibleDrivers = [];
        let skippedCount = 0;

        logger.info(`[DISPATCH] booking ${bookingId} pickup=(${pickupLat},${pickupLng}) radius=${pickupRadiusKm}km onlineDrivers=${onlineDriversSnapshot.size}`);

        onlineDriversSnapshot.forEach((doc) => {
          const driverData = doc.data();
          const driverId = doc.id;

          // Get location from the correct field structure
          let driverLat = null;
          let driverLng = null;

          if (driverData.location &&
              typeof driverData.location.latitude === 'number' &&
              typeof driverData.location.longitude === 'number') {
            driverLat = driverData.location.latitude;
            driverLng = driverData.location.longitude;
          } else if (typeof driverData.currentLatitude === 'number' &&
                     typeof driverData.currentLongitude === 'number') {
            driverLat = driverData.currentLatitude;
            driverLng = driverData.currentLongitude;
          } else if (typeof driverData.latitude === 'number' &&
                     typeof driverData.longitude === 'number') {
            driverLat = driverData.latitude;
            driverLng = driverData.longitude;
          }

          if (!driverLat || !driverLng) {
            logger.info(`[DISPATCH] driver ${driverId} SKIP: no-location`);
            skippedCount++;
            return;
          }

          // Only match against a driver's ACTUAL current position. If their
          // location is stale (background service throttled/killed while still
          // flagged online), skip them — otherwise we'd dispatch based on where
          // they were minutes ago, not where they are now.
          const locTs = driverData.lastLocationUpdate ||
              (driverData.location && driverData.location.timestamp);
          const locMs = (locTs && locTs.toMillis) ? locTs.toMillis() : 0;
          const ageSec = locMs ? Math.round((Date.now() - locMs) / 1000) : -1;
          if (!locMs || (Date.now() - locMs > 120 * 1000)) {
            logger.info(`[DISPATCH] driver ${driverId} SKIP: stale-location age=${ageSec}s at (${driverLat},${driverLng})`);
            skippedCount++;
            return;
          }

          const distance = calculateDistance(driverLat, driverLng, pickupLat, pickupLng);

          if (distance > pickupRadiusKm) {
            logger.info(`[DISPATCH] driver ${driverId} SKIP: too-far ${distance.toFixed(2)}km > ${pickupRadiusKm}km at (${driverLat},${driverLng}) age=${ageSec}s`);
            skippedCount++;
            return;
          }

          if (!driverData.fcmToken) {
            logger.info(`[DISPATCH] driver ${driverId} SKIP: no-fcm-token (${distance.toFixed(2)}km away)`);
            skippedCount++;
            return;
          }

          logger.info(`[DISPATCH] driver ${driverId} ELIGIBLE ${distance.toFixed(2)}km age=${ageSec}s at (${driverLat},${driverLng})`);
          eligibleDrivers.push({ driverId, fcmToken: driverData.fcmToken, distance });
        });

        // Sort by distance and take top 3 for sequential dispatch
        eligibleDrivers.sort((a, b) => a.distance - b.distance);
        const topDrivers = eligibleDrivers.slice(0, 3);

        logger.info(`[DISPATCH] booking ${bookingId} RESULT eligible=${eligibleDrivers.length} skipped=${skippedCount} → ${topDrivers.map((d) => `${d.driverId}@${d.distance.toFixed(2)}km`).join(', ') || '(NONE — no drivers dispatched, sequentialDrivers NOT set)'}`);

        if (topDrivers.length === 0) {
          logger.info(`No eligible drivers found for booking ${bookingId}`);
          return null;
        }

        const sequentialDriverIds = topDrivers.map((d) => d.driverId);
        const bookingRef = admin.firestore().collection("bookings").doc(bookingId);

        // Store sequential dispatch info on the booking
        await bookingRef.update({
          sequentialDrivers: sequentialDriverIds,
          currentSequentialDriverIndex: 0,
          sequentialDispatchStartedAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        // Helper to build FCM message for a driver
        const buildMessage = (fcmToken, distance) => ({
          token: fcmToken,
          notification: { title: "🚗 New Ride Available!", body: messageBody },
          data: {
            bookingId,
            type: "new_booking",
            pickup: pickup.toString(),
            destination: destination.toString(),
            fare: fare.toString(),
            pickupLatitude: pickupLat.toString(),
            pickupLongitude: pickupLng.toString(),
            destinationLatitude: bookingData.destinationLatitude?.toString() || "",
            destinationLongitude: bookingData.destinationLongitude?.toString() || "",
            distanceToPickup: distance.toFixed(2),
          },
          android: {
            priority: "high",
            notification: { sound: "default", channelId: "booking_channel", defaultVibrateTimings: true },
          },
          apns: {
            headers: { "apns-priority": "10", "apns-push-type": "alert" },
            payload: {
              aps: {
                alert: { title: "🚕 New Ride Request", body: `${pickup} → ${destination} • ₱${fare} • ${distance.toFixed(2)} km away` },
                sound: "default",
                badge: 1,
                "content-available": 1,
              },
            },
          },
        });

        // Send FCM to driver 1 (closest)
        let notifiedCount = 0;
        try {
          await admin.messaging().send(buildMessage(topDrivers[0].fcmToken, topDrivers[0].distance));
          notifiedCount++;
          logger.info(`Sequential dispatch [1/${topDrivers.length}]: notified driver ${topDrivers[0].driverId} (${topDrivers[0].distance.toFixed(2)} km)`);
        } catch (e) {
          logger.error(`Failed to notify driver 1 (${topDrivers[0].driverId})`, e);
        }

        // Advance to driver 2 after 10 seconds
        if (topDrivers.length >= 2) {
          await new Promise((resolve) => setTimeout(resolve, 10000));
          const snap2 = await bookingRef.get();
          if (snap2.exists && snap2.data().status === "pending" && !snap2.data().riderId && snap2.data().currentSequentialDriverIndex === 0) {
            await bookingRef.update({ currentSequentialDriverIndex: 1 });
            try {
              await admin.messaging().send(buildMessage(topDrivers[1].fcmToken, topDrivers[1].distance));
              notifiedCount++;
              logger.info(`Sequential dispatch [2/${topDrivers.length}]: notified driver ${topDrivers[1].driverId} (${topDrivers[1].distance.toFixed(2)} km)`);
            } catch (e) {
              logger.error(`Failed to notify driver 2 (${topDrivers[1].driverId})`, e);
            }

            // Advance to driver 3 after another 10 seconds
            if (topDrivers.length >= 3) {
              await new Promise((resolve) => setTimeout(resolve, 10000));
              const snap3 = await bookingRef.get();
              if (snap3.exists && snap3.data().status === "pending" && !snap3.data().riderId && snap3.data().currentSequentialDriverIndex === 1) {
                await bookingRef.update({ currentSequentialDriverIndex: 2 });
                try {
                  await admin.messaging().send(buildMessage(topDrivers[2].fcmToken, topDrivers[2].distance));
                  notifiedCount++;
                  logger.info(`Sequential dispatch [3/${topDrivers.length}]: notified driver ${topDrivers[2].driverId} (${topDrivers[2].distance.toFixed(2)} km)`);
                } catch (e) {
                  logger.error(`Failed to notify driver 3 (${topDrivers[2].driverId})`, e);
                }
              }
            }
          }
        }

        logger.info(`📊 Sequential dispatch complete for booking ${bookingId}`, {
          totalEligible: eligibleDrivers.length,
          dispatched: notifiedCount,
          skipped: skippedCount,
          pickupRadius: pickupRadiusKm + " km",
        });

        return null;
      } catch (error) {
        logger.error("Error in notifyDriversNewBooking function", error);
        throw error;
      }
    });

/**
 * Scheduled function that runs every minute to check for upcoming bookings
 * Sends notifications 30 minutes before the scheduled ride time
 */
exports.checkScheduledBookings = onSchedule(
    {
      schedule: "every 1 minutes",
      timeZone: "Asia/Manila",
    },
    async (event) => {
      try {
        const now = new Date();
        const thirtyMinutesFromNow = new Date(now.getTime() + 30 * 60 * 1000);

        logger.info("Checking for scheduled bookings", {
          currentTime: now.toISOString(),
          checkingUntil: thirtyMinutesFromNow.toISOString(),
        });

        // Query Firestore for scheduled bookings within the next 30 minutes
        const bookingsRef = admin.firestore().collection("bookings");
        const snapshot = await bookingsRef
            .where("status", "==", "scheduled")
            .where("scheduledDateTime", ">=", now)
            .where("scheduledDateTime", "<=", thirtyMinutesFromNow)
            .where("notificationSent", "==", false)
            .get();

        if (snapshot.empty) {
          logger.info("No scheduled bookings found in the next 30 minutes");
          return null;
        }

        logger.info(`Found ${snapshot.size} scheduled booking(s) to process`);

        // Process each booking
        const promises = [];
        snapshot.forEach((doc) => {
          const booking = doc.data();
          const bookingId = doc.id;

          logger.info(`Processing booking ${bookingId}`, {
            destination: booking.destination,
            scheduledTime: booking.scheduledDateTime,
            userId: booking.userId,
          });

          // Check if user has FCM token
          if (booking.userFcmToken) {
            // Send push notification
            const messageBody = `Your scheduled ride to ` +
              `${booking.destination} is in 30 minutes. ` +
              `We're finding a driver for you.`;

            const message = {
              token: booking.userFcmToken,
              notification: {
                title: "🚗 Your Ride is Coming Up!",
                body: messageBody,
              },
              data: {
                bookingId: bookingId,
                type: "scheduled_reminder",
                destination: booking.destination,
                scheduledTime: booking.scheduledDateTime instanceof Date ?
                  booking.scheduledDateTime.toISOString() :
                  booking.scheduledDateTime.toMillis ?
                  new Date(booking.scheduledDateTime.toMillis())
                      .toISOString() :
                  booking.scheduledDateTime,
              },
              android: {
                priority: "high",
                notification: {
                  sound: "default",
                  channelId: "scheduled_bookings",
                },
              },
              apns: {
                payload: {
                  aps: {
                    sound: "default",
                  },
                },
              },
            };

            promises.push(
                admin.messaging().send(message)
                    .then(() => {
                      const msg = `Notification sent for booking `;
                      logger.info(msg + bookingId);
                    })
                    .catch((error) => {
                      const msg = `Failed to send notification ` +
                        `for booking ${bookingId}`;
                      logger.error(msg, error);
                    }),
            );
          } else {
            logger.warn(`No FCM token found for booking ${bookingId}`);
          }

          // Update booking status to pending
          // (ready for driver assignment)
          promises.push(
              doc.ref.update({
                notificationSent: true,
                status: "pending",
                notificationSentAt:
                  admin.firestore.FieldValue.serverTimestamp(),
              })
                  .then(() => {
                    const msg = `Booking ${bookingId} ` +
                      `updated to pending status`;
                    logger.info(msg);
                  })
                  .catch((error) => {
                    const msg = `Failed to update booking ${bookingId}`;
                    logger.error(msg, error);
                  }),
          );
        });

        // Wait for all operations to complete
        await Promise.all(promises);

        logger.info("Successfully processed all scheduled bookings");
        return null;
      } catch (error) {
        logger.error("Error in checkScheduledBookings function", error);
        throw error;
      }
    });

/**
 * Scheduled function that runs every minute to send
 * "ride is ready" notifications
 * Sends notification when the scheduled time has arrived
 */
exports.notifyRideReady = onSchedule(
    {
      schedule: "every 1 minutes",
      timeZone: "Asia/Manila",
    },
    async (event) => {
      try {
        const now = new Date();
        const fiveMinutesAgo = new Date(now.getTime() - 5 * 60 * 1000);

        logger.info("Checking for rides that are ready now", {
          currentTime: now.toISOString(),
        });

        // Query for bookings where scheduled time has arrived
        const bookingsRef = admin.firestore().collection("bookings");
        const snapshot = await bookingsRef
            .where("status", "==", "pending")
            .where("scheduledDateTime", ">=", fiveMinutesAgo)
            .where("scheduledDateTime", "<=", now)
            .where("rideReadyNotificationSent", "==", false)
            .get();

        if (snapshot.empty) {
          logger.info("No rides ready at this time");
          return null;
        }

        logger.info(`Found ${snapshot.size} ride(s) ready now`);

        // Process each booking
        const promises = [];
        snapshot.forEach((doc) => {
          const booking = doc.data();
          const bookingId = doc.id;

          logger.info(`Notifying ride ready for booking ${bookingId}`, {
            destination: booking.destination,
            scheduledTime: booking.scheduledDateTime,
            userId: booking.userId,
          });

          // Check if user has FCM token
          if (booking.userFcmToken) {
            // Send "ride is ready" notification
            const messageBody = `Your scheduled ride to ` +
              `${booking.destination} is ready! ` +
              `We're finding a driver for you now.`;

            const message = {
              token: booking.userFcmToken,
              notification: {
                title: "🚕 Your Ride is Ready!",
                body: messageBody,
              },
              data: {
                bookingId: bookingId,
                type: "ride_ready",
                destination: booking.destination,
              },
              android: {
                priority: "high",
                notification: {
                  sound: "default",
                  channelId: "scheduled_bookings",
                },
              },
              apns: {
                payload: {
                  aps: {
                    sound: "default",
                  },
                },
              },
            };

            promises.push(
                admin.messaging().send(message)
                    .then(() => {
                      const msg = `Ride ready notification sent for booking `;
                      logger.info(msg + bookingId);
                    })
                    .catch((error) => {
                      const msg = `Failed to send ride ready notification ` +
                        `for booking ${bookingId}`;
                      logger.error(msg, error);
                    }),
            );
          }

          // Mark notification as sent
          promises.push(
              doc.ref.update({
                rideReadyNotificationSent: true,
                rideReadyNotificationSentAt:
                  admin.firestore.FieldValue.serverTimestamp(),
              })
                  .then(() => {
                    const msg = `Booking ${bookingId} ` +
                      `marked as ride ready notification sent`;
                    logger.info(msg);
                  })
                  .catch((error) => {
                    const msg = `Failed to update booking ${bookingId}`;
                    logger.error(msg, error);
                  }),
          );
        });

        // Wait for all operations to complete
        await Promise.all(promises);

        logger.info("Successfully processed all ride ready notifications");
        return null;
      } catch (error) {
        logger.error("Error in notifyRideReady function", error);
        throw error;
      }
    });

/**
 * Scheduled function that runs every minute to send
 * multiple reminder notifications to riders about upcoming scheduled bookings
 * Sends notifications at 35, 15, 5, and 1 minute intervals before ride time
 */
exports.notifyRidersScheduledBookings = onSchedule(
    {
      schedule: "every 1 minutes",
      timeZone: "Asia/Manila",
    },
    async (event) => {
      try {
        const now = new Date();

        // Define notification intervals (in minutes before ride time)
        const intervals = [
          { minutes: 35, type: '35_min_reminder' },
          { minutes: 15, type: '15_min_reminder' },
          { minutes: 5, type: '5_min_reminder' },
          { minutes: 1, type: '1_min_reminder' }
        ];

        logger.info("Checking for rider scheduled booking notifications", {
          currentTime: now.toISOString(),
        });

        const promises = [];

        // Process each notification interval
        for (const interval of intervals) {
          const checkTime = new Date(now.getTime() + interval.minutes * 60 * 1000);

          logger.info(`Checking for ${interval.minutes} minute notifications`, {
            checkTime: checkTime.toISOString(),
            notificationType: interval.type,
          });

          // Query Firestore for scheduled_accepted bookings within this time window
          const bookingsRef = admin.firestore().collection("bookings");
          const snapshot = await bookingsRef
              .where("status", "==", "scheduled_accepted")
              .where("scheduledDateTime", ">=", now)
              .where("scheduledDateTime", "<=", checkTime)
              .where(`${interval.type}Sent`, "==", false)
              .get();

          if (snapshot.empty) {
            logger.info(`No ${interval.minutes} minute notifications needed`);
            continue;
          }

          logger.info(`Found ${snapshot.size} booking(s) for ${interval.minutes} minute notification`);

          // Process each booking for this interval
          snapshot.forEach((doc) => {
            const booking = doc.data();
            const bookingId = doc.id;

            logger.info(`Processing ${interval.minutes} min notification for booking ${bookingId}`, {
              destination: booking.destination,
              scheduledTime: booking.scheduledDateTime,
              riderId: booking.riderId,
            });

            // Check if rider has FCM token
            if (booking.riderFcmToken) {
              // Send push notification to rider
              let messageBody = '';
              let urgency = 'normal';

              switch (interval.minutes) {
                case 35:
                  messageBody = `Your scheduled ride to ${booking.destination} is in 35 minutes. Please prepare for your trip.`;
                  break;
                case 15:
                  messageBody = `Your scheduled ride to ${booking.destination} starts in 15 minutes. Please be ready to pick up the passenger.`;
                  urgency = 'high';
                  break;
                case 5:
                  messageBody = `Your scheduled ride to ${booking.destination} starts in 5 minutes. Get ready to begin your trip!`;
                  urgency = 'high';
                  break;
                case 1:
                  messageBody = `Your scheduled ride to ${booking.destination} starts in 1 minute. Please start your trip now!`;
                  urgency = 'high';
                  break;
              }

              const message = {
                token: booking.riderFcmToken,
                notification: {
                  title: "🚗 Scheduled Ride Reminder",
                  body: messageBody,
                },
                data: {
                  bookingId: bookingId,
                  type: interval.type,
                  destination: booking.destination,
                  pickupLocation: booking.pickupLocation,
                  scheduledTime: booking.scheduledDateTime instanceof Date ?
                    booking.scheduledDateTime.toISOString() :
                    booking.scheduledDateTime.toMillis ?
                    new Date(booking.scheduledDateTime.toMillis())
                        .toISOString() :
                    booking.scheduledDateTime,
                  minutesUntilRide: interval.minutes.toString(),
                },
                android: {
                  priority: urgency === 'high' ? 'high' : 'default',
                  notification: {
                    sound: "default",
                    channelId: "rider_scheduled",
                    priority: urgency === 'high' ? 'high' : 'default',
                  },
                },
                apns: {
                  payload: {
                    aps: {
                      sound: "default",
                      badge: 1,
                    },
                  },
                },
              };

              promises.push(
                  admin.messaging().send(message)
                      .then(() => {
                        const msg = `${interval.minutes} min notification sent for booking `;
                        logger.info(msg + bookingId);
                      })
                      .catch((error) => {
                        const msg = `Failed to send ${interval.minutes} min notification ` +
                          `for booking ${bookingId}`;
                        logger.error(msg, error);
                      }),
              );
            } else {
              logger.warn(`No FCM token found for rider in booking ${bookingId}`);
            }

            // Mark this specific notification as sent
            promises.push(
                doc.ref.update({
                  [`${interval.type}Sent`]: true,
                  [`${interval.type}SentAt`]: admin.firestore.FieldValue.serverTimestamp(),
                })
                    .then(() => {
                      const msg = `Booking ${bookingId} marked as ${interval.type} sent`;
                      logger.info(msg);
                    })
                    .catch((error) => {
                      const msg = `Failed to update ${interval.type} status ` +
                        `for booking ${bookingId}`;
                      logger.error(msg, error);
                    }),
            );
          });
        }

        // Wait for all operations to complete
        await Promise.all(promises);

        logger.info("Successfully processed all rider scheduled booking notifications");
        return null;
      } catch (error) {
        logger.error("Error in notifyRidersScheduledBookings function", error);
        throw error;
      }
    });

/**
 * HTTP function to manually trigger scheduled booking checks (for testing)
 */
exports.testScheduledBookings = onRequest(async (req, res) => {
  try {
    logger.info("Manual trigger of scheduled booking check");

    const now = new Date();
    const thirtyMinutesFromNow = new Date(now.getTime() + 30 * 60 * 1000);

    const bookingsRef = admin.firestore().collection("bookings");
    const snapshot = await bookingsRef
        .where("status", "==", "scheduled")
        .where("scheduledDateTime", ">=", now)
        .where("scheduledDateTime", "<=", thirtyMinutesFromNow)
        .get();

    const bookings = [];
    snapshot.forEach((doc) => {
      bookings.push({
        id: doc.id,
        ...doc.data(),
      });
    });

    res.json({
      success: true,
      message: "Scheduled booking check completed",
      currentTime: now.toISOString(),
      checkingUntil: thirtyMinutesFromNow.toISOString(),
      bookingsFound: bookings.length,
      bookings: bookings,
    });
  } catch (error) {
    logger.error("Error in testScheduledBookings", error);
    res.status(500).json({
      success: false,
      error: error.message,
    });
  }
});

/**
 * Firestore trigger that runs when a booking is updated
 * Sends push notification to user when driver accepts their order
 */
exports.notifyUserOrderAccepted = onDocumentUpdated(
    {
      document: "bookings/{bookingId}",
      region: "us-central1",
    },
    async (event) => {
      try {
        const beforeData = event.data.before.data();
        const afterData = event.data.after.data();
        const bookingId = event.params.bookingId;

        // Check if this is a driver acceptance update
        const wasNotAccepted = !beforeData.riderId || !beforeData.acceptedAt;
        const isNowAccepted = afterData.riderId && afterData.acceptedAt;

        if (!wasNotAccepted || !isNowAccepted) {
          // Not a driver acceptance event, skip
          return null;
        }

        logger.info(`Driver accepted booking ${bookingId}`, {
          riderId: afterData.riderId,
          riderName: afterData.riderName,
          userId: afterData.userId,
        });

        // Check if user has FCM token
        if (!afterData.userFcmToken) {
          logger.warn(`No FCM token found for user in booking ${bookingId}`);
          return null;
        }

        // Prepare notification message
        const riderName = afterData.riderName || "A driver";
        const carInfo = afterData.riderCarModel && afterData.riderPlateNumber
          ? `${afterData.riderCarModel} (${afterData.riderPlateNumber})`
          : afterData.riderCarModel || "Vehicle";

        const messageBody = `${riderName} has accepted your ride! ` +
          `They're driving a ${carInfo}. ` +
          `Get ready for pickup!`;

        const message = {
          token: afterData.userFcmToken,
          notification: {
            title: "🎉 Your Order Has Been Accepted!",
            body: messageBody,
          },
          data: {
            bookingId: bookingId,
            type: "order_accepted",
            riderId: afterData.riderId || "",
            riderName: riderName,
            riderCarModel: afterData.riderCarModel || "",
            riderPlateNumber: afterData.riderPlateNumber || "",
            riderRating: (afterData.riderRating || 0).toString(),
            pickupLocation: afterData.pickupLocation || "",
            destination: afterData.destination || "",
          },
          android: {
            priority: "high",
            notification: {
              sound: "default",
              channelId: "booking_updates",
              defaultVibrateTimings: true,
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
        };

        await admin.messaging().send(message);

        logger.info(`Order accepted notification sent to user for booking ${bookingId}`);
        return null;
      } catch (error) {
        logger.error("Error in notifyUserOrderAccepted function", error);
        // Don't throw - we don't want to break the booking flow
        return null;
      }
    });

/**
 * Firestore trigger that runs when a booking status changes to "picked_up"
 * Sends push notifications to the user when driver picks them up
 */
exports.notifyUserPickedUp = onDocumentUpdated(
    {
      document: "bookings/{bookingId}",
      region: "us-central1",
    },
    async (event) => {
      try {
        const beforeData = event.data.before.data();
        const afterData = event.data.after.data();
        const bookingId = event.params.bookingId;

        // Check if status changed to "picked_up"
        const wasNotPickedUp = beforeData.status !== "picked_up";
        const isNowPickedUp = afterData.status === "picked_up";

        if (!wasNotPickedUp || !isNowPickedUp) {
          // Not a picked_up event, skip
          return null;
        }

        logger.info(`Driver picked up passenger for booking ${bookingId}`, {
          riderId: afterData.riderId,
          riderName: afterData.riderName,
          userId: afterData.userId,
        });

        // Check if user has FCM token
        if (!afterData.userFcmToken) {
          logger.warn(`No FCM token found for user in booking ${bookingId}`);
          return null;
        }

        // Prepare notification message
        const riderName = afterData.riderName || "Your driver";

        // Use stop address if booking has a stop, otherwise use final destination
        const hasStop = afterData.stopDestination ||
          (Array.isArray(afterData.stopAddresses) && afterData.stopAddresses.length > 0);
        const nextDestination = hasStop
          ? (afterData.stopDestination || afterData.stopAddresses[0] || "your next stop")
          : (afterData.destination || "your destination");

        const messageBody = `${riderName} has picked you up! ` +
          `Now heading to ${nextDestination}. ` +
          `Have a safe trip! 🚗`;

        const message = {
          token: afterData.userFcmToken,
          notification: {
            title: "🎯 You've Been Picked Up!",
            body: messageBody,
          },
          data: {
            bookingId: bookingId,
            type: "picked_up",
            riderId: afterData.riderId || "",
            riderName: riderName,
            destination: nextDestination,
            status: "picked_up",
          },
          android: {
            priority: "high",
            notification: {
              sound: "default",
              channelId: "booking_updates",
              defaultVibrateTimings: true,
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
        };

        await admin.messaging().send(message);

        logger.info(`Picked up notification sent to user for booking ${bookingId}`);
        return null;
      } catch (error) {
        logger.error("Error in notifyUserPickedUp function", error);
        // Don't throw - we don't want to break the booking flow
        return null;
      }
    });

/**
 * Firestore trigger that runs when a booking is updated to completed status
 * Sends push notifications to the user when driver marks ride as completed
 * Also sends a detailed email invoice via EmailJS
 */
exports.notifyUserRideCompleted = onDocumentUpdated(
    {
      document: "bookings/{bookingId}",
      region: "us-central1",
    },
    async (event) => {
      try {
        const beforeData = event.data.before.data();
        const afterData = event.data.after.data();
        const bookingId = event.params.bookingId;

        // Check if this is a status change to completed
        const wasNotCompleted = beforeData.status !== "completed";
        const isNowCompleted = afterData.status === "completed";

        if (!wasNotCompleted || !isNowCompleted) {
          // Not a completion event, skip
          return null;
        }

        logger.info(`Ride completed for booking ${bookingId}`, {
          riderId: afterData.riderId,
          riderName: afterData.riderName,
          userId: afterData.userId,
          fare: afterData.fare,
        });

        // Get user data to retrieve email
        let userEmail = null;
        let userName = "Customer";
        try {
          const userDoc = await admin.firestore().collection("users").doc(afterData.userId).get();
          if (userDoc.exists) {
            const userData = userDoc.data();
            userEmail = userData.email;
            userName = userData.fullName || userData.name || "Customer";
          }
        } catch (error) {
          logger.warn(`Could not fetch user data for ${afterData.userId}:`, error);
        }

        // Send Email Invoice via SendGrid
        if (userEmail) {
          try {
            // Format dates
            const pickupTime = afterData.acceptedAt ? 
              new Date(afterData.acceptedAt.toDate()).toLocaleString("en-PH", {
                year: "numeric",
                month: "2-digit",
                day: "2-digit",
                hour: "2-digit",
                minute: "2-digit",
                hour12: true
              }) : "N/A";

            const destinationTime = afterData.completedAt ? 
              new Date(afterData.completedAt.toDate()).toLocaleString("en-PH", {
                year: "numeric",
                month: "2-digit",
                day: "2-digit",
                hour: "2-digit",
                minute: "2-digit",
                hour12: true
              }) : "N/A";

            // Calculate fare breakdown - get from fareBreakdown object
            const bookingFee = 10.00; // Fixed booking fee
            const fareBreakdownData = afterData.fareBreakdown || {};
            
            // Get values from fareBreakdown (note: field names are distanceCharge and timeCharge, not plural)
            const baseFare = fareBreakdownData.baseFare || 50.00;
            const distanceCharges = fareBreakdownData.distanceCharge || 0;
            const timeCharges = fareBreakdownData.timeCharge || 0;
            const distanceKm = fareBreakdownData.distanceKm || 0;
            const estimatedTimeMinutes = fareBreakdownData.estimatedTimeMinutes || 0;
            const tip = afterData.tip || 0;
            const totalFare = afterData.fare || 0;

            // Log for debugging
            logger.info("Fare Breakdown Data", {
              totalFare: totalFare,
              baseFare: baseFare,
              distanceCharges: distanceCharges,
              timeCharges: timeCharges,
              bookingFee: bookingFee,
              tip: tip,
              fareBreakdownExists: !!afterData.fareBreakdown
            });

            const driverName = afterData.riderName || "Driver";
            const driverId = `#${afterData.riderId?.substring(0, 8) || "XXXXXXXX"}`;
            const driverRating = afterData.riderRating ? `${afterData.riderRating.toFixed(1)}` : "5.0";
            const vehicleReg = afterData.riderPlateNumber || "N/A";
            const paymentMethod = afterData.paymentMethod || "Cash";
            
            // Get driver image - check both possible field names
            const driverImageUrl = afterData.riderProfileImage || afterData.riderImage || 
              "https://ui-avatars.com/api/?name=" + encodeURIComponent(driverName) + 
              "&size=200&background=22c55e&color=fff&bold=true";

            // Generate Google Static Maps URL for route visualization
            let mapImageUrl = "https://via.placeholder.com/600x300/f3f4f6/6b7280?text=Map+Not+Available";
            
            // Check for coordinates - support both GeoPoint and separate lat/lng fields
            const hasGeoPoints = afterData.pickupLatLng && afterData.destinationLatLng;
            const hasLatLng = afterData.pickupLatitude && afterData.pickupLongitude && 
                             afterData.destinationLatitude && afterData.destinationLongitude;
            
            if (hasGeoPoints || hasLatLng) {
              try {
                let pickupLat, pickupLng, destLat, destLng;
                
                if (hasGeoPoints) {
                  pickupLat = afterData.pickupLatLng.latitude;
                  pickupLng = afterData.pickupLatLng.longitude;
                  destLat = afterData.destinationLatLng.latitude;
                  destLng = afterData.destinationLatLng.longitude;
                } else {
                  pickupLat = afterData.pickupLatitude;
                  pickupLng = afterData.pickupLongitude;
                  destLat = afterData.destinationLatitude;
                  destLng = afterData.destinationLongitude;
                }
                
                // Call backend API with retry logic (handles Render free tier sleep)
                logger.info("Fetching static map from backend", {
                  pickup: {lat: pickupLat, lng: pickupLng},
                  destination: {lat: destLat, lng: destLng},
                });

                const mapResponse = await callBackendWithRetry("/api/static-maps", {
                  pickup_lat: pickupLat,
                  pickup_lng: pickupLng,
                  dest_lat: destLat,
                  dest_lng: destLng,
                  size: "600x300",
                  scale: "2",
                  return: "url", // Get URL, not redirect
                });

                if (mapResponse.success && mapResponse.url) {
                  mapImageUrl = mapResponse.url;
                  logger.info("Static map URL generated successfully", {
                    url: mapImageUrl.substring(0, 100) + "...",
                  });
                }
              } catch (error) {
                logger.error("Failed to generate static map - using placeholder", {
                  error: error.message,
                  pickup: hasGeoPoints ? "GeoPoint" : "LatLng",
                });
                // Keep placeholder mapImageUrl
              }
            }

            // Log for debugging
            logger.info("Email Invoice URLs Generated", {
              mapUrl: mapImageUrl,
              driverImageUrl: driverImageUrl,
              hasCoordinates: hasGeoPoints || hasLatLng
            });

            // Create HTML email template
            const htmlEmail = `
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Xicar - Ride Receipt</title>
</head>
<body style="margin: 0; padding: 0; font-family: 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif; background-color: #f5f5f5;">
  <div style="max-width: 650px; margin: 20px auto; background: white; border-radius: 8px; overflow: hidden; box-shadow: 0 2px 10px rgba(0,0,0,0.1);">
    
    <!-- Professional Header -->
    <div style="background: linear-gradient(135deg, #1e40af 0%, #3b82f6 100%); padding: 40px 40px 30px 40px; border-bottom: 4px solid #1e3a8a;">
      <table style="width: 100%; border-collapse: collapse;">
        <tr>
          <td style="vertical-align: top;">
            <h1 style="color: white; margin: 0 0 5px 0; font-size: 32px; font-weight: 700; letter-spacing: 1px;">XICAR</h1>
            <p style="color: rgba(255,255,255,0.9); margin: 0; font-size: 13px; font-weight: 500;">Your Trusted Ride Partner</p>
          </td>
          <td style="text-align: right; vertical-align: top;">
            <p style="color: white; margin: 0 0 3px 0; font-size: 12px; text-transform: uppercase; letter-spacing: 1px; font-weight: 600;">Invoice</p>
            <p style="color: rgba(255,255,255,0.85); margin: 0; font-size: 11px; font-family: 'Courier New', monospace;">#{${bookingId.substring(0, 10)}}</p>
          </td>
        </tr>
      </table>
    </div>

    <!-- Invoice Status Bar -->
    <div style="background: #10b981; padding: 18px 40px; text-align: center;">
      <p style="color: white; margin: 0; font-size: 15px; font-weight: 600; letter-spacing: 0.5px;">
        ✓ RIDE COMPLETED SUCCESSFULLY
      </p>
    </div>
    
    <!-- Customer Info -->
    <div style="padding: 30px 40px 20px 40px; background: #fafafa; border-bottom: 1px solid #e5e7eb;">
      <p style="color: #6b7280; margin: 0 0 5px 0; font-size: 11px; text-transform: uppercase; letter-spacing: 0.5px; font-weight: 600;">Billed To</p>
      <h2 style="color: #1f2937; font-size: 20px; margin: 0; font-weight: 700;">${userName}</h2>
    </div>
    
    <!-- Trip Details Card -->
    <div style="padding: 30px 40px; background: white;">
      <h3 style="color: #1f2937; font-size: 16px; margin: 0 0 20px 0; font-weight: 700; text-transform: uppercase; letter-spacing: 0.5px; border-bottom: 2px solid #e5e7eb; padding-bottom: 10px;">
        📍 Trip Information
      </h3>
      
      <div style="background: #fafafa; border-radius: 8px; padding: 20px; margin-bottom: 15px; border-left: 3px solid #3b82f6;">
        <table style="width: 100%; border-collapse: collapse;">
          <tr>
            <td style="padding: 8px 0; vertical-align: top; width: 30%;">
              <p style="color: #6b7280; margin: 0; font-size: 12px; text-transform: uppercase; font-weight: 600;">Pickup</p>
            </td>
            <td style="padding: 8px 0; vertical-align: top;">
              <p style="color: #1f2937; font-size: 14px; font-weight: 500; margin: 0 0 4px 0; line-height: 1.5;">${afterData.pickupLocation || "N/A"}</p>
              <p style="color: #6b7280; margin: 0; font-size: 12px;">� ${pickupTime}</p>
            </td>
          </tr>
        </table>
      </div>
      
      <div style="background: #fafafa; border-radius: 8px; padding: 20px; border-left: 3px solid #10b981;">
        <table style="width: 100%; border-collapse: collapse;">
          <tr>
            <td style="padding: 8px 0; vertical-align: top; width: 30%;">
              <p style="color: #6b7280; margin: 0; font-size: 12px; text-transform: uppercase; font-weight: 600;">Drop-off</p>
            </td>
            <td style="padding: 8px 0; vertical-align: top;">
              <p style="color: #1f2937; font-size: 14px; font-weight: 500; margin: 0 0 4px 0; line-height: 1.5;">${afterData.destination || "N/A"}</p>
              <p style="color: #6b7280; margin: 0; font-size: 12px;">🕐 ${destinationTime}</p>
            </td>
          </tr>
        </table>
      </div>
    </div>

    <!-- Driver Information Card -->
    <div style="padding: 0 40px 30px 40px; background: white;">
      <h3 style="color: #1f2937; font-size: 16px; margin: 0 0 20px 0; font-weight: 700; text-transform: uppercase; letter-spacing: 0.5px; border-bottom: 2px solid #e5e7eb; padding-bottom: 10px;">
        👤 Driver Details
      </h3>
      
      <div style="background: linear-gradient(135deg, #f0f9ff 0%, #e0f2fe 100%); border-radius: 8px; padding: 25px; border: 1px solid #bae6fd;">
        <table style="width: 100%; border-collapse: collapse;">
          <tr>
            <td style="width: 100px; vertical-align: middle; padding-right: 20px;">
              <img src="${driverImageUrl}" 
                   alt="${driverName}" 
                   style="width: 90px; height: 90px; border-radius: 50%; border: 3px solid #3b82f6; box-shadow: 0 4px 8px rgba(59, 130, 246, 0.3); display: block; object-fit: cover;">
            </td>
            <td style="vertical-align: middle;">
              <p style="margin: 0 0 8px 0; color: #1f2937; font-size: 20px; font-weight: 700;">${driverName}</p>
              <p style="margin: 0 0 6px 0;">
                <span style="background: #fbbf24; color: #78350f; padding: 5px 10px; border-radius: 12px; display: inline-block; font-weight: 700; font-size: 13px;">
                  ⭐ ${driverRating}
                </span>
              </p>
              <p style="margin: 0; color: #475569; font-size: 13px; line-height: 1.6;">
                <span style="font-weight: 600;">Driver ID:</span> ${driverId.substring(0, 12)}<br>
                <span style="font-weight: 600;">Vehicle:</span> ${vehicleReg}
              </p>
            </td>
          </tr>
        </table>
      </div>
    </div>
    <!-- Bill Details -->
    <div style="padding: 30px 40px; background: #fafafa;">
      <h3 style="color: #1f2937; font-size: 16px; margin: 0 0 20px 0; font-weight: 700; text-transform: uppercase; letter-spacing: 0.5px; border-bottom: 2px solid #e5e7eb; padding-bottom: 10px;">
        💳 Invoice Summary
      </h3>
      
      <div style="background: white; border-radius: 8px; padding: 25px; border: 1px solid #e5e7eb;">
        <table style="width: 100%; border-collapse: collapse; font-size: 14px;">
          <tr>
            <td style="padding: 12px 0; color: #6b7280; border-bottom: 1px solid #f3f4f6;">Base Fare</td>
            <td style="text-align: right; color: #1f2937; font-weight: 600; border-bottom: 1px solid #f3f4f6;">₱${baseFare.toFixed(2)}</td>
          </tr>
          <tr>
            <td style="padding: 12px 0; color: #6b7280; border-bottom: 1px solid #f3f4f6;">Distance (${distanceKm > 0 ? Number(distanceKm).toFixed(1) + ' km' : ''})</td>
            <td style="text-align: right; color: #1f2937; font-weight: 600; border-bottom: 1px solid #f3f4f6;">₱${distanceCharges.toFixed(2)}</td>
          </tr>
          <tr>
            <td style="padding: 12px 0; color: #6b7280; border-bottom: 1px solid #f3f4f6;">Time (${estimatedTimeMinutes > 0 ? Math.round(estimatedTimeMinutes) + ' min' : ''})</td>
            <td style="text-align: right; color: #1f2937; font-weight: 600; border-bottom: 1px solid #f3f4f6;">₱${timeCharges.toFixed(2)}</td>
          </tr>
          <tr>
            <td style="padding: 12px 0; color: #6b7280; border-bottom: 1px solid #f3f4f6;">Booking Fee</td>
            <td style="text-align: right; color: #1f2937; font-weight: 600; border-bottom: 1px solid #f3f4f6;">₱${bookingFee.toFixed(2)}</td>
          </tr>
          <tr>
            <td style="padding: 12px 0; color: #6b7280; border-bottom: 2px solid #e5e7eb;">Tip</td>
            <td style="text-align: right; color: #1f2937; font-weight: 600; border-bottom: 2px solid #e5e7eb;">₱${tip.toFixed(2)}</td>
          </tr>
          <tr>
            <td style="padding: 18px 0 8px 0; color: #1f2937; font-weight: 700; font-size: 16px; text-transform: uppercase;">Total Amount</td>
            <td style="text-align: right; padding: 18px 0 8px 0; color: #1f2937; font-weight: 700; font-size: 20px;">₱${totalFare.toFixed(2)}</td>
          </tr>
        </table>
      </div>
      
      <!-- Payment Method -->
      <div style="margin-top: 20px; padding: 18px 25px; background: linear-gradient(135deg, #dbeafe 0%, #bfdbfe 100%); border-radius: 8px; border: 1px solid #93c5fd;">
        <table style="width: 100%;">
          <tr>
            <td style="color: #1e40af; font-size: 14px; font-weight: 700;">
              <span style="font-size: 16px;">💰</span> Payment Method: ${paymentMethod}
            </td>
            <td style="text-align: right; color: #1e40af; font-weight: 700; font-size: 16px;">₱${totalFare.toFixed(2)}</td>
          </tr>
        </table>
        <p style="margin: 8px 0 0 0; color: #1e40af; font-size: 12px; font-weight: 500;">
          ✓ Payment Received
        </p>
      </div>
    </div>
    
    <!-- Thank You Message -->
    <div style="padding: 35px 40px; background: white; text-align: center; border-top: 1px solid #e5e7eb;">
      <h3 style="color: #1f2937; font-size: 22px; margin: 0 0 10px 0; font-weight: 700;">Thank You for Choosing Xicar!</h3>
      <p style="color: #6b7280; font-size: 14px; line-height: 1.6; margin: 0;">We appreciate your business and hope you had a pleasant journey.</p>
    </div>
    
    <!-- Footer -->
    <div style="padding: 30px 40px; background: #1f2937; text-align: center;">
      <p style="color: #9ca3af; font-size: 12px; margin: 0 0 6px 0;">
        <strong style="color: #d1d5db;">Booking ID:</strong> ${bookingId}
      </p>
      <p style="color: #6b7280; font-size: 11px; margin: 6px 0;">© 2025 Xicar. All rights reserved.</p>
      <p style="color: #4b5563; font-size: 10px; margin: 12px 0 0 0; font-style: italic;">
        This is an automated receipt. For support, please contact us through the app.
      </p>
    </div>  </div>
</body>
</html>
            `;

            // SendGrid email message
            const msg = {
              to: userEmail,
              from: {
                email: FROM_EMAIL,
                name: 'Xicar - Your Trusted Ride'
              },
              replyTo: REPLY_TO_EMAIL,
              subject: `🧾 Xicar Ride Receipt - Invoice #${bookingId.substring(0, 10)}`,
              html: htmlEmail,
              text: `
╔════════════════════════════════════════╗
║            XICAR RECEIPT               ║
║      Your Trusted Ride Partner         ║
╚════════════════════════════════════════╝

INVOICE #${bookingId.substring(0, 10)}
Status: ✓ RIDE COMPLETED

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

BILLED TO: ${userName}

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

TRIP INFORMATION:

📍 Pickup Location:
   ${afterData.pickupLocation || "N/A"}
   Time: ${pickupTime}

📍 Drop-off Location:
   ${afterData.destination || "N/A"}
   Time: ${destinationTime}

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

DRIVER DETAILS:

Name: ${driverName}
Rating: ⭐ ${driverRating}
Driver ID: ${driverId.substring(0, 12)}
Vehicle: ${vehicleReg}

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

INVOICE SUMMARY:

Base Fare              ₱${baseFare.toFixed(2)}
Distance (${distanceKm > 0 ? Number(distanceKm).toFixed(1) + ' km' : ''})       ₱${distanceCharges.toFixed(2)}
Time (${estimatedTimeMinutes > 0 ? Math.round(estimatedTimeMinutes) + ' min' : ''})           ₱${timeCharges.toFixed(2)}
Booking Fee            ₱${bookingFee.toFixed(2)}
Tip                    ₱${tip.toFixed(2)}
                       ─────────
TOTAL AMOUNT           ₱${totalFare.toFixed(2)}

Payment Method: ${paymentMethod}
Status: ✓ Payment Received

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Thank You for Choosing Xicar!
We appreciate your business.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Booking ID: ${bookingId}
© 2025 Xicar. All rights reserved.

This is an automated receipt.
For support, contact us through the app.
              `
            };

            logger.info("Sending email via SendGrid to:", userEmail);

            // Send email using SendGrid
            await sgMail.send(msg);

            logger.info(`✅ Email sent successfully to ${userEmail} via SendGrid`);
          } catch (emailError) {
            logger.error("❌ Error sending email:", emailError);
            // Continue even if email fails - don't break the flow
          }
        } else {
          logger.warn(`No email found for user ${afterData.userId}`);
        }

        // Send push notification
        if (!afterData.userFcmToken) {
          logger.warn(`No FCM token found for user in booking ${bookingId}`);
          return null;
        }

        // Prepare notification message
        const riderName = afterData.riderName || "Your driver";
        const fare = afterData.fare || 0;
        const pickupLocation = afterData.pickupLocation || "your location";
        const destination = afterData.destination || "your destination";

        const messageBody = `${riderName} has marked your ride as completed. ` +
          `Total fare: ₱${fare.toFixed(2)}. ` +
          `Thank you for riding with Xicar!`;

        const message = {
          token: afterData.userFcmToken,
          notification: {
            title: "✅ Ride Completed!",
            body: messageBody,
          },
          data: {
            bookingId: bookingId,
            type: "ride_completed",
            riderId: afterData.riderId || "",
            riderName: riderName,
            fare: fare.toString(),
            pickupLocation: pickupLocation,
            destination: destination,
            completedAt: afterData.completedAt ? afterData.completedAt.toDate().toISOString() : new Date().toISOString(),
          },
          android: {
            priority: "high",
            notification: {
              sound: "default",
              channelId: "booking_updates",
              defaultVibrateTimings: true,
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
        };

        await admin.messaging().send(message);

        logger.info(`Ride completion notification sent to user for booking ${bookingId}`);
        return null;
      } catch (error) {
        logger.error("Error in notifyUserRideCompleted function", error);
        // Don't throw - we don't want to break the booking flow
        return null;
      }
    });

/**
 * HTTP function to send a test notification to a specific FCM token
 * Used for testing notification functionality
 */
exports.sendTestNotification = onRequest(
  {
    region: "us-central1",
    cors: true,
  },
  async (req, res) => {
    try {
      const { fcmToken, title = "Test Notification", body = "This is a test notification from Xicar" } = req.body;

      if (!fcmToken) {
        return res.status(400).json({
          success: false,
          error: "FCM token is required",
        });
      }

      logger.info("Sending test notification", { fcmToken: fcmToken.substring(0, 20) + "..." });

      const message = {
        token: fcmToken,
        notification: {
          title: title,
          body: body,
        },
        data: {
          type: "test_notification",
          timestamp: new Date().toISOString(),
        },
        android: {
          priority: "high",
          notification: {
            sound: "default",
            channelId: "test_channel",
          },
        },
        apns: {
          payload: {
            aps: {
              sound: "default",
              badge: 1,
            },
          },
        },
      };

      const response = await admin.messaging().send(message);

      logger.info("Test notification sent successfully", { messageId: response });

      res.json({
        success: true,
        message: "Test notification sent successfully",
        messageId: response,
      });
    } catch (error) {
      logger.error("Error sending test notification", error);
      res.status(500).json({
        success: false,
        error: error.message,
      });
    }
  }
);

/**
 * Cloud Function: Send push notification when AI/Agent replies in live chat
 * Triggers on liveChat document update
 */
exports.notifyUserOnChatReply = onDocumentUpdated(
    {
      document: "liveChat/{chatId}",
      region: "us-central1",
    },
    async (event) => {
      try {
        const beforeData = event.data.before.data();
        const afterData = event.data.after.data();
        const chatId = event.params.chatId;
        const userId = afterData.userId; // Get userId from chat document

        // Check if there's a new message
        const beforeMessages = beforeData.messages || [];
        const afterMessages = afterData.messages || [];

        if (afterMessages.length <= beforeMessages.length) {
          return null; // No new message
        }

        // Get the latest message
        const latestMessage = afterMessages[afterMessages.length - 1];

        // Only notify if the latest message is from AI/agent (not user)
        if (latestMessage.isUser === true) {
          return null;
        }

        logger.info(`New AI/Agent message for user ${userId} in chat ${chatId}`, {
          messageText: latestMessage.text.substring(0, 50),
        });

        // Get user's FCM token
        const userDoc = await admin.firestore()
            .collection("users")
            .doc(userId)
            .get();

        if (!userDoc.exists) {
          logger.warn(`User ${userId} not found`);
          return null;
        }

        const userData = userDoc.data();
        const fcmToken = userData.fcmToken;

        if (!fcmToken) {
          logger.info(`No FCM token for user ${userId}`);
          return null;
        }

        // Determine if it's AI or Agent
        const isAgentMode = afterData.agentRequested || false;
        const senderName = isAgentMode ? "XICAR Support Agent" : "XICAR AI Assistant";

        // Truncate message for notification
        const messagePreview = latestMessage.text.length > 100 
            ? latestMessage.text.substring(0, 100) + "..." 
            : latestMessage.text;

        // Send push notification
        const message = {
          token: fcmToken,
          notification: {
            title: senderName,
            body: messagePreview,
          },
          data: {
            type: "chat_reply",
            userId: userId,
            chatId: chatId,
            isAgentMode: isAgentMode.toString(),
            timestamp: new Date().toISOString(),
          },
          android: {
            priority: "high",
            notification: {
              sound: "default",
              channelId: "chat_channel",
              color: "#2196F3",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
        };

        const response = await admin.messaging().send(message);

        logger.info(`Chat notification sent to user ${userId}`, {
          messageId: response,
          senderName: senderName,
        });

        return null;
      } catch (error) {
        logger.error("Error sending chat notification", error);
        return null;
      }
    }
);

/**
 * Cloud Function: Notify all online admins when a user requests agent support
 * Triggers when agentRequested changes from false to true
 */
exports.notifyAdminsAgentRequested = onDocumentUpdated(
    {
      document: "liveChat/{chatId}",
      region: "us-central1",
    },
    async (event) => {
      try {
        const beforeData = event.data.before.data();
        const afterData = event.data.after.data();
        const chatId = event.params.chatId;

        // Check if agentRequested changed from false to true
        const wasNotRequested = !beforeData.agentRequested;
        const isNowRequested = afterData.agentRequested === true;

        if (!wasNotRequested || !isNowRequested) {
          return null; // Not an agent request event
        }

        logger.info(`Agent requested for chat ${chatId}`, {
          userName: afterData.userName,
          userEmail: afterData.userEmail,
        });

        // Get all admins from the Admin collection
        const adminsSnapshot = await admin.firestore()
            .collection("Admin")
            .get();

        if (adminsSnapshot.empty) {
          logger.warn("No admins found in Admin collection");
          return null;
        }

        logger.info(`Found ${adminsSnapshot.size} admin(s) to notify`);

        const userName = afterData.userName || "A customer";
        const userEmail = afterData.userEmail || "Unknown email";
        const messagePreview = afterData.messages && afterData.messages.length > 0
            ? afterData.messages[afterData.messages.length - 1].text
            : "No message";

        // Send notification to all admins
        const promises = [];
        adminsSnapshot.forEach((doc) => {
          const adminData = doc.data();
          const fcmToken = adminData.fcmToken;

          if (fcmToken) {
            const message = {
              token: fcmToken,
              notification: {
                title: "🆘 Agent Support Requested",
                body: `${userName} (${userEmail}) needs help: ${messagePreview.substring(0, 80)}...`,
              },
              data: {
                type: "agent_requested",
                chatId: chatId,
                userId: afterData.userId,
                userName: userName,
                userEmail: userEmail,
                timestamp: new Date().toISOString(),
              },
              android: {
                priority: "high",
                notification: {
                  sound: "default",
                  channelId: "admin_alerts",
                  color: "#FF5722",
                  defaultVibrateTimings: true,
                },
              },
              apns: {
                payload: {
                  aps: {
                    sound: "default",
                    badge: 1,
                  },
                },
              },
            };

            promises.push(
                admin.messaging().send(message)
                    .then(() => {
                      logger.info(`Agent request notification sent to admin ${doc.id}`);
                    })
                    .catch((error) => {
                      logger.error(`Failed to send notification to admin ${doc.id}`, error);
                    })
            );
          } else {
            logger.info(`No FCM token for admin ${doc.id}`);
          }
        });

        await Promise.all(promises);

        logger.info(`Agent request notifications sent for chat ${chatId}`);
        return null;
      } catch (error) {
        logger.error("Error in notifyAdminsAgentRequested function", error);
        return null;
      }
    }
);

/**
 * Firestore trigger that runs when a booking's tipAmount is updated
 * Sends push notification to the driver about the tip
 */
exports.notifyDriverTipAdded = onDocumentUpdated(
    {
      document: "bookings/{bookingId}",
      region: "us-central1",
    },
    async (event) => {
      try {
        const beforeData = event.data.before.data();
        const afterData = event.data.after.data();
        const bookingId = event.params.bookingId;

        // Check if tipAmount was added or changed
        const beforeTip = beforeData.tipAmount || 0;
        const afterTip = afterData.tipAmount || 0;

        // Only proceed if tip was added or changed AND is greater than 0
        if (beforeTip === afterTip || afterTip <= 0) {
          return null;
        }

        // Get driver FCM token
        const driverFcmToken = afterData.riderFcmToken;
        const driverId = afterData.riderId;
        const customerName = afterData.userName || "Customer";

        if (!driverFcmToken || !driverId) {
          logger.warn(`No FCM token or driver ID found for booking ${bookingId}`);
          return null;
        }

        logger.info(`Tip ${beforeTip > 0 ? 'updated' : 'added'} for booking ${bookingId}`, {
          driverId: driverId,
          previousTip: beforeTip,
          newTip: afterTip,
        });

        // Format tip message
        const tipMessage = beforeTip > 0 
          ? `${customerName} updated the tip from ₱${beforeTip.toFixed(2)} to ₱${afterTip.toFixed(2)}!`
          : `${customerName} added a ₱${afterTip.toFixed(2)} tip!`;

        // Send FCM notification to driver
        const message = {
          token: driverFcmToken,
          notification: {
            title: "💰 Tip Received!",
            body: tipMessage,
          },
          data: {
            type: "tip_added",
            bookingId: bookingId,
            tipAmount: afterTip.toString(),
            previousTip: beforeTip.toString(),
            timestamp: new Date().toISOString(),
          },
          android: {
            priority: "high",
            notification: {
              sound: "default",
              channelId: "booking_channel",
              color: "#FF9800",
              icon: "ic_stat_notification",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
                alert: {
                  title: "💰 Tip Received!",
                  body: tipMessage,
                },
              },
            },
            headers: {
              "apns-priority": "10",
            },
          },
        };

        await admin.messaging().send(message);

        logger.info(`Tip notification sent to driver for booking ${bookingId}`, {
          tipAmount: afterTip,
          driverId: driverId.substring(0, 10),
        });

        return null;
      } catch (error) {
        logger.error("Error in notifyDriverTipAdded function", error);
        return null;
      }
    });

/**
 * HTTP endpoint to send push notifications from admin panel
 * Supports sending to all users, all riders, or specific topics
 * Can be used for app update reminders, announcements, promotions, etc.
 */
exports.sendAdminPushNotification = onRequest(
    {
      region: "us-central1",
      cors: true,
    },
    async (req, res) => {
      // Only allow POST requests
      if (req.method !== "POST") {
        res.status(405).json({ error: "Method not allowed" });
        return;
      }

      try {
        const {
          title,
          body,
          targetAudience, // 'all_users', 'all_riders', 'bookers_only', 'specific_users'
          specificUserIds, // Array of user IDs if targetAudience is 'specific_users'
          excludedUserIds, // Array of user IDs, emails, or phone numbers to exclude/exempt
          data, // Additional data payload
          imageUrl, // Optional image URL
          notificationType, // 'update_reminder', 'promotion', 'announcement', 'maintenance', 'general'
        } = req.body;

        // Validate required fields
        if (!title || !body) {
          res.status(400).json({ 
            error: "Missing required fields", 
            details: "title and body are required" 
          });
          return;
        }

        if (!targetAudience) {
          res.status(400).json({ 
            error: "Missing required field", 
            details: "targetAudience is required" 
          });
          return;
        }

        logger.info("📣 Admin push notification request received", {
          title,
          targetAudience,
          notificationType,
          hasImage: !!imageUrl,
          excludedCount: excludedUserIds ? excludedUserIds.length : 0,
        });

        const db = admin.firestore();
        let fcmTokens = [];
        let targetUsers = [];
        const seenTokens = new Set();

        // Helper to check if a user is excluded by UID, Email, or Phone Number
        const isUserExcluded = (userId, userData) => {
          if (!excludedUserIds || !Array.isArray(excludedUserIds) || excludedUserIds.length === 0) {
            return false;
          }
          const lowerId = userId.toLowerCase().trim();
          const lowerEmail = userData.email ? userData.email.toLowerCase().trim() : "";
          const lowerPhone = (userData.phoneNumber || userData.phone || "").trim();

          return excludedUserIds.some((excludedVal) => {
            if (!excludedVal) return false;
            const lowerEx = excludedVal.toLowerCase().trim();
            return lowerId === lowerEx || lowerEmail === lowerEx || lowerPhone === lowerEx;
          });
        };

        const addToken = (token, userId, type) => {
          if (!token || seenTokens.has(token)) return;
          seenTokens.add(token);
          fcmTokens.push(token);
          targetUsers.push({ id: userId, type });
        };

        // Collect FCM tokens based on target audience
        if (targetAudience === "all_users") {
          // Get tokens from bookers collection
          const bookersSnapshot = await db.collection("bookers").get();
          bookersSnapshot.forEach((doc) => {
            const userData = doc.data();
            if (userData.fcmToken && !isUserExcluded(doc.id, userData)) {
              addToken(userData.fcmToken, doc.id, "booker");
            }
          });

          // Get tokens from users collection (passenger app tokens)
          const usersSnapshot = await db.collection("users").get();
          usersSnapshot.forEach((doc) => {
            const userData = doc.data();
            if (userData.fcmToken && !isUserExcluded(doc.id, userData)) {
              addToken(userData.fcmToken, doc.id, "user");
            }
          });

          // Get tokens from riders collection
          const ridersSnapshot = await db.collection("riders").get();
          ridersSnapshot.forEach((doc) => {
            const riderData = doc.data();
            if (riderData.fcmToken && !isUserExcluded(doc.id, riderData)) {
              addToken(riderData.fcmToken, doc.id, "rider");
            }
          });
        } else if (targetAudience === "all_riders") {
          // Get tokens from riders collection only
          const ridersSnapshot = await db.collection("riders").get();
          ridersSnapshot.forEach((doc) => {
            const riderData = doc.data();
            if (riderData.fcmToken && !isUserExcluded(doc.id, riderData)) {
              addToken(riderData.fcmToken, doc.id, "rider");
            }
          });
        } else if (targetAudience === "bookers_only") {
          // Get tokens from bookers collection
          const bookersSnapshot = await db.collection("bookers").get();
          bookersSnapshot.forEach((doc) => {
            const userData = doc.data();
            if (userData.fcmToken && !isUserExcluded(doc.id, userData)) {
              addToken(userData.fcmToken, doc.id, "booker");
            }
          });

          // Also include any saved tokens from users collection for bookers
          const usersSnapshot = await db.collection("users").get();
          usersSnapshot.forEach((doc) => {
            const userData = doc.data();
            if (userData.fcmToken && !isUserExcluded(doc.id, userData)) {
              addToken(userData.fcmToken, doc.id, "user");
            }
          });
        } else if (targetAudience === "specific_users") {
          if (!specificUserIds || !Array.isArray(specificUserIds) || specificUserIds.length === 0) {
            res.status(400).json({ 
              error: "Missing required field", 
              details: "specificUserIds array is required when targetAudience is 'specific_users'" 
            });
            return;
          }

          // Check bookers, users, and riders collections for specific users
          for (const userId of specificUserIds) {
            // Check bookers first
            const bookerDoc = await db.collection("bookers").doc(userId).get();
            if (bookerDoc.exists) {
              const userData = bookerDoc.data();
              if (userData.fcmToken && !isUserExcluded(userId, userData)) {
                addToken(userData.fcmToken, userId, "booker");
                continue;
              }
            }

            // Check users (the rider/user app saves its token here)
            const userDoc = await db.collection("users").doc(userId).get();
            if (userDoc.exists) {
              const u = userDoc.data();
              if (u.fcmToken && !isUserExcluded(userId, u)) {
                addToken(u.fcmToken, userId, "user");
                continue;
              }
            }

            // Check riders
            const riderDoc = await db.collection("riders").doc(userId).get();
            if (riderDoc.exists) {
              const riderData = riderDoc.data();
              if (riderData.fcmToken && !isUserExcluded(userId, riderData)) {
                fcmTokens.push(riderData.fcmToken);
                targetUsers.push({ id: userId, type: "rider" });
              }
            }
          }
        }

        // Remove duplicates
        fcmTokens = [...new Set(fcmTokens)];

        if (fcmTokens.length === 0) {
          logger.warn("No FCM tokens found for target audience", { targetAudience });
          res.status(200).json({ 
            success: true,
            message: "No users with FCM tokens found for the target audience",
            sent: 0,
            failed: 0,
          });
          return;
        }

        logger.info(`📱 Sending push notifications to ${fcmTokens.length} devices`);

        // Separate test tokens (development) from real FCM tokens
        const testTokens = fcmTokens.filter(t => t.startsWith("test_token_"));
        const realTokens = fcmTokens.filter(t => !t.startsWith("test_token_"));
        
        console.log("🔍 TOKEN ANALYSIS:", {
          total: fcmTokens.length,
          realTokens: realTokens.length,
          testTokens: testTokens.length,
          testTokenSample: testTokens.slice(0, 3),
        });

        // Prepare notification payload
        const notificationPayload = {
          title: title,
          body: body,
        };

        if (imageUrl) {
          notificationPayload.imageUrl = imageUrl;
        }

        // Prepare data payload
        const dataPayload = {
          type: notificationType || "general",
          timestamp: new Date().toISOString(),
          ...(data || {}),
        };

        // Send notifications in batches (FCM limit is 500 per request)
        const batchSize = 500;
        let successCount = 0;
        let failureCount = 0;
        const failedTokens = [];

        // Count test tokens as success (development mode)
        successCount += testTokens.length;
        console.log("✅ Test tokens counted as success (dev mode):", testTokens.length);

        // Send real FCM tokens
        if (realTokens.length > 0) {
          console.log("📤 Sending to", realTokens.length, "real FCM tokens...");
          
          for (let i = 0; i < realTokens.length; i += batchSize) {
            const batch = realTokens.slice(i, i + batchSize);
            
            console.log(`📦 Batch ${Math.floor(i / batchSize) + 1}: ${batch.length} tokens`);
            console.log("  Sample tokens:", batch.slice(0, 2).map(t => t.substring(0, 20) + "..."));
            
            const message = {
              notification: notificationPayload,
              data: dataPayload,
              android: {
                priority: "high",
                notification: {
                  sound: "default",
                  channelId: "admin_notifications",
                  defaultVibrateTimings: true,
                },
              },
              apns: {
                headers: {
                  "apns-priority": "10",
                  "apns-push-type": "alert",
                },
                payload: {
                  aps: {
                    alert: {
                      title: title,
                      body: body,
                    },
                    sound: "default",
                    badge: 1,
                    "content-available": 1,
                  },
                },
              },
              tokens: batch,
            };

            try {
              console.log("🚀 Calling sendEachForMulticast()...");
              const response = await admin.messaging().sendEachForMulticast(message);
              console.log("📊 Response:", {
                successCount: response.successCount,
                failureCount: response.failureCount,
              });
              
              successCount += response.successCount;
              failureCount += response.failureCount;

              // Track failed tokens for cleanup
              response.responses.forEach((resp, index) => {
                if (!resp.success) {
                  console.log(`❌ Failed token [${index}]:`, batch[index].substring(0, 30) + "...", resp.error?.message);
                  failedTokens.push({
                    token: batch[index],
                    error: resp.error?.message || "Unknown error",
                  });
                }
              });

              logger.info(`Batch ${Math.floor(i / batchSize) + 1} sent`, {
                success: response.successCount,
                failure: response.failureCount,
              });
            } catch (batchError) {
              console.error(`❌ Batch ${Math.floor(i / batchSize) + 1} failed:`, batchError.message);
              logger.error(`Batch ${Math.floor(i / batchSize) + 1} failed`, {
                error: batchError.message,
              });
              failureCount += batch.length;
            }
          }
        } else {
          console.log("ℹ️ No real FCM tokens to send, only test tokens");
        }

        // Log the notification in Firestore for history
        const notificationLog = {
          title,
          body,
          targetAudience,
          notificationType: notificationType || "general",
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
          totalTargeted: fcmTokens.length,
          successCount,
          failureCount,
          imageUrl: imageUrl || null,
          data: data || null,
          sentBy: "admin",
          excludedUserIds: excludedUserIds || null,
        };

        await db.collection("adminPushNotifications").add(notificationLog);

        logger.info("📣 Admin push notification completed", {
          total: fcmTokens.length,
          success: successCount,
          failure: failureCount,
        });

        res.status(200).json({
          success: true,
          message: `Push notification sent successfully`,
          sent: successCount,
          failed: failureCount,
          total: fcmTokens.length,
          failedTokens: failedTokens.length > 0 ? failedTokens.slice(0, 10) : [], // Return first 10 failed for debugging
        });

      } catch (error) {
        logger.error("❌ Error sending admin push notification", {
          error: error.message,
          stack: error.stack,
        });
        res.status(500).json({ 
          error: "Failed to send push notification",
          details: error.message,
        });
      }
    });
