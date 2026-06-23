/**
 * Centralized Firebase Admin initialization
 * 
 * Loads credentials from the JSON file (NOT hardcoded in source code).
 * The JSON file is in .gitignore so it won't be pushed to GitHub.
 * 
 * On Render/production, set the FIREBASE_SERVICE_ACCOUNT_JSON env variable
 * with the entire JSON content of your service account key.
 */
const admin = require('firebase-admin');
const path = require('path');

if (!admin.apps.length) {
  try {
    let serviceAccount;

    // Option 1: Load from environment variable (recommended for production/Render)
    if (process.env.FIREBASE_SERVICE_ACCOUNT_JSON) {
      serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
      console.log('✅ Firebase Admin initialized from environment variable');
    } else {
      // Option 2: Load from local JSON file (for development only)
      const filePath = path.join(__dirname, '..', 'xicarv2-firebase-adminsdk-fbsvc-b0319748dc.json');
      serviceAccount = require(filePath);
      console.log('✅ Firebase Admin initialized from local JSON file');
    }

    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount)
    });
  } catch (error) {
    console.error('❌ Failed to initialize Firebase Admin:', error.message);
    console.error('   Make sure xicarv2-firebase-adminsdk-fbsvc-b0319748dc.json exists locally');
    console.error('   OR set FIREBASE_SERVICE_ACCOUNT_JSON env variable on Render');
  }
}

module.exports = admin;
