import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

/// Service for sending and verifying OTP codes via email.
///
/// Backend: Hostinger PHP (PHPMailer via smtp.hostinger.com)
/// Endpoints:
///   POST /api/send-otp.php   — sends branded HTML email with 6-digit OTP
///   POST /api/verify-otp.php — verifies OTP (hashed, max 5 attempts, 5-min expiry)
class EmailOtpService {
  /// Send a 6-digit OTP to the user's email address.
  ///
  /// Returns `true` if the backend accepted the request (200/201).
  /// The backend generates the OTP, hashes it, and sends the email.
  static Future<bool> sendCode({required String email}) async {
    try {
      final apiKey = ApiConfig.getEmailApiKey();
      print('[DEBUG EMAIL OTP] url=${ApiConfig.EMAIL_BACKEND_URL}/api/send-otp.php, apiKey=${apiKey.isEmpty ? "EMPTY" : "${apiKey.substring(0, 8)}..."}');
      final response = await http.post(
        Uri.parse('${ApiConfig.EMAIL_BACKEND_URL}/api/send-otp.php'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'to': email,
        }),
      );
      print('[DEBUG EMAIL OTP] status=${response.statusCode}, body=${response.body}');

      final data = jsonDecode(response.body);

      if (response.statusCode == 200 || response.statusCode == 201) {
        return data['success'] == true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Verify the OTP code the user entered.
  ///
  /// Returns `true` if the code is valid.
  static Future<bool> verifyCode({
    required String email,
    required String code,
  }) async {
    try {
      final apiKey = ApiConfig.getEmailApiKey();
      final response = await http.post(
        Uri.parse('${ApiConfig.EMAIL_BACKEND_URL}/api/verify-otp.php'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'email': email,
          'code': code,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return data['success'] == true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Mask an email for UI display: "j***e@gmail.com"
  static String maskEmail(String email) {
    final parts = email.split('@');
    if (parts.length != 2) return email;
    final name = parts[0];
    final domain = parts[1];
    if (name.length <= 2) {
      return '${name[0]}***@$domain';
    }
    return '${name[0]}***${name[name.length - 1]}@$domain';
  }
}
