# API Key Security Implementation

## Overview

All API keys have been removed from client-side source code to prevent extraction from the compiled app binary. Two different strategies are used depending on whether the user is authenticated.

---

## 1. Payment API Key (Firestore Runtime Fetch)

**Strategy:** Fetched from Firestore at runtime, cached for 30 minutes.

**Why Firestore?** Payment endpoints are only used by authenticated users, so Firestore security rules protect the key.

### Setup

1. Go to **Firebase Console → Firestore**
2. Create collection: `ApiKeys`
3. Create document: `keys`
4. Add field: `paymentApiKey` = `<your Xendit API key>`

### How It Works

```
┌──────────────┐     Auth required      ┌──────────────────┐
│  Flutter App  │ ───────────────────▶   │ Firestore         │
│              │ ◀─────────────────────  │ ApiKeys/keys      │
│  (cached     │   paymentApiKey         │                   │
│   30 min)    │                         └──────────────────┘
└──────┬───────┘
       │ x-api-key header
       ▼
┌──────────────────────────────┐
│ xicar-payment-backend        │
│ (Render)                     │
└──────────────────────────────┘
```

### Files

- **`lib/config/api_config.dart`** — `getPaymentApiKey()` fetches from Firestore with 30-min cache
- **`lib/services/booking_service.dart`** — auto-refund uses `await ApiConfig.getPaymentApiKey()`
- **`lib/services/withdrawal_service.dart`** — withdraw/channels use `await ApiConfig.getPaymentApiKey()`
- **`lib/screens/top_up_screen.dart`** — top-up uses `await ApiConfig.getPaymentApiKey()`
- **`lib/main.dart`** — 3 payment HTTP calls use `await ApiConfig.getPaymentApiKey()`

### Firestore Rule

```
match /ApiKeys/{document} {
  allow read: if request.auth != null;
  allow write: if false;
}
```

Only authenticated users can read. Nobody can write (manage keys via Firebase Console only).

---

## 2. OTP API Key (XOR Obfuscation)

**Strategy:** XOR-encoded in source code, decoded at runtime.

**Why not Firestore?** Users are **not authenticated** when sending OTP (it's part of the login/registration flow), so Firestore security rules can't protect the key.

### How It Works

The API key is XOR'd with a salt string and stored as an integer array. At runtime, the app XOR-decodes it back to the original key. This prevents the key from appearing as a plain string in the compiled binary.

```
Original Key: 84feba0a05d58c9d07ce66ba7ef3651e3ab5dc30...
Salt:         XiCaR_OtP_2024!
              ↓ XOR each character
Stored As:    [96, 93, 37, 4, 48, 62, 127, 21, ...]
              ↓ XOR decode at runtime
Result:       84feba0a05d58c9d07ce66ba7ef3651e3ab5dc30...
```

### Code in `api_config.dart`

```dart
static const List<int> _otpKeyData = [
  96, 93, 37, 4, 48, 62, 127, 21, 96, 106, 86, 5, 10, 87, 24, 60,
  89, 116, 2, 55, 105, 121, 22, 49, 104, 87, 86, 1, 2, 20, 105, 12,
  112, 0, 48, 106, 43, 23, 99, 111, 5, 8, 4, 12, 64, 58, 91, 116,
  2, 96, 60, 118, 77, 105, 58, 6, 9, 11, 86, 23, 110, 10, 112, 83,
];
static const String _otpSalt = 'XiCaR_OtP_2024!';

static String _decodeOtpKey() {
  final saltUnits = _otpSalt.codeUnits;
  return String.fromCharCodes(
    List.generate(
      _otpKeyData.length,
      (i) => _otpKeyData[i] ^ saltUnits[i % saltUnits.length],
    ),
  );
}

static String getOtpApiKey() {
  return _decodeOtpKey();
}
```

### Key Differences from Payment Key

| | Payment API Key | OTP API Key |
|---|---|---|
| **Storage** | Firestore `ApiKeys/keys` | XOR-encoded in source |
| **Fetch method** | `async` (network call) | Synchronous (decode) |
| **Auth required** | Yes | No |
| **Protection level** | Strong (server-side) | Obfuscated (no plain string in binary) |

### Files

- **`lib/config/api_config.dart`** — `getOtpApiKey()` returns XOR-decoded key (synchronous)
- **`lib/services/movider_service.dart`** — sends OTP via `ApiConfig.getOtpApiKey()`
- **`lib/services/twilio_service.dart`** — (deprecated) also uses `ApiConfig.getOtpApiKey()`

### Backend

- **URL:** `https://xicar-movider.onrender.com`
- **Env var:** `OTP_API_KEY` must match the decoded key
- **Endpoints:** `/api/otp/send`, `/api/otp/verify`, `/api/otp/cancel`

---

## How to Rotate Keys

### Payment API Key
1. Generate a new key
2. Update Firestore: `ApiKeys/keys` → `paymentApiKey` field
3. Update Render env var on `xicar-payment-backend`
4. No app update needed (fetched at runtime)

### OTP API Key
1. Generate a new key
2. Run the XOR encoding script:
   ```python
   key = 'YOUR_NEW_KEY_HERE'
   salt = 'XiCaR_OtP_2024!'
   result = [ord(k) ^ ord(salt[i % len(salt)]) for i, k in enumerate(key)]
   print(result)
   ```
3. Update `_otpKeyData` array in `api_config.dart`
4. Update Render env var `OTP_API_KEY` on `xicar-movider`
5. **Requires app update** (new binary)

---

## Security Notes

- **XOR obfuscation is not encryption.** A determined attacker with reverse-engineering tools could still extract the key. However, it prevents casual discovery via string searches in the APK/IPA.
- The OTP backend also has **rate limiting** (max 5 attempts per phone number) as an additional safeguard.
- For maximum security, consider adding **Firebase App Check** to validate that requests come from your genuine app.
