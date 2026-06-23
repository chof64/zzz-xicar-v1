import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../config/api_config.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'ai_config.dart';

class XicarAIService {
  // Chat response with structured data
  static Future<Map<String, dynamic>> chat(String userMessage, {List<Map<String, String>>? chatHistory, String? userId}) async {
    try {
      // Get current user ID if not provided
      final currentUserId = userId ?? FirebaseAuth.instance.currentUser?.uid;
      
      // Build enhanced context with user data
      String enhancedContext = '';
      List<Map<String, dynamic>>? bookingCards;
      
      // 1. Check for booking history request
      if (isRequestingBookingHistory(userMessage)) {
        final bookings = await getUserBookings(currentUserId, limit: 10);
        bookingCards = bookings; // Return as structured data
        enhancedContext += '\n\n📋 USER REQUESTED BOOKING HISTORY: Found ${bookings.length} completed rides. Tell user you\'re showing their ride history cards below with options to view details or report issues.';
      }
      
      // 2. Check for specific booking ID
      final bookingId = extractBookingId(userMessage);
      if (bookingId != null) {
        final bookingData = await getBookingDetails(bookingId);
        if (bookingData != null) {
          enhancedContext += _formatBookingDetails(bookingData, bookingId);
        } else {
          enhancedContext += '\n\n⚠️ BOOKING NOT FOUND: User mentioned booking ID "$bookingId" but it doesn\'t exist in the system. Ask them to verify the ID.';
        }
      }
      
      // 3. Check for active ride request
      if (isRequestingActiveRide(userMessage)) {
        final activeBooking = await getActiveBooking(currentUserId);
        if (activeBooking != null) {
          enhancedContext += _formatActiveRide(activeBooking);
        } else {
          enhancedContext += '\n\n📍 NO ACTIVE RIDE: User has no ongoing rides at the moment.';
        }
      }
      
      // 4. Check for wallet balance request
      if (isRequestingWalletInfo(userMessage)) {
        final walletData = await getWalletBalance(currentUserId);
        enhancedContext += _formatWalletInfo(walletData);
      }
      
      // 5. Check for support ticket
      final ticketId = extractTicketId(userMessage);
      if (ticketId != null) {
        final ticketData = await getSupportTicket(ticketId);
        if (ticketData != null) {
          enhancedContext += _formatSupportTicket(ticketData, ticketId);
        } else {
          enhancedContext += '\n\n⚠️ TICKET NOT FOUND: Ticket ID "$ticketId" not found. Ask user to verify.';
        }
      }
      
      // 6. Check for all tickets request
      if (isRequestingAllTickets(userMessage)) {
        final tickets = await getAllUserTickets(currentUserId ?? '');
        enhancedContext += _formatAllTickets(tickets);
      }
      
      // 7. Check for report/dispute request
      if (isRequestingDispute(userMessage)) {
        enhancedContext += '\n\n🚨 DISPUTE REQUEST DETECTED: User wants to report/dispute a booking. Help them file a proper report with booking ID and issue description.';
      }
      
      // Build conversation context with enhanced data
      final conversationContext = _buildConversationContext(userMessage, chatHistory, enhancedContext: enhancedContext);
      
      // Prepare Vertex AI backend request
      final url = Uri.parse(XicarAIConfig.chatEndpoint);
      
      // Use unique session ID per call since Flutter sends full context each time.
      // Reusing session IDs causes Gemini to accumulate duplicate system prompts.
      final requestBody = {
        'message': conversationContext,
        'sessionId': '${currentUserId ?? 'anon'}_${DateTime.now().millisecondsSinceEpoch}',
      };

      // Make API call to Vertex AI backend
      final apiKey = await ApiConfig.getPaymentApiKey();
      debugPrint('🤖 [AI] Calling: ${url.toString()}');
      debugPrint('🤖 [AI] API key present: ${apiKey.isNotEmpty}');
      debugPrint('🤖 [AI] Message length: ${conversationContext.length}');
      debugPrint('🤖 [AI] Message preview: ${conversationContext.length > 200 ? conversationContext.substring(conversationContext.length - 200) : conversationContext}');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: json.encode(requestBody),
      );

      debugPrint('🤖 [AI] Response status: ${response.statusCode}');
      debugPrint('🤖 [AI] Response body (first 500): ${response.body.length > 500 ? response.body.substring(0, 500) : response.body}');
      if (response.statusCode != 200) {
        debugPrint('🤖 [AI] Error body: ${response.body}');
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // Extract AI response from Vertex AI backend
        final text = data['response'] ?? '';
        if (text.isNotEmpty) {
          return {
            'text': text.trim(),
            'bookingCards': bookingCards,
          };
        } else {
          debugPrint('🤖 [AI] Empty response from API');
          return {
            'text': _getFallbackResponseText(),
            'bookingCards': null,
          };
        }
      } else {
        return {
          'text': _getFallbackResponseText(),
          'bookingCards': null,
        };
      }
    } catch (e) {
      debugPrint('🤖 [AI] Exception: $e');
      return {
        'text': _getFallbackResponseText(),
        'bookingCards': null,
      };
    }
  }

  static String _buildConversationContext(String userMessage, List<Map<String, String>>? chatHistory, {String? enhancedContext}) {
    final buffer = StringBuffer();
    
    // Add system prompt
    buffer.writeln('${XicarAIConfig.systemPrompt}\n');
    buffer.writeln('---CONVERSATION START---\n');
    
    // Add enhanced context (booking data, wallet info, etc.)
    if (enhancedContext != null && enhancedContext.isNotEmpty) {
      buffer.writeln('===USER DATA RETRIEVED===');
      buffer.writeln(enhancedContext);
      buffer.writeln('===END USER DATA===\n');
    }
    
    // Add chat history (last 5 messages for context), filtering out fallback/error messages
    if (chatHistory != null && chatHistory.isNotEmpty) {
      final recentHistory = chatHistory.length > 5 
          ? chatHistory.sublist(chatHistory.length - 5)
          : chatHistory;
      
      for (final message in recentHistory) {
        final text = message['text'] ?? '';
        // Skip fallback/error messages to prevent AI from mimicking them
        if (text.contains('having a bit of trouble') || 
            text.contains('having trouble') ||
            text.contains('talk to a human agent') ||
            text.contains('couldn\'t fetch')) {
          continue;
        }
        final role = message['role'] == 'user' ? 'User' : 'XICAR AI';
        buffer.writeln('$role: $text\n');
      }
    }
    
    // Add current user message
    buffer.writeln('User: $userMessage\n');
    buffer.writeln('XICAR AI:');
    
    return buffer.toString();
  }

  static String _getFallbackResponseText() {
    return '''
I'm having a bit of trouble connecting right now. 😅

For immediate assistance, you can:
📞 Call us: +63 917 123 4567
📧 Email: support@xicar.com

Or would you like me to connect you with a human agent?
''';
  }

  // Analyze image with AI vision via Vertex AI backend
  static Future<String> analyzeImage(String base64Image, {List<Map<String, String>>? chatHistory, String? userCaption}) async {
    try {
      // Build prompt with optional user caption
      String promptText = '''
${XicarAIConfig.systemPrompt}

IMPORTANT IMAGE ANALYSIS RULES:
1. If the image shows XICAR-related content (app screens, bookings, receipts, driver info, maps, payment issues), help the user with their issue.
2. If the image contains inappropriate content (nudity, pornography, violence), respond: "⚠️ This type of content violates our policies. Continued sharing of inappropriate content may result in account suspension. How can I help you with XICAR services?"
3. If the image is completely unrelated to XICAR (food, random photos, memes), politely say: "I see you've shared an image, but it doesn't seem related to XICAR services. I'm here to help with ride bookings, payments, tracking, and support. How can I assist you today?"
4. If the image is unclear or you can't identify it, ask: "I'm having trouble viewing this image clearly. Could you describe what you need help with?"
''';

      // Add user caption if provided
      if (userCaption != null && userCaption.isNotEmpty) {
        promptText += '\n\nUser message: "$userCaption"\n\nNow analyze this image and respond to the user:';
      } else {
        promptText += '\n\nNow analyze this image:';
      }

      // Get current user ID for session
      final currentUserId = FirebaseAuth.instance.currentUser?.uid;
      
      // Call Vertex AI backend image endpoint
      final url = Uri.parse(XicarAIConfig.imageEndpoint);
      
      final requestBody = {
        'image': base64Image,
        'mimeType': 'image/jpeg',
        'prompt': promptText,
        'sessionId': currentUserId ?? 'anonymous_${DateTime.now().millisecondsSinceEpoch}',
      };

      final apiKey = await ApiConfig.getPaymentApiKey();
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'x-api-key': apiKey,
        },
        body: json.encode(requestBody),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final text = data['response'] ?? '';
        if (text.isNotEmpty) {
          return text.trim();
        } else {
          return 'I can see the image, but I\'m not sure how to help. Could you describe what you need assistance with?';
        }
      } else {
        return 'I\'m having trouble analyzing images right now. Could you describe your issue instead?';
      }
    } catch (e) {
      return 'I\'m having trouble analyzing images right now. Could you describe your issue instead?';
    }
  }

  // Agent transfer response
  static String getAgentTransferResponse() {
    return XicarAIConfig.agentTransferMessage;
  }

  // Check if message is requesting human agent
  static bool isRequestingAgent(String message) {
    final lowerMessage = message.toLowerCase();
    final agentKeywords = [
      'agent',
      'human',
      'person',
      'talk to someone',
      'speak to',
      'representative',
      'customer service',
      'tao', // Filipino for "person"
      'agent naman',
      'tao po',
    ];
    
    return agentKeywords.any((keyword) => lowerMessage.contains(keyword));
  }

  // Fetch support ticket from Firestore
  static Future<Map<String, dynamic>?> getSupportTicket(String ticketId) async {
    try {
      final doc = await FirebaseFirestore.instance.collection('contact_us').doc(ticketId).get();
      
      if (doc.exists) {
        return doc.data();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // Fetch all user support tickets
  static Future<List<Map<String, dynamic>>> getAllUserTickets(String userId) async {
    try {
      final querySnapshot = await FirebaseFirestore.instance
          .collection('contact_us')
          .where('userId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .limit(10) // Last 10 tickets
          .get();
      
      return querySnapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id; // Add document ID
        return data;
      }).toList();
    } catch (e) {
      return [];
    }
  }

  // Check if user is requesting to see all tickets
  static bool isRequestingAllTickets(String message) {
    final lowerMessage = message.toLowerCase();
    
    // Keywords that indicate requesting ALL tickets
    final allTicketsKeywords = [
      'all my ticket',
      'all ticket',
      'my tickets', // plural
      'show all ticket',
      'show my ticket', // "show my tickets"
      'list ticket',
      'list my ticket',
      'view ticket', // "view tickets" or "view my tickets"
      'get all ticket',
      'see all ticket',
      'ticket list',
      'lahat ng ticket', // Filipino
    ];
    
    // Check if message contains any of these keywords
    final containsKeyword = allTicketsKeywords.any((keyword) => lowerMessage.contains(keyword));
    
    // EXCLUDE if it's asking for a SPECIFIC ticket (has ticket ID pattern)
    final hasTicketId = extractTicketId(message) != null;
    
    // Return true only if asking for all tickets AND not specifying a ticket ID
    return containsKeyword && !hasTicketId;
  }

  // Extract ticket ID from message
  static String? extractTicketId(String message) {
    // Match patterns like: #ABC123, ticket ABC123, ID: ABC123, etc.
    final patterns = [
      RegExp(r'#([A-Za-z0-9]{10,30})'),  // #ticketID
      RegExp(r'ticket[:\s]+([A-Za-z0-9]{10,30})', caseSensitive: false),  // ticket: ABC123
      RegExp(r'ID[:\s]+([A-Za-z0-9]{10,30})', caseSensitive: false),  // ID: ABC123
      RegExp(r'\b([A-Za-z0-9]{20})\b'),  // Firestore doc IDs are exactly 20 chars
    ];
    
    for (final pattern in patterns) {
      final match = pattern.firstMatch(message);
      if (match != null) {
        return match.group(1);
      }
    }
    
    return null;
  }

  // ============ NEW ADVANCED FEATURES ============

  // Extract booking ID from message
  static String? extractBookingId(String message) {
    final patterns = [
      RegExp(r'booking[:\s]+([A-Za-z0-9]{15,30})', caseSensitive: false),
      RegExp(r'ride[:\s]+([A-Za-z0-9]{15,30})', caseSensitive: false),
      RegExp(r'order[:\s]+([A-Za-z0-9]{15,30})', caseSensitive: false),
      RegExp(r'#([A-Za-z0-9]{15,30})'),
      RegExp(r'\b([A-Za-z0-9]{20,28})\b'), // Firestore booking IDs
    ];
    
    for (final pattern in patterns) {
      final match = pattern.firstMatch(message);
      if (match != null) {
        return match.group(1);
      }
    }
    
    return null;
  }

  // Check if requesting booking history
  static bool isRequestingBookingHistory(String message) {
    final lowerMessage = message.toLowerCase();
    final keywords = [
      'my rides',
      'booking history',
      'ride history',
      'past trips',
      'previous rides',
      'recent rides',
      'all bookings',
      'show bookings',
      'list rides',
      'mga rides ko', // Filipino
      'history ng rides',
    ];
    
    return keywords.any((keyword) => lowerMessage.contains(keyword));
  }

  // Check if requesting active ride info
  static bool isRequestingActiveRide(String message) {
    final lowerMessage = message.toLowerCase();
    final keywords = [
      'where is my driver',
      'where\'s my driver',
      'track my ride',
      'current ride',
      'active ride',
      'ongoing ride',
      'driver location',
      'nasaan driver',
      'saan na driver',
    ];
    
    return keywords.any((keyword) => lowerMessage.contains(keyword));
  }

  // Check if requesting wallet info
  static bool isRequestingWalletInfo(String message) {
    final lowerMessage = message.toLowerCase();
    final keywords = [
      'wallet balance',
      'my balance',
      'how much money',
      'wallet',
      'credits',
      'load',
      'magkano balance',
      'pera ko',
    ];
    
    return keywords.any((keyword) => lowerMessage.contains(keyword));
  }

  // Check if requesting to file dispute/report
  static bool isRequestingDispute(String message) {
    final lowerMessage = message.toLowerCase();
    final keywords = [
      'report',
      'dispute',
      'complain',
      'complaint',
      'problem with',
      'issue with',
      'wrong fare',
      'overcharged',
      'reklamo',
      'problema sa',
    ];
    
    return keywords.any((keyword) => lowerMessage.contains(keyword));
  }

  // Fetch user's booking history
  static Future<List<Map<String, dynamic>>> getUserBookings(String? userId, {int limit = 10}) async {
    try {
      if (userId == null) return [];
      
      // Query without orderBy to avoid needing a composite index
      // Then sort client-side
      final querySnapshot = await FirebaseFirestore.instance
          .collection('bookings')
          .where('userId', isEqualTo: userId)
          .where('status', isEqualTo: 'completed')
          .limit(50)
          .get();
      
      final results = querySnapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();

      // Sort by completedAt descending client-side
      results.sort((a, b) {
        final aTime = a['completedAt'];
        final bTime = b['completedAt'];
        if (aTime == null && bTime == null) return 0;
        if (aTime == null) return 1;
        if (bTime == null) return -1;
        final aDate = aTime is Timestamp ? aTime.toDate() : DateTime.tryParse(aTime.toString()) ?? DateTime(2000);
        final bDate = bTime is Timestamp ? bTime.toDate() : DateTime.tryParse(bTime.toString()) ?? DateTime(2000);
        return bDate.compareTo(aDate);
      });

      return results.take(limit).toList();
    } catch (e) {
      // ignore: avoid_print
      print('getUserBookings error: $e');
      return [];
    }
  }

  // Get specific booking details
  static Future<Map<String, dynamic>?> getBookingDetails(String bookingId) async {
    try {
      final doc = await FirebaseFirestore.instance.collection('bookings').doc(bookingId).get();
      
      if (doc.exists) {
        final data = doc.data();
        data?['id'] = doc.id;
        return data;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // Get active booking
  static Future<Map<String, dynamic>?> getActiveBooking(String? userId) async {
    try {
      if (userId == null) return null;
      
      final querySnapshot = await FirebaseFirestore.instance
          .collection('bookings')
          .where('userId', isEqualTo: userId)
          .where('status', whereIn: ['inProgress', 'driverArrived', 'pickupConfirmed'])
          .limit(1)
          .get();
      
      if (querySnapshot.docs.isNotEmpty) {
        final data = querySnapshot.docs.first.data();
        data['id'] = querySnapshot.docs.first.id;
        return data;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  // Get wallet balance
  static Future<Map<String, dynamic>> getWalletBalance(String? userId) async {
    try {
      if (userId == null) {
        return {'balance': 0.0, 'error': 'No user logged in'};
      }
      
      final doc = await FirebaseFirestore.instance.collection('users').doc(userId).get();
      
      if (doc.exists) {
        final data = doc.data();
        return {
          'balance': data?['walletBalance'] ?? 0.0,
          'currency': 'PHP',
        };
      }
      return {'balance': 0.0};
    } catch (e) {
      return {'balance': 0.0, 'error': e.toString()};
    }
  }

  // Format specific booking details
  static String _formatBookingDetails(Map<String, dynamic> booking, String bookingId) {
    final buffer = StringBuffer();
    buffer.writeln('\n\n🔍 BOOKING DETAILS FOUND:');
    buffer.writeln('=' * 60);
    buffer.writeln('Booking ID: $bookingId');
    buffer.writeln('Status: ${booking['status'] ?? 'N/A'}');
    buffer.writeln('Date: ${booking['completedAt'] != null ? (booking['completedAt'] as Timestamp).toDate().toString().substring(0, 16) : 'N/A'}');
    buffer.writeln('');
    buffer.writeln('📍 Route:');
    buffer.writeln('  Pickup: ${booking['pickupLocation'] ?? 'N/A'}');
    buffer.writeln('  Destination: ${booking['destination'] ?? 'N/A'}');
    buffer.writeln('');
    buffer.writeln('💰 Fare Breakdown:');
    buffer.writeln('  Base Fare: ₱${booking['fareBreakdown']?['baseFare']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('  Distance Charges: ₱${booking['fareBreakdown']?['distanceCharges']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('  Time Charges: ₱${booking['fareBreakdown']?['timeCharges']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('  Commission Fee: ₱${booking['fareBreakdown']?['userBookingFee']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('  Tip: ₱${booking['tip']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('  TOTAL: ₱${booking['totalFare']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('');
    buffer.writeln('👤 Driver:');
    buffer.writeln('  Name: ${booking['riderName'] ?? 'N/A'}');
    buffer.writeln('  Rating: ${booking['riderRating']?.toStringAsFixed(1) ?? '0.0'}⭐');
    buffer.writeln('  Plate Number: ${booking['riderPlateNumber'] ?? 'N/A'}');
    buffer.writeln('  Driver ID: ${booking['riderId']?.substring(0, 12) ?? 'N/A'}...');
    buffer.writeln('');
    buffer.writeln('💳 Payment: ${booking['paymentMethod'] ?? 'N/A'}');
    buffer.writeln('=' * 60);
    return buffer.toString();
  }

  // Format active ride info
  static String _formatActiveRide(Map<String, dynamic> booking) {
    final buffer = StringBuffer();
    buffer.writeln('\n\n🚗 ACTIVE RIDE FOUND:');
    buffer.writeln('=' * 60);
    buffer.writeln('Status: ${booking['status'] ?? 'N/A'}');
    buffer.writeln('Booking ID: ${booking['id'] ?? 'N/A'}');
    buffer.writeln('');
    buffer.writeln('👤 Driver: ${booking['riderName'] ?? 'N/A'}');
    buffer.writeln('📞 Phone: ${booking['riderPhone'] ?? 'N/A'}');
    buffer.writeln('🚙 Vehicle: ${booking['riderCarModel'] ?? 'N/A'} (${booking['riderPlateNumber'] ?? 'N/A'})');
    buffer.writeln('⭐ Rating: ${booking['riderRating']?.toStringAsFixed(1) ?? '0.0'}');
    buffer.writeln('');
    buffer.writeln('📍 Pickup: ${booking['pickupLocation'] ?? 'N/A'}');
    buffer.writeln('📍 Destination: ${booking['destination'] ?? 'N/A'}');
    buffer.writeln('💰 Estimated Fare: ₱${booking['totalFare']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('=' * 60);
    return buffer.toString();
  }

  // Format wallet info
  static String _formatWalletInfo(Map<String, dynamic> walletData) {
    final buffer = StringBuffer();
    buffer.writeln('\n\n💰 WALLET INFORMATION:');
    buffer.writeln('=' * 60);
    buffer.writeln('Balance: ₱${walletData['balance']?.toStringAsFixed(2) ?? '0.00'}');
    buffer.writeln('Currency: ${walletData['currency'] ?? 'PHP'}');
    if (walletData['error'] != null) {
      buffer.writeln('⚠️ Note: ${walletData['error']}');
    }
    buffer.writeln('=' * 60);
    return buffer.toString();
  }

  // Format support ticket
  static String _formatSupportTicket(Map<String, dynamic> ticket, String ticketId) {
    final buffer = StringBuffer();
    buffer.writeln('\n\n🎫 SUPPORT TICKET FOUND:');
    buffer.writeln('=' * 60);
    buffer.writeln('Ticket ID: $ticketId');
    buffer.writeln('Category: ${ticket['category'] ?? 'N/A'}');
    buffer.writeln('Status: ${ticket['status'] ?? 'pending'}');
    buffer.writeln('Message: ${ticket['message'] ?? 'N/A'}');
    buffer.writeln('Created: ${ticket['createdAt'] != null ? (ticket['createdAt'] as Timestamp).toDate().toString().substring(0, 16) : 'N/A'}');
    buffer.writeln('Name: ${ticket['name'] ?? 'N/A'}');
    buffer.writeln('Email: ${ticket['email'] ?? 'N/A'}');
    buffer.writeln('Phone: ${ticket['phone'] ?? 'N/A'}');
    buffer.writeln('=' * 60);
    return buffer.toString();
  }

  // Format all tickets
  static String _formatAllTickets(List<Map<String, dynamic>> tickets) {
    if (tickets.isEmpty) {
      return '\n\n🎫 SUPPORT TICKETS: User has no support tickets.';
    }
    
    final buffer = StringBuffer();
    buffer.writeln('\n\n🎫 ALL SUPPORT TICKETS (${tickets.length} total):');
    buffer.writeln('=' * 60);
    
    for (int i = 0; i < tickets.length; i++) {
      final ticket = tickets[i];
      buffer.writeln('\n${i + 1}. Ticket ID: ${ticket['id'] ?? 'N/A'}');
      buffer.writeln('   Category: ${ticket['category'] ?? 'N/A'}');
      buffer.writeln('   Status: ${ticket['status'] ?? 'pending'}');
      buffer.writeln('   Created: ${ticket['createdAt'] != null ? (ticket['createdAt'] as Timestamp).toDate().toString().substring(0, 16) : 'N/A'}');
      buffer.writeln('   Issue: ${ticket['message']?.substring(0, 60) ?? 'N/A'}...');
    }
    
    buffer.writeln('=' * 60);
    return buffer.toString();
  }
}
