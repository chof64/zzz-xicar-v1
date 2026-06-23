import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class MoviderService {
  // OTP Backend URL
  static const String _baseUrl = ApiConfig.OTP_BACKEND_URL;

  // Send SMS verification code via backend
  Future<Map<String, dynamic>> sendVerificationCode(String phoneNumber) async {
    try {
      final apiKey = ApiConfig.getOtpApiKey();
      
      final response = await http.post(
        Uri.parse('$_baseUrl/api/otp/send'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'phoneNumber': phoneNumber,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return {'success': true, 'error': null};
        } else {
          return {'success': false, 'error': data['error'] ?? 'Failed to send OTP'};
        }
      } else {
        final errorData = jsonDecode(response.body);
        return {'success': false, 'error': errorData['error'] ?? 'Server error'};
      }
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // Verify the code via backend
  Future<bool> verifyCode(String phoneNumber, String code) async {
    try {
      final apiKey = ApiConfig.getOtpApiKey();
      
      final response = await http.post(
        Uri.parse('$_baseUrl/api/otp/verify'),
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
        print('📱 [MoviderService] Verify response: $data');
        return data['verified'] == true || data['success'] == true;
      } else {
        print('📱 [MoviderService] Verify HTTP Error: ${response.statusCode} - ${response.body}');
      }
      return false;
    } catch (e) {
      print('📱 [MoviderService] Verify Exception: $e');
      return false;
    }
  }

  // Cancel verification
  Future<void> cancelVerification(String phoneNumber) async {
    try {
      final apiKey = ApiConfig.getOtpApiKey();
      
      await http.post(
        Uri.parse('$_baseUrl/api/otp/cancel'),
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: jsonEncode({
          'phoneNumber': phoneNumber,
        }),
      );
    } catch (e) {
      // Silently ignore errors
    }
  }
}

