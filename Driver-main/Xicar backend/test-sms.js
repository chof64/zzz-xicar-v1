require('dotenv').config();
const axios = require('axios');

const API_KEY = process.env.MOVIDER_API_KEY;
const API_SECRET = process.env.MOVIDER_API_SECRET;
const basicAuth = Buffer.from(`${API_KEY}:${API_SECRET}`).toString('base64');

async function testCampaign() {
  const campaignName = `XICAR-Final-${Date.now()}`;
  const data = {
    campaignName: campaignName,
    senderName: 'XICAR',
    message: 'THIS IS A TEST MESSAGE FROM XICAR. If you received this, the SMS integration is working! 🚗💨',
    phoneNumbers: { phone: ['639975011301'] }
  };

  console.log('Sending campaign:', campaignName);
  console.log('To: 639975011301');
  
  try {
    const response = await axios.post('https://rest.movider.co/campaign', data, {
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': `Basic ${basicAuth}`,
      },
      timeout: 15000,
    });
    console.log('SUCCESS:', JSON.stringify(response.data, null, 2));
    console.log('\nCheck your phone for the message!');
  } catch (e) {
    console.log('FAILED:', e.response?.status, JSON.stringify(e.response?.data, null, 2));
  }
}

testCampaign();
