/**
 * SMS Routes — Admin-initiated custom SMS via Movider
 * 
 * Endpoints:
 * - POST /send        → Send SMS to a single phone number
 * - POST /send-bulk   → Send SMS to multiple phone numbers
 */

const express = require('express');
const axios = require('axios');
const router = express.Router();

const MOVIDER_API_KEY = process.env.MOVIDER_API_KEY;
const MOVIDER_API_SECRET = process.env.MOVIDER_API_SECRET;
const MOVIDER_SENDER = process.env.MOVIDER_SENDER || 'XICAR';

// Max message length (standard SMS is 160, but Movider supports long SMS)
const MAX_MESSAGE_LENGTH = 500;

/**
 * Format phone number — strip non-digits, ensure + prefix
 */
function formatPhone(phone) {
  let cleaned = phone.replace(/[^\d+]/g, '');
  if (!cleaned.startsWith('+')) {
    // Assume Philippines (+63) if starts with 0
    if (cleaned.startsWith('0')) {
      cleaned = '+63' + cleaned.substring(1);
    } else if (cleaned.startsWith('63')) {
      cleaned = '+' + cleaned;
    } else {
      cleaned = '+' + cleaned;
    }
  }
  return cleaned;
}

/**
 * Send SMS via Movider
 */
async function sendSms(to, message) {
  if (!MOVIDER_API_KEY || !MOVIDER_API_SECRET) {
    throw new Error('Movider credentials not configured');
  }

  console.log(`🔑 Movider config — API_KEY: ${MOVIDER_API_KEY ? 'SET' : 'MISSING'}, SENDER: ${MOVIDER_SENDER}`);

  const params = new URLSearchParams({
    api_key: MOVIDER_API_KEY,
    api_secret: MOVIDER_API_SECRET,
    to: to,
    from: MOVIDER_SENDER,
    text: message,
  });

  console.log(`📤 Movider request to ${to}, from: ${MOVIDER_SENDER}, text length: ${message.length}`);

  const response = await axios.post('https://api.movider.co/v1/sms',
    params.toString(),
    {
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      timeout: 15000,
    }
  );

  console.log(`📥 Movider response status: ${response.status}, data:`, JSON.stringify(response.data));
  return response.data;
}

/**
 * POST /send — Send SMS to a single number
 * Body: { phone: string, message: string }
 */
router.post('/send', async (req, res) => {
  try {
    const { phone, message } = req.body;

    if (!phone || !message) {
      return res.status(400).json({ error: 'phone and message are required' });
    }

    if (message.length > MAX_MESSAGE_LENGTH) {
      return res.status(400).json({ error: `Message too long (max ${MAX_MESSAGE_LENGTH} characters)` });
    }

    const formattedPhone = formatPhone(phone);
    console.log(`📱 Sending SMS to ${formattedPhone}: "${message.substring(0, 50)}..."`);

    const result = await sendSms(formattedPhone, message);
    console.log(`✅ SMS sent to ${formattedPhone} — Movider response:`, JSON.stringify(result));

    res.json({
      success: true,
      phone: formattedPhone,
      message: 'SMS sent successfully',
      moviderResponse: result,
    });

  } catch (error) {
    console.error('❌ SMS send error:', JSON.stringify(error.response?.data) || error.message);
    console.error('❌ SMS full error:', error.message, error.response?.status);
    res.status(500).json({
      error: 'Failed to send SMS',
      details: error.response?.data?.message || error.message,
    });
  }
});

/**
 * POST /send-bulk — Send SMS to multiple numbers via Movider Direct API (reliable delivery)
 * Body: { phones: string[], message: string }
 */
router.post('/send-bulk', async (req, res) => {
  try {
    const { phones, message } = req.body;

    if (!phones || !Array.isArray(phones) || phones.length === 0) {
      return res.status(400).json({ error: 'phones array is required and must not be empty' });
    }

    if (!message) {
      return res.status(400).json({ error: 'message is required' });
    }

    if (message.length > MAX_MESSAGE_LENGTH) {
      return res.status(400).json({ error: `Message too long (max ${MAX_MESSAGE_LENGTH} characters)` });
    }

    if (!MOVIDER_API_KEY || !MOVIDER_API_SECRET) {
      return res.status(500).json({ error: 'Movider credentials not configured' });
    }

    // Format all phone numbers — remove + prefix for Movider, keep only valid PH numbers (639xxxxxxxxx, 12 digits)
    const formattedPhones = phones
      .filter(p => p && p.length > 0)
      .map(p => {
        let formatted = formatPhone(p);
        if (formatted.startsWith('+')) {
          formatted = formatted.substring(1);
        }
        return formatted;
      })
      .filter(p => /^639\d{9}$/.test(p)); // strict PH mobile: must be 639XXXXXXXXX

    // Dedupe
    const uniquePhones = [...new Set(formattedPhones)];

    console.log(`📱 Phones received: ${JSON.stringify(phones)} → formatted: ${JSON.stringify(uniquePhones)}`);

    if (uniquePhones.length === 0) {
      return res.status(400).json({ error: 'No valid PH mobile numbers provided (expected format: 09XXXXXXXXX or 639XXXXXXXXX)' });
    }

    // Normalize whitespace but KEEP newlines (multi-line SMS is fine; carriers only filter URLs).
    const cleanMessage = message.replace(/\r\n?/g, '\n').replace(/[ \t]+/g, ' ').replace(/\n{3,}/g, '\n\n').trim();

    const campaignName = `XICAR-${Date.now()}`;
    const basicAuth = Buffer.from(`${MOVIDER_API_KEY}:${MOVIDER_API_SECRET}`).toString('base64');

    console.log(`📱 Campaign "${campaignName}" → ${uniquePhones.length} recipients (${uniquePhones.join(', ')}): "${cleanMessage.substring(0, 80)}..." (len ${cleanMessage.length})`);

    const response = await axios.post('https://rest.movider.co/campaign', {
      campaignName,
      senderName: MOVIDER_SENDER,
      message: cleanMessage,
      phoneNumbers: { phone: uniquePhones },
    }, {
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': `Basic ${basicAuth}`,
      },
      timeout: 30000,
    });

    console.log(`✅ Campaign response:`, JSON.stringify(response.data));

    const sentCount = response.data.totalPhone || uniquePhones.length;
    res.json({
      success: true,
      total: uniquePhones.length,
      sent: sentCount,
      failed: Math.max(0, uniquePhones.length - sentCount),
      recipients: uniquePhones,
      sentTo: uniquePhones, // Campaign API doesn't return per-phone status
      failedTo: [],
      campaignId: response.data.campaignId,
      campaignName,
      moviderResponse: response.data,
    });

  } catch (error) {
    console.error('❌ Campaign error:', error.response?.data || error.message);
    res.status(500).json({
      error: 'Failed to send campaign',
      details: error.response?.data?.message || error.message,
    });
  }
});

/**
 * POST /send-campaign — Send SMS to multiple numbers via Movider Campaign API
 * (Kept for admin marketing blasts. Direct API — /send-bulk — is preferred for
 * reliability, but campaigns are cheaper per message at high volume.)
 * Body: { phones: string[], message: string }
 */
router.post('/send-campaign', async (req, res) => {
  try {
    const { phones, message } = req.body;

    if (!phones || !Array.isArray(phones) || phones.length === 0) {
      return res.status(400).json({ error: 'phones array is required and must not be empty' });
    }
    if (!message) {
      return res.status(400).json({ error: 'message is required' });
    }
    if (message.length > MAX_MESSAGE_LENGTH) {
      return res.status(400).json({ error: `Message too long (max ${MAX_MESSAGE_LENGTH} characters)` });
    }
    if (!MOVIDER_API_KEY || !MOVIDER_API_SECRET) {
      return res.status(500).json({ error: 'Movider credentials not configured' });
    }

    const formattedPhones = phones
      .filter(p => p && p.length > 0)
      .map(p => {
        let f = formatPhone(p);
        if (f.startsWith('+')) f = f.substring(1);
        return f;
      })
      .filter(p => /^639\d{9}$/.test(p));

    const uniquePhones = [...new Set(formattedPhones)];
    if (uniquePhones.length === 0) {
      return res.status(400).json({ error: 'No valid PH mobile numbers provided' });
    }

    const campaignName = `XICAR-${Date.now()}`;
    const basicAuth = Buffer.from(`${MOVIDER_API_KEY}:${MOVIDER_API_SECRET}`).toString('base64');
    const cleanMessage = message.replace(/[\r\n\t]+/g, ' ').replace(/\s+/g, ' ').trim();

    console.log(`📱 Campaign "${campaignName}" → ${uniquePhones.length} recipients (${uniquePhones.join(', ')}): "${cleanMessage.substring(0, 80)}..." (len ${cleanMessage.length})`);

    const response = await axios.post('https://rest.movider.co/campaign', {
      campaignName,
      senderName: MOVIDER_SENDER,
      message: cleanMessage,
      phoneNumbers: { phone: uniquePhones },
    }, {
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': `Basic ${basicAuth}`,
      },
      timeout: 30000,
    });

    console.log(`✅ Campaign response:`, JSON.stringify(response.data));

    res.json({
      success: true,
      total: response.data.totalPhone || uniquePhones.length,
      sent: response.data.totalPhone || uniquePhones.length,
      failed: Math.max(0, uniquePhones.length - (response.data.totalPhone || 0)),
      recipients: uniquePhones,
      campaignId: response.data.campaignId,
      campaignName,
      moviderResponse: response.data,
    });
  } catch (error) {
    console.error('❌ Campaign error:', error.response?.data || error.message);
    res.status(500).json({
      error: 'Failed to send campaign',
      details: error.response?.data?.message || error.message,
    });
  }
});

module.exports = router;
