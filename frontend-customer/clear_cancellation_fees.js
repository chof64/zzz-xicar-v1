// Run this script to clear old cancellation fees from Firebase
// Usage: node clear_cancellation_fees.js YOUR_USER_ID

const admin = require('firebase-admin');
const serviceAccount = require('./google-services.json');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount)
});

const db = admin.firestore();

async function clearCancellationFees(userId) {
  try {
    console.log(`🔍 Checking cancellation fees for user: ${userId}`);
    
    // Get the user's cancellation fees document
    const cancellationRef = db.collection('CancellationFees').doc(userId);
    const doc = await cancellationRef.get();
    
    if (!doc.exists) {
      console.log('✅ No cancellation fees found');
      return;
    }
    
    const data = doc.data();
    console.log('📊 Current cancellation fees data:', data);
    console.log(`💰 Total Amount: ₱${data.totalAmount || 0}`);
    
    // Get all fee records in subcollection
    const feesSnapshot = await cancellationRef.collection('fees').get();
    console.log(`📝 Found ${feesSnapshot.size} fee records in subcollection`);
    
    feesSnapshot.forEach(feeDoc => {
      console.log(`   - ${feeDoc.id}: ₱${feeDoc.data().amount || 0}`);
    });
    
    // Ask for confirmation
    console.log('\n⚠️  To delete all cancellation fees, uncomment the delete code below');
    
    // UNCOMMENT THESE LINES TO DELETE:
    /*
    // Delete all fee records in subcollection
    const batch = db.batch();
    feesSnapshot.forEach(feeDoc => {
      batch.delete(feeDoc.ref);
    });
    batch.delete(cancellationRef);
    await batch.commit();
    
    console.log('✅ All cancellation fees deleted successfully!');
    */
    
  } catch (error) {
    console.error('❌ Error:', error);
  }
  
  process.exit(0);
}

// Get user ID from command line argument
const userId = process.argv[2];
if (!userId) {
  console.error('❌ Please provide a user ID: node clear_cancellation_fees.js YOUR_USER_ID');
  process.exit(1);
}

clearCancellationFees(userId);
