# Two-Way OTP Verification System

XICAR implements a **dual-channel OTP verification** system that lets users choose between **SMS** or **Email** to receive their 6-digit verification code. This applies to both the **Login/Register screen** and the **Post-Login Identity Verification screen**.

---

## Architecture Overview

```
┌──────────────────────────────────────────────────────────────┐
│                      XICAR Flutter App                       │
│                                                              │
│  ┌─────────────────┐         ┌──────────────────────────┐    │
│  │   Auth Screen    │         │  Phone Verification      │    │
│  │  (Login/Signup)  │         │  Screen (Post-Login)     │    │
│  └────────┬─────────┘         └───────────┬──────────────┘    │
│           │                               │                   │
│           ▼                               ▼                   │
│  ┌────────────────────────────────────────────────────────┐   │
│  │        OTP Method Chooser (Bottom Sheet)               │   │
│  │  ┌──────────────────┐  ┌────────────────────────────┐  │   │
│  │  │  📱 SMS           │  │  📧 Email                  │  │   │
│  │  │  Send to +63917…  │  │  Send to j***e@gmail.com   │  │   │
│  │  └──────────────────┘  └────────────────────────────┘  │   │
│  └────────────────────────────────────────────────────────┘   │
│           │                               │                   │
│           ▼                               ▼                   │
│  ┌─────────────────┐         ┌──────────────────────────┐    │
│  │ MoviderService   │         │  EmailOtpService         │    │
│  │ (SMS OTP)        │         │  (Email OTP)             │    │
│  └────────┬─────────┘         └───────────┬──────────────┘    │
└───────────┼───────────────────────────────┼──────────────────┘
            │                               │
            ▼                               ▼
   ┌─────────────────┐         ┌──────────────────────────┐
   │  OTP Backend     │         │  Email Backend            │
   │  (Render.com)    │         │  (Hostinger/PHPMailer)    │
   │  Node.js/Express │         │  PHP                      │
   │  Movider SMS API │         │  SMTP via smtp.hostinger  │
   └─────────────────┘         └──────────────────────────┘
```

---

## UI Design

### Bottom Sheet Chooser

When the user taps **"Get Code"** or **"Resend"**, a smooth **modal bottom sheet** slides up from the bottom with rounded corners:

```
╭──────────────────────────────────────────────╮
│               ─────  (handle)                │
│                                              │
│  Choose Verification Method                  │
│  How would you like to receive your          │
│  verification code?                          │
│                                              │
│  ┌──────────────────────────────────────┐    │
│  │  ┌────┐                            › │    │
│  │  │ 📱 │  SMS                         │    │
│  │  │    │  Send code to +639170****89  │    │
│  │  └────┘                              │    │
│  └──────────────────────────────────────┘    │
│                                              │
│  ┌──────────────────────────────────────┐    │
│  │  ┌────┐                            › │    │
│  │  │ 📧 │  Email                       │    │
│  │  │    │  Send code to j***e@gmail    │    │
│  │  └────┘                              │    │
│  └──────────────────────────────────────┘    │
│                                              │
╰──────────────────────────────────────────────╯
```

### Design Details

| Element | Specification |
|---------|--------------|
| **Bottom sheet** | `RoundedRectangleBorder`, top corners radius `20` |
| **Handle bar** | 40×4px, `Colors.grey[300]`, centered, radius `2` |
| **Title** | "Choose Verification Method", 20px bold, `Colors.black87` |
| **Subtitle** | "How would you like to receive...", 14px, `Colors.grey[600]` |
| **SMS tile icon** | `Icons.sms_outlined` in a 48×48 container, `Colors.green[600]` with 10% opacity background |
| **Email tile icon** | `Icons.email_outlined` in a 48×48 container, `Colors.blue[600]` with 10% opacity background |
| **Tile border** | `Colors.grey[300]`, radius `12` |
| **Chevron** | `Icons.chevron_right`, `Colors.grey[400]` |
| **Disabled state** | Background `Colors.grey[50]`, text/icon `Colors.grey[400]`, border `Colors.grey[200]` |
| **Tap feedback** | `InkWell` with `borderRadius: 12` ripple |
| **Spacing** | 24px top padding, 12px gap between tiles, 16px bottom |

### Method Tile Widget (`_buildOtpMethodTile`)

Each option is a reusable tile widget:

```dart
Widget _buildOtpMethodTile({
  required IconData icon,       // sms_outlined or email_outlined
  required Color iconColor,     // green[600] or blue[600]
  required String title,        // "SMS" or "Email"
  required String subtitle,     // "Send code to +63…" or "Send code to j***@…"
  required bool enabled,        // false if no phone/email
  required VoidCallback onTap,
})
```

**Layout:** Row → [Icon container] [16px gap] [Expanded title+subtitle column] [Chevron]

- Icon sits in a `48×48` rounded container with the icon color at 10% opacity
- Title is `16px w600`, subtitle is `13px` in grey
- Tapping a disabled tile shows an orange SnackBar: *"Please enter your phone number first."*

---

## Files Involved

### Flutter (App)

| File | Purpose |
|------|---------|
| `lib/screens/auth_screen.dart` | Login/Register screen with `_showOtpMethodChooser()`, `_buildOtpMethodTile()`, `_sendVerificationCode(method)` |
| `lib/screens/verification/phone_verification_screen.dart` | Post-login verification with `_showOtpMethodChooser()`, `_OtpMethodTile` widget, `_sendOtp(method)` |
| `lib/services/movider_service.dart` | SMS OTP — calls `OTP_BACKEND_URL/api/otp/send` and `/api/otp/verify` |
| `lib/services/email_otp_service.dart` | Email OTP — calls `EMAIL_BACKEND_URL/api/send-otp.php` and `/api/verify-otp.php` |
| `lib/config/api_config.dart` | Centralized API URLs + XOR-obfuscated API keys |

### Backend (SMS — Render.com)

| File | Purpose |
|------|---------|
| `Backend Folders/xicar-otp-backend/index.js` | Express.js server, Movider SMS API integration, in-memory OTP store |

### Backend (Email — Hostinger)

| File | Purpose |
|------|---------|
| `xicar-email-backend/api/send-otp.php` | Generate 6-digit OTP, store hashed, send branded HTML email via PHPMailer |
| `xicar-email-backend/api/verify-otp.php` | Validate OTP against stored hash, max 5 attempts, auto-delete on success |
| `xicar-email-backend/api/.htaccess` | Access control for PHP endpoints |

---

## Flow: Login with 2-Way OTP

```
User enters email + phone + password
          │
          ▼
    Taps "Get Code"
          │
          ▼
    Bottom sheet slides up
    ┌───────────────────┐
    │  SMS  │  Email    │
    └───┬───┴────┬──────┘
        │        │
        ▼        ▼
   MoviderService  EmailOtpService
   .sendCode()    .sendCode()
        │        │
        ▼        ▼
   OTP Backend   Email Backend
   (Render)      (Hostinger)
        │        │
        ▼        ▼
   SMS sent      Email sent
   to +63…       to user@…
          │
          ▼
   User enters 6-digit code
          │
          ▼
   Verify via same service
   (movider.verifyCode or emailOtp.verifyCode)
          │
          ▼
   ┌─── Verified? ───┐
   │ YES              │ NO
   ▼                  ▼
   Sign in with       Show error:
   email/password     "Invalid code"
   │
   ▼
   Firestore phone check
   (post-auth security)
   │
   ▼
   Navigate to /home
```

---

## Flow: Signup with 2-Way OTP

```
User fills registration form
(name, email, phone, password, profile photo)
          │
          ▼
    Taps "Get Code"
          │
          ▼
    Bottom sheet → choose SMS or Email
          │
          ▼
    OTP sent via chosen method
          │
          ▼
    User enters 6-digit code
          │
          ▼
    Verify code
          │
          ▼
    _createAccount()
    (Firebase Auth signup + Firestore user doc)
```

---

## Flow: Post-Login Verification

```
User logs in → navigated to verification screen
          │
          ▼
    Loads phone + email from Firestore
          │
          ▼
    Taps "Get Verification Code"
          │
          ▼
    Bottom sheet with masked info:
    ┌──────────────────────────┐
    │ SMS: +6391****89         │
    │ Email: e***s@gmail.com   │
    └──────────────────────────┘
          │
          ▼
    OTP sent → code entry → verify
          │
          ▼
    Stores lastVerificationMethod
    in Firestore user doc
          │
          ▼
    Navigates to home
```

---

## Security Features

| Feature | Details |
|---------|---------|
| **Rate limiting** | SMS: backend-enforced. Email: max 3 sends per IP per 60 seconds |
| **Cooldown timer** | 60-second cooldown in the app after each code send |
| **Hashed OTP storage** | Email OTP stored with `password_hash()` / `password_verify()` — raw code never stored |
| **Max attempts** | Email: 5 wrong attempts → OTP invalidated. SMS: 3 attempts |
| **Auto-expiry** | Both channels: 5-minute OTP expiry |
| **API key auth** | Both backends require `x-api-key` header |
| **XOR obfuscation** | API keys stored with XOR encoding in the Flutter app (not plaintext) |
| **Phone mismatch check** | After login, Firestore phone number is verified against the one used for OTP (sign out if mismatch) |
| **Masked display** | Post-login screen masks phone (`+6391****89`) and email (`e***s@gmail.com`) |

---

## API Key Management

```
API Keys stored in api_config.dart as XOR-encoded byte arrays:
  ├── OTP Key (SMS backend) — salt: XiCaR_OtP_2024!
  └── Email Key (Email backend) — salt: XiCaR_EmL_2026!

Decoded at runtime only when needed via:
  ├── ApiConfig.getOtpApiKey()
  └── ApiConfig.getEmailApiKey()
```

---

## Backend Endpoints

### SMS OTP (Render.com)

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/api/otp/send` | POST | Send SMS OTP via Movider |
| `/api/otp/verify` | POST | Verify SMS OTP code |
| `/api/otp/cancel` | POST | Cancel pending OTP |

### Email OTP (Hostinger)

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/api/send-otp.php` | POST | Generate & send email OTP via PHPMailer |
| `/api/verify-otp.php` | POST | Verify email OTP code |

---

## Email OTP Template

The email sent to users is a branded HTML email:

- **From:** `no-reply@xicar.net` ("XICAR Verification")
- **Subject:** "Your XICAR Verification Code"
- **Body:** Branded header with XICAR logo colors, large bold OTP code, 5-minute expiry warning, security note
- **Fallback:** Plain text version for email clients that don't support HTML
