# Movider SMS OTP Integration

## Overview
XICAR uses **Movider Verify API** for phone number verification via OTP (One-Time Password) during user registration and login.

## API Credentials

```
API Key:    35CCh90UYhpC4xny10fsQ5i2nUH
API Secret: z6DzXPKCdynrD7N6SCMsyy1FJCyFtRDD5svHD4ka
```

**Dashboard:** https://dashboard.movider.co

---

## API Endpoints Used

### 1. Send Verification Code
**Endpoint:** `POST https://api.movider.co/v1/verify`

**Parameters:**
| Parameter | Type | Description |
|-----------|------|-------------|
| api_key | string | Your Movider API key |
| api_secret | string | Your Movider API secret |
| to | string | Phone number (without + prefix, e.g., `639975011301`) |

**Response:**
```json
{
    "request_id": "VtznKfqHUjmDCysZyOZDQX",
    "number": "639975011301"
}
```

### 2. Verify Code (Acknowledge)
**Endpoint:** `POST https://api.movider.co/v1/verify/acknowledge`

**Parameters:**
| Parameter | Type | Description |
|-----------|------|-------------|
| api_key | string | Your Movider API key |
| api_secret | string | Your Movider API secret |
| request_id | string | The request_id from step 1 |
| code | string | The OTP code entered by user |

**Response (Success):**
```json
{
    "request_id": "VtznKfqHUjmDCysZyOZDQX",
    "price": 0.085
}
```

### 3. Cancel Verification (Optional)
**Endpoint:** `POST https://api.movider.co/v1/verify/cancel`

**Parameters:**
| Parameter | Type | Description |
|-----------|------|-------------|
| api_key | string | Your Movider API key |
| api_secret | string | Your Movider API secret |
| request_id | string | The request_id to cancel |

---

## Implementation Details

### File Location
`lib/services/movider_service.dart`

### How It Works
1. **User enters phone number** → App calls `sendVerificationCode(phoneNumber)`
2. **Movider sends SMS** with OTP code to user's phone
3. **User enters OTP** → App calls `verifyCode(phoneNumber, code)`
4. **Movider validates** the code and returns success/failure

### Phone Number Format
- Remove `+` prefix before sending to Movider
- Philippine numbers: `639XXXXXXXXX` (12 digits total)
- Example: `+639975011301` → `639975011301`

---

## Where It's Used

### 1. Registration (`lib/screens/auth_screen.dart`)
- Line ~974: Sends OTP during signup
- Line ~1055: Verifies OTP during signup

### 2. Login (`lib/screens/auth_screen.dart`)
- Line ~351: Verifies OTP during login

### 3. Phone Verification (`lib/screens/verification/phone_verification_screen.dart`)
- Line ~52: Sends OTP
- Line ~107: Resend OTP
- Line ~148: Verifies OTP

---

## Demo Account (App Store Review)

For Apple App Store review, a demo account bypasses actual SMS:

```
Phone:  +639171234567
OTP:    123456
```

This is hardcoded in `MoviderService` to allow Apple reviewers to test without real SMS.

---

## Pricing

- SMS OTP to Philippines: ~$0.0065 - $0.085 per verification
- Check current balance: https://dashboard.movider.co

---

## Troubleshooting

### "Invalid receiver number" error
- Ensure phone number has correct format (no spaces, no +)
- Philippine mobile: 12 digits starting with 63
- Example: `639975011301` ✅, `+639975011301` ❌

### "Stability check" message instead of OTP
- You were using the wrong API (SMS Marketing instead of Verify)
- Solution: Use `/v1/verify` endpoint (already implemented)

### Code not matching
- OTP expires after a few minutes
- User must enter the most recent code
- Request a new code if expired

---

## For Driver App Implementation

Copy `lib/services/movider_service.dart` to your driver app and use:

```dart
final moviderService = MoviderService();

// Send OTP
final result = await moviderService.sendVerificationCode('+639975011301');
if (result['success']) {
  // Show OTP input screen
}

// Verify OTP
final isVerified = await moviderService.verifyCode('+639975011301', '123456');
if (isVerified) {
  // Proceed with login/registration
}
```

---

## API Documentation
- Movider Verify Docs: https://docs.movider.co
- API Reference: https://docs.movider.co/api-reference
