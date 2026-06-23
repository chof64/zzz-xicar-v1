# OTP Debug Code Reference

Code snippets to temporarily add back OTP debug logging for testing. **Remove before production.**

---

## Flutter — SMS OTP (`lib/services/movider_service.dart`)

Add after `final data = jsonDecode(response.body);` inside `sendVerificationCode()`:

```dart
// DEBUG: Log full response for testing — REMOVE before production!
print('🔑 [DEBUG] SMS OTP response: $data');
```

---

## Flutter — Email OTP (`lib/services/email_otp_service.dart`)

Add inside `if (data['success'] == true)` block in `sendVerificationCode()`:

```dart
// DEBUG: Log the OTP code for testing — REMOVE before production!
if (data['debug_code'] != null) {
  print('🔑 [DEBUG] Email OTP code: ${data['debug_code']}');
}
```

---

## SMS Backend (`Backend Folders/xicar-otp-backend/index.js`)

### Demo account response (~line 100):

```js
// Change:
return res.json({ success: true });
// To:
return res.json({ success: true, debug_code: DEMO_OTP }); // TODO: REMOVE before production!
```

### Movider response (~line 153):

```js
// Change:
return res.json({ success: true });
// To:
return res.json({ success: true, debug_code: otp }); // TODO: REMOVE before production!
```

---

## Email Backend (`xicar-email-backend/api/send-otp.php`)

Add `debug_code` to the success response (~line 246):

```php
// Change:
echo json_encode([
    'success'   => true,
    'message'   => 'OTP sent successfully',
    'expiresIn' => 300,
]);

// To:
echo json_encode([
    'success'   => true,
    'message'   => 'OTP sent successfully',
    'expiresIn' => 300,
    'debug_code' => $otp, // TODO: REMOVE before production!
]);
```

---

## Checklist Before Production

- [ ] Remove `debug_code` from `index.js` (2 places)
- [ ] Remove `debug_code` from `send-otp.php`
- [ ] Remove debug print from `movider_service.dart`
- [ ] Remove debug print from `email_otp_service.dart`
- [ ] Redeploy SMS backend to Render
- [ ] Redeploy Email backend to Hostinger
