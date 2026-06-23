/**
 * QR Code Redirect Routes (merged from QrCode-main)
 * 
 * Detects platform (iOS/Android) and redirects to the correct App Store.
 * 
 * Endpoints:
 * - GET /go      → Redirect to Xicar User app
 * - GET /driver  → Redirect to Xicar Driver app
 */

const express = require('express');
const router = express.Router();

// Store links
const IOS_STORE = 'https://apps.apple.com/ph/app/xicar/id6754921962';
const ANDROID_STORE = 'https://play.google.com/store/apps/details?id=com.xicartaxi.xicar_user';
const IOS_DRIVER_STORE = 'https://apps.apple.com/ph/app/xicar-driver/id6755403695';
const ANDROID_DRIVER_STORE = 'https://play.google.com/store/apps/details?id=com.xicardriver';

function redirectByPlatform(req, res, { ios, android, title }) {
  const ua = req.headers['user-agent'] || '';

  if (/android/i.test(ua)) {
    return res.redirect(302, android);
  }

  if (/iphone|ipad|ipod/i.test(ua)) {
    return res.redirect(302, ios);
  }

  // Fallback (desktop / unknown)
  res.status(200).send(`
    <!DOCTYPE html>
    <html>
      <head>
        <title>${title}</title>
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <style>
          body { font-family: Arial, sans-serif; text-align: center; padding: 40px; }
          a { display: block; margin: 12px 0; font-size: 18px; }
        </style>
      </head>
      <body>
        <h2>${title}</h2>
        <a href="${ios}">Download on App Store</a>
        <a href="${android}">Get it on Google Play</a>
      </body>
    </html>
  `);
}

// User app redirect
router.get('/go', (req, res) => {
  redirectByPlatform(req, res, {
    ios: IOS_STORE,
    android: ANDROID_STORE,
    title: 'Download Xicar',
  });
});

// Driver app redirect
router.get('/driver', (req, res) => {
  redirectByPlatform(req, res, {
    ios: IOS_DRIVER_STORE,
    android: ANDROID_DRIVER_STORE,
    title: 'Download Xicar Driver',
  });
});

module.exports = router;
