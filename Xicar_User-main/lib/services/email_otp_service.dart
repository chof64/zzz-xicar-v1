import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

/// Service for sending and verifying OTP codes via Email
/// Uses the XICAR Email Backend (Hostinger PHPMailer)
class EmailOtpService {
  // Email Backend URL (from .env via dart-define)
  static const String _baseUrl = ApiConfig.EMAIL_BACKEND_URL;

  /// Send OTP verification code to the given email address
  Future<Map<String, dynamic>> sendVerificationCode(String email, {String? userName}) async {
    try {
      final apiKey = ApiConfig.getEmailApiKey();

      final response = await http.post(
        Uri.parse('$_baseUrl/api/send-otp.php'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'to': email,
          if (userName != null) 'userName': userName,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return {'success': true, 'expiresIn': data['expiresIn'] ?? 300, 'error': null};
        } else {
          return {'success': false, 'error': data['error'] ?? 'Failed to send OTP'};
        }
      } else if (response.statusCode == 429) {
        return {'success': false, 'error': 'Too many requests. Please wait before trying again.'};
      } else {
        final errorData = jsonDecode(response.body);
        return {'success': false, 'error': errorData['error'] ?? 'Server error'};
      }
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Verify the OTP code entered by the user
  Future<bool> verifyCode(String email, String code) async {
    try {
      final apiKey = ApiConfig.getEmailApiKey();

      final response = await http.post(
        Uri.parse('$_baseUrl/api/verify-otp.php'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'email': email,
          'code': code,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print('📧 [EmailOtpService] Verify response: $data');
        return data['verified'] == true || data['success'] == true; // Sometimes backends use 'success' instead of 'verified'
      } else {
        print('📧 [EmailOtpService] Verify HTTP Error: ${response.statusCode} - ${response.body}');
      }
      return false;
    } catch (e) {
      print('📧 [EmailOtpService] Verify Exception: $e');
      return false;
    }
  }
}
