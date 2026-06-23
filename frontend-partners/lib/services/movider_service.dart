import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';

class MoviderService {
  static const String _baseUrl = ApiConfig.OTP_BACKEND_URL;

  Future<Map<String, dynamic>> sendVerificationCode(String phoneNumber) async {
    try {
      final apiKey = ApiConfig.getOtpApiKey();
      print('[DEBUG OTP] baseUrl=$_baseUrl, apiKey=${apiKey.isEmpty ? "EMPTY" : "${apiKey.substring(0, 8)}..."}');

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
      print('[DEBUG OTP] status=${response.statusCode}, body=${response.body}');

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
        return data['verified'] == true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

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
