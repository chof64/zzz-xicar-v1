import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

/// DEPRECATED: Use MoviderService instead.
/// Twilio credentials have been moved to the OTP backend.
/// This class is kept for backward compatibility but routes through the backend.
class TwilioService {
  // Send SMS verification code via backend
  Future<Map<String, dynamic>> sendVerificationCode(String phoneNumber) async {
    try {
      final apiKey = ApiConfig.getOtpApiKey();
      
      final response = await http.post(
        Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/send'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'phoneNumber': phoneNumber,
          'provider': 'twilio',
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return {'success': true, 'error': null};
        }
        return {'success': false, 'error': data['error'] ?? 'Failed to send OTP'};
      }
      return {'success': false, 'error': 'Server error'};
    } catch (e) {
      return {'success': false, 'error': 'Network error: $e'};
    }
  }

  // Verify SMS code via backend
  Future<bool> verifyCode(String phoneNumber, String code) async {
    try {
      final apiKey = ApiConfig.getOtpApiKey();
      
      final response = await http.post(
        Uri.parse('${ApiConfig.OTP_BACKEND_URL}/api/otp/verify'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'phoneNumber': phoneNumber,
          'code': code,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['verified'] == true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }
}