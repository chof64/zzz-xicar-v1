/// Configuration file for XICAR Driver App
/// 
/// Update these values based on your deployment environment
library;

import 'config/api_config.dart';

class AppConfig {
  // Google Maps Backend URL (for maps, directions, static maps)
  static String get MAPS_BACKEND_URL => ApiConfig.MAPS_BACKEND_URL;
  
  // Xendit Payment Gateway Backend URL (for wallet top-up payments)
  static String get XENDIT_BACKEND_URL => ApiConfig.PAYMENT_BACKEND_URL;
  
  // Payment Configuration
  static const double MIN_TOPUP_AMOUNT = 50.00;
  static const double MIN_WITHDRAWAL_AMOUNT = 100.00;
  
  // App Information
  static const String APP_NAME = 'XICAR Driver';
  static const String APP_VERSION = '1.0.0';
  
  // Support Contact
  static const String SUPPORT_EMAIL = 'support@xicar.com';
  static const String SUPPORT_PHONE = '+639000000000';
}
