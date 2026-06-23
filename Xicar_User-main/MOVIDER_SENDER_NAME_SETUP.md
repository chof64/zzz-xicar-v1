# Movider SMS — Custom Sender Name "XICAR"

## Problem

When using Movider's **Verify API** (`/v1/verify`), the SMS sender name shows as **"M-one"** (Movider's default). There is no way to customize the sender name with the Verify API.

## Solution

Switched from the **Verify API** to the **SMS API** (`/v1/sms`), which supports a `from` parameter for custom sender names. OTP generation and verification are now handled locally in the app.

---

## What Changed

### Before (Verify API — no custom sender)

```dart
// Movider Verify API — sender always shows "M-one"
final url = Uri.parse('https://api.movider.co/v1/verify');

final response = await http.post(
  url,
  headers: {'Content-Type': 'application/x-www-form-urlencoded'},
  body: {
    'api_key': _apiKey,
    'api_secret': _apiSecret,
    'to': formattedPhone,
  },
);
```

- Movider generates and sends the OTP internally
- Movider verifies the code via `/v1/verify/check`
- **No control over sender name** — always shows "M-one"

### After (SMS API — sender shows "XICAR")

```dart
// Movider SMS API — sender shows "XICAR"
final url = Uri.parse('https://api.movider.co/v1/sms');

final response = await http.post(
  url,
  headers: {'Content-Type': 'application/x-www-form-urlencoded'},
  body: {
    'api_key': _apiKey,
    'api_secret': _apiSecret,
    'to': formattedPhone,
    'from': 'XICAR',  // <-- This sets the sender name
    'text': 'Your XICAR verification code is: $otpCode. Valid for 5 minutes.',
  },
);
```

- App generates a 6-digit OTP locally
- SMS API sends it with `from: 'XICAR'`
- App stores the OTP in SharedPreferences and verifies it locally

---

## Key Code Reference

### OTP Generation

```dart
String _generateOtp() {
  final random = Random();
  return (100000 + random.nextInt(900000)).toString();
}
```

### Storing OTP Locally (SharedPreferences)

```dart
Future<void> _storeOtpCode(String phoneNumber, String code) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('verify_code_$phoneNumber', code);
  // OTP expires in 5 minutes
  final expiry = DateTime.now().add(Duration(minutes: 5)).millisecondsSinceEpoch;
  await prefs.setInt('verify_expiry_$phoneNumber', expiry);
}
```

### Sending SMS with XICAR Sender

```dart
final otpCode = _generateOtp();

final response = await http.post(
  Uri.parse('https://api.movider.co/v1/sms'),
  headers: {'Content-Type': 'application/x-www-form-urlencoded'},
  body: {
    'api_key': _apiKey,
    'api_secret': _apiSecret,
    'to': formattedPhone,
    'from': 'XICAR',
    'text': 'Your XICAR verification code is: $otpCode. Valid for 5 minutes.',
  },
);

if (response.statusCode == 200 || response.statusCode == 201) {
  await _storeOtpCode(phoneNumber, otpCode);
}
```

### Verifying OTP Locally

```dart
Future<bool> verifyCode(String phoneNumber, String code) async {
  final storedCode = await _getStoredOtpCode(phoneNumber);

  if (storedCode == null) {
    return false; // Expired or not found
  }

  if (code == storedCode) {
    await _clearRequestId(phoneNumber); // Clean up
    return true;
  }

  return false;
}
```

### Expiry Check

```dart
Future<String?> _getStoredOtpCode(String phoneNumber) async {
  final prefs = await SharedPreferences.getInstance();
  final expiry = prefs.getInt('verify_expiry_$phoneNumber') ?? 0;
  if (DateTime.now().millisecondsSinceEpoch > expiry) {
    await _clearRequestId(phoneNumber); // Expired
    return null;
  }
  return prefs.getString('verify_code_$phoneNumber');
}
```

---

## Demo Account (App Store Review)

A hardcoded demo account bypasses SMS sending for Apple App Review:

```dart
// In sendVerificationCode:
if (phoneNumber == '+639171234567') {
  await _storeOtpCode(phoneNumber, '123456');
  return {'success': true, 'error': null};
}

// In verifyCode:
if (phoneNumber == '+639171234567' && code == '123456') {
  return true;
}
```

---

## Summary

| Aspect | Before (Verify API) | After (SMS API) |
|---|---|---|
| Endpoint | `/v1/verify` | `/v1/sms` |
| Sender Name | "M-one" (fixed) | "XICAR" (custom) |
| OTP Generation | Movider handles it | App generates locally |
| OTP Storage | Movider stores it | SharedPreferences |
| OTP Verification | `/v1/verify/check` | Local comparison |
| OTP Expiry | Movider default | 5 minutes (app-controlled) |
| SMS Message | Movider template | Fully customizable |

**File modified:** `lib/services/movider_service.dart`
