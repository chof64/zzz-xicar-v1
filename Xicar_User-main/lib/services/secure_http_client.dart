import 'package:http/http.dart' as http;

/// Secure HTTP client wrapper that adds the API key header
/// and validates requests go to trusted domains only.
class SecureHttpClient {
  /// Trusted backend domains — requests to other domains won't get the API key
  static const _trustedDomains = [
    'onrender.com',
    'xicar.net',
    'googleapis.com',
  ];

  /// Check if a URL is for a trusted backend
  static bool _isTrustedDomain(Uri uri) {
    return _trustedDomains.any((d) => uri.host.endsWith(d));
  }

  /// Make a GET request, automatically attaching API key for trusted domains
  static Future<http.Response> get(
    String url, {
    Map<String, String>? headers,
    String? apiKey,
  }) {
    final uri = Uri.parse(url);
    final allHeaders = <String, String>{...?headers};

    if (apiKey != null && apiKey.isNotEmpty && _isTrustedDomain(uri)) {
      allHeaders['x-api-key'] = apiKey;
    }

    return http.get(uri, headers: allHeaders);
  }

  /// Make a POST request, automatically attaching API key for trusted domains
  static Future<http.Response> post(
    String url, {
    Map<String, String>? headers,
    Object? body,
    String? apiKey,
  }) {
    final uri = Uri.parse(url);
    final allHeaders = <String, String>{...?headers};

    if (apiKey != null && apiKey.isNotEmpty && _isTrustedDomain(uri)) {
      allHeaders['x-api-key'] = apiKey;
    }

    return http.post(uri, headers: allHeaders, body: body);
  }
}
