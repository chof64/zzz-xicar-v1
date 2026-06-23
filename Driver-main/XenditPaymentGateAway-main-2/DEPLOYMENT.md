# XICAR Backend Deployment Guide

## Quick Deployment Steps

### 1. Deploy to Render (Recommended)

#### Prerequisites
- GitHub account
- Render account (free at render.com)
- Xendit account (xendit.co)

#### Step-by-Step Deployment

1. **Push Backend to GitHub**
   ```bash
   cd backend
   git init
   git add .
   git commit -m "Initial backend setup"
   git branch -M main
   git remote add origin https://github.com/yourusername/xicar-backend.git
   git push -u origin main
   ```

2. **Deploy on Render**
   - Go to render.com and sign in
   - Click "New" → "Web Service"
   - Connect your GitHub repository
   - Select the backend folder
   - Configure:
     - **Name**: xicar-payment-backend
     - **Environment**: Node
     - **Build Command**: `npm install`
     - **Start Command**: `npm start`

3. **Environment Variables (Essential)**
   Add these in Render dashboard:
   ```
   NODE_ENV=production
   PORT=10000
   XENDIT_SECRET_KEY=xnd_development_your_secret_key
   XENDIT_WEBHOOK_TOKEN=your_webhook_verification_token
   CORS_ORIGIN=https://your-frontend-domain.com
   ```

4. **Configure Xendit Dashboard**
   - Login to Xendit dashboard
   - Go to Settings → Webhooks
   - Add webhook URL: `https://your-render-app.onrender.com/api/webhooks/xendit`
   - Select events: payment.paid, payment.failed, invoice.paid, invoice.expired

### 2. Alternative: Railway Deployment

1. **Install Railway CLI**
   ```bash
   npm install -g @railway/cli
   ```

2. **Deploy**
   ```bash
   cd backend
   railway login
   railway init
   railway up
   ```

3. **Set Environment Variables**
   ```bash
   railway variables set NODE_ENV=production
   railway variables set XENDIT_SECRET_KEY=your_secret_key
   railway variables set XENDIT_WEBHOOK_TOKEN=your_webhook_token
   ```

### 3. Alternative: Heroku Deployment

1. **Install Heroku CLI**
   Download from heroku.com/cli

2. **Deploy**
   ```bash
   cd backend
   heroku create xicar-payment-backend
   git push heroku main
   ```

3. **Set Environment Variables**
   ```bash
   heroku config:set NODE_ENV=production
   heroku config:set XENDIT_SECRET_KEY=your_secret_key
   heroku config:set XENDIT_WEBHOOK_TOKEN=your_webhook_token
   ```

## Environment Variables Explained

| Variable | Description | Example |
|----------|-------------|---------|
| `NODE_ENV` | Environment mode | `production` |
| `PORT` | Server port (auto-set by hosting) | `10000` |
| `XENDIT_SECRET_KEY` | Xendit API secret key | `xnd_development_...` |
| `XENDIT_PUBLIC_KEY` | Xendit public key (for frontend) | `xnd_public_development_...` |
| `XENDIT_WEBHOOK_TOKEN` | Webhook verification token | Custom string |
| `CORS_ORIGIN` | Allowed frontend origins | `https://yourapp.com` |

## Getting Xendit API Keys

1. **Sign up at xendit.co**
2. **Complete KYB (Know Your Business)**
3. **Get API Keys**:
   - Dashboard → Settings → API Keys
   - Copy Secret Key and Public Key
   - Create a webhook verification token

## Testing the Deployment

### 1. Health Check
```bash
curl https://your-backend-url.com/api/health
# Should return: {"status": "OK", "timestamp": "..."}
```

### 2. Test Payment Creation
```bash
curl -X POST https://your-backend-url.com/api/payments/create-payment \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 100,
    "orderId": "test-order-123",
    "customerName": "Test Customer",
    "customerEmail": "test@example.com",
    "description": "Test Payment"
  }'
```

## Frontend Integration

### 1. Update API Base URL
In your React Native app, update the base URL:
```javascript
const API_BASE_URL = 'https://your-backend-url.com/api';
```

### 2. Install Xendit React Native SDK
```bash
npm install react-native-xendit
```

### 3. Initialize Xendit
```javascript
import { XenditModule } from 'react-native-xendit';

XenditModule.setPublishableKey('xnd_public_development_your_public_key');
```

## Production Checklist

- [ ] Backend deployed and running
- [ ] Environment variables configured
- [ ] Xendit account verified and live
- [ ] Webhook URL configured in Xendit
- [ ] API keys secure (not in code)
- [ ] CORS origins configured
- [ ] SSL certificate active (auto on Render/Railway/Heroku)
- [ ] Frontend updated with production URLs
- [ ] Payment flow tested end-to-end

## Security Notes

1. **Never expose secret keys** in frontend code
2. **Use HTTPS only** in production
3. **Validate webhooks** using Xendit verification
4. **Rate limiting** is enabled (60 requests/hour per IP)
5. **Input validation** on all payment endpoints

## Monitoring

### View Logs (Render)
1. Go to Render dashboard
2. Click your service
3. Go to "Logs" tab

### View Logs (Railway)
```bash
railway logs
```

### View Logs (Heroku)
```bash
heroku logs --tail -a your-app-name
```

## Support Payment Methods

Your backend now supports:
- ✅ Credit/Debit Cards (Visa, Mastercard, JCB)
- ✅ E-wallets (GCash, GrabPay, PayMaya, Dana)
- ✅ Bank Transfers (BPI, BDO, UnionBank, etc.)
- ✅ Over-the-counter (7-Eleven, Cebuana, M Lhuillier)
- ✅ QR Codes (PromptPay, QRIS)

## Troubleshooting

### Common Issues

1. **"Cannot POST /api/payments"**
   - Check if backend is running
   - Verify API endpoint URLs

2. **"CORS Error"**
   - Add frontend domain to CORS_ORIGIN
   - Restart backend after environment changes

3. **"Webhook not working"**
   - Verify webhook URL in Xendit dashboard
   - Check webhook verification token

4. **"Payment creation fails"**
   - Verify Xendit API keys
   - Check API key permissions in Xendit dashboard

### Get Help
- Xendit Documentation: docs.xendit.co
- Xendit Support: help@xendit.co
- Backend Issues: Check deployment logs

---

## Next Steps

1. Deploy backend using one of the methods above
2. Configure Xendit account and get API keys
3. Update frontend with production URLs
4. Test payment flow end-to-end
5. Launch your XICAR app with payments! 🚗💳
