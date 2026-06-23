# XICAR Backend - Xendit Payment Gateway

A robust Node.js backend service for handling payments in the XICAR ride-sharing application using Xendit payment gateway.

## Features

- 💳 **Credit Card Payments**: Accept Visa, Mastercard, JCB, and AMEX
- 💰 **E-Wallet Support**: GCash, GrabPay, PayMaya, ShopeePay
- 🏦 **Bank Transfers**: BPI, BDO, UnionBank, RCBC, Metrobank
- 🏪 **Over-the-Counter**: 7-Eleven, Cebuana, M.Lhuillier, SM Bills Payment
- 📱 **QR Code Payments**: QRIS, PromptPay
- 🔔 **Real-time Webhooks**: Instant payment status updates
- 🛡️ **Security**: Rate limiting, CORS, input validation
- 📊 **Logging**: Comprehensive request and error logging

## Quick Setup

### 1. Install Dependencies

```bash
cd backend
npm install
```

### 2. Environment Configuration

Copy the example environment file:
```bash
cp .env.example .env
```

Edit `.env` and add your Xendit credentials:
```env
# Xendit Configuration
XENDIT_SECRET_KEY=xnd_development_your_secret_key_here
XENDIT_PUBLIC_KEY=xnd_public_development_your_public_key_here
XENDIT_WEBHOOK_TOKEN=your_webhook_verification_token_here

# Server Configuration
NODE_ENV=development
PORT=3000
FRONTEND_URL=http://localhost:8081
```

### 3. Get Xendit Credentials

1. Sign up at [Xendit Dashboard](https://dashboard.xendit.co)
2. Go to **Settings > API Keys**
3. Copy your **Secret Key** and **Public Key**
4. Generate a **Webhook Verification Token**

### 4. Start the Server

Development mode:
```bash
npm run dev
```

Production mode:
```bash
npm start
```

The server will start on `http://localhost:3000`

## API Endpoints

### Payment Endpoints

#### Create Payment Link
```http
POST /api/payments/create-payment
Content-Type: application/json

{
  "amount": 150.00,
  "orderId": "order_123",
  "customerName": "Juan Dela Cruz",
  "customerEmail": "juan@example.com",
  "customerPhone": "+639171234567",
  "description": "XICAR Ride Payment"
}
```

#### Create Card Payment
```http
POST /api/payments/create-card-payment
Content-Type: application/json

{
  "amount": 150.00,
  "orderId": "order_123",
  "cardToken": "card_token_from_frontend",
  "customerName": "Juan Dela Cruz",
  "customerEmail": "juan@example.com",
  "cvn": "123",
  "description": "XICAR Ride Payment"
}
```

#### Get Payment Status
```http
GET /api/payments/status/{paymentId}
```

#### Cancel Payment
```http
POST /api/payments/cancel/{paymentId}
```

#### Get Payment Methods
```http
GET /api/payments/methods
```

### Webhook Endpoints

#### Payment Success
```http
POST /api/webhooks/payment-success
X-Callback-Token: your_webhook_token
```

#### Payment Failed
```http
POST /api/webhooks/payment-failed
X-Callback-Token: your_webhook_token
```

#### Generic Invoice Webhook
```http
POST /api/webhooks/invoice
X-Callback-Token: your_webhook_token
```

#### Card Charge Webhook
```http
POST /api/webhooks/card-charge
X-Callback-Token: your_webhook_token
```

## Webhook Configuration

Configure these webhook URLs in your Xendit dashboard:

- **Invoice Success**: `https://your-domain.com/api/webhooks/payment-success`
- **Invoice Failed**: `https://your-domain.com/api/webhooks/payment-failed`
- **Invoice Events**: `https://your-domain.com/api/webhooks/invoice`
- **Card Charge**: `https://your-domain.com/api/webhooks/card-charge`

## Deployment

### Deploy to Render

1. Create a new Web Service on [Render](https://render.com)
2. Connect your GitHub repository
3. Set the build command: `npm install`
4. Set the start command: `npm start`
5. Add environment variables in Render dashboard
6. Deploy!

### Deploy to Railway

1. Install Railway CLI: `npm install -g @railway/cli`
2. Login: `railway login`
3. Initialize: `railway init`
4. Deploy: `railway up`

### Deploy to Heroku

1. Install Heroku CLI
2. Create app: `heroku create xicar-backend`
3. Set environment variables: `heroku config:set XENDIT_SECRET_KEY=your_key`
4. Deploy: `git push heroku main`

## Environment Variables

| Variable | Description | Required |
|----------|-------------|----------|
| `XENDIT_SECRET_KEY` | Your Xendit secret key | ✅ |
| `XENDIT_PUBLIC_KEY` | Your Xendit public key | ❌ |
| `XENDIT_WEBHOOK_TOKEN` | Webhook verification token | ✅ |
| `NODE_ENV` | Environment (development/production) | ❌ |
| `PORT` | Server port (default: 3000) | ❌ |
| `FRONTEND_URL` | Your app's frontend URL | ❌ |

## Payment Flow

### Standard Payment Flow
1. Customer initiates payment from XICAR app
2. App calls `/api/payments/create-payment`
3. Backend creates Xendit invoice
4. Customer completes payment via Xendit
5. Xendit sends webhook to backend
6. Backend processes webhook and updates order status

### Card Payment Flow
1. Customer enters card details in app
2. App tokenizes card using Xendit.js
3. App sends token to `/api/payments/create-card-payment`
4. Backend processes immediate card charge
5. Payment result returned instantly

## Security Features

- **Rate Limiting**: 100 requests per 15 minutes per IP
- **CORS Protection**: Configurable allowed origins
- **Input Validation**: Comprehensive request validation
- **Webhook Verification**: Cryptographic webhook signature validation
- **Error Handling**: Secure error responses without sensitive data exposure

## Testing

### Test with Xendit Test Mode

Use these test card numbers in development:

- **Success**: `4000000000000002`
- **Insufficient Funds**: `4000000000000341`
- **Invalid CVN**: `4000000000000127`

### Test Webhooks

Use [ngrok](https://ngrok.com) for local webhook testing:

```bash
# Install ngrok
npm install -g ngrok

# Expose local server
ngrok http 3000

# Use the ngrok URL for webhooks
# Example: https://abc123.ngrok.io/api/webhooks/payment-success
```

## Monitoring

### Health Check
```http
GET /health
```

Returns server status and basic information.

### Logs

The server logs all payment activities:
- Payment creation requests
- Webhook events
- Error occurrences
- Security events

## Support

For issues or questions:

1. Check the [Xendit Documentation](https://developers.xendit.co)
2. Review server logs for error details
3. Test with Xendit's test mode first
4. Contact XICAR development team

## License

MIT License - see LICENSE file for details

---

**XICAR Development Team**
*Building the future of transportation in the Philippines*
