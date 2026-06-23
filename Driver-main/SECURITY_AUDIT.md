# Xicar Driver Security Audit — April 14, 2026

## Score: 7/10

## What's Strong
- Dart obfuscation working (class/method names stripped)
- R8 minification on Java/Kotlin layer
- No leaked server-side secrets (no Stripe/PayMongo secret keys)
- freeRASP tamper/root/emulator detection active
- Environment variable names stripped from binary

## What Needs Fixing

### 1. Certificate Pinning (HIGH)
- No SSL cert pinning on API calls
- MITM attacks possible on rooted devices
- Fix: Add cert pinning via `dio` or freeRASP's `HttpsCallbackHandler`

### 2. Exported BackgroundService (MEDIUM)
- `BackgroundService` has `exported="true"` in AndroidManifest
- Other apps could interact with it
- Fix: Set `exported="false"`

### 3. Two Different Mapbox Tokens (LOW)
- One in AndroidManifest, another in libapp.so
- Restrict both tokens by package name + SHA cert in Mapbox dashboard

## Backend Hardening Checklist (TODO)

### OTP Endpoints
- [ ] `apixicar.xicar.net/api/otp/send` — Rate limited?
- [ ] `apixicar.xicar.net/api/otp/verify` — Brute force protection?
- [ ] `xicar.net/api/send-otp.php` — Rate limited?
- [ ] `xicar.net/api/verify-otp.php` — Max attempts per phone?

### Payment Endpoints
- [ ] `apixicar.xicar.net/api/payments/create-card-charge` — Auth token required?
- [ ] `apixicar.xicar.net/api/payments/create-ewallet-payment` — Auth token required?
- [ ] `apixicar.xicar.net/api/driver-payouts/withdraw` — Auth + amount validation?

### General Backend
- [ ] All endpoints verify Firebase `idToken` server-side?
- [ ] `idToken` `aud` claim checked against `xicarv2` project?
- [ ] Input validation on all parameters?
- [ ] SQL injection / NoSQL injection protection?
- [ ] CORS properly configured?
- [ ] HTTPS enforced (no HTTP fallback)?

## Future Improvements (to reach 9/10)
1. Certificate pinning on all API calls
2. Google Play Integrity API (server-verified device attestation)
3. Restrict Mapbox tokens in dashboard
4. Fix exported BackgroundService
5. Server-side rate limiting on OTP + payment endpoints
