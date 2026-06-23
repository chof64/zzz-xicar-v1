import 'dart:math';

class SmartReplyService {
  static final _random = Random();

  /// Returns 2-4 contextual reply suggestions based on the last received
  /// message and current booking status.
  ///
  /// [lastMessageText] - text of the most recent message from the OTHER party
  /// [bookingStatus] - current booking lifecycle status
  /// [senderRole] - 'user' or 'driver' (who WE are)
  static List<String> getSuggestions({
    required String lastMessageText,
    required String bookingStatus,
    required String senderRole,
  }) {
    final text = lastMessageText.toLowerCase().trim();
    final isUser = senderRole == 'user';

    // Layer 1: Keyword matching on last message
    final matched = _matchKeywords(text, isUser);
    if (matched.isNotEmpty) return _pick(matched);

    // Layer 2: Booking status fallback
    final statusBased = _statusSuggestions(bookingStatus, isUser);
    if (statusBased.isNotEmpty) return _pick(statusBased);

    // Layer 3: Generic fallback
    return isUser
        ? ['Hello!', "I'm here", 'On my way down']
        : ['Hello!', 'On my way', "I'm nearby"];
  }

  static List<String> _pick(List<String> pool) {
    if (pool.length <= 3) return pool;
    final shuffled = List<String>.from(pool)..shuffle(_random);
    return shuffled.take(3).toList();
  }

  static List<String> _matchKeywords(String text, bool isUser) {
    // Greeting
    if (RegExp(r'\b(hello|hi|hey|kumusta|musta)\b').hasMatch(text) ||
        RegExp(r'good\s*(morning|afternoon|evening|day|pm|am)').hasMatch(text)) {
      return isUser
          ? ["Hi! I'm ready for pickup", 'Hello!', "I'm at the pickup point"]
          : ['Hello! On my way to you', "Hi! I'll be there shortly", 'Hello!'];
    }

    // Location / ETA queries
    if (RegExp(r'\b(where|nasaan|san ka|location|loc)\b').hasMatch(text) ||
        RegExp(r'\b(eta|how\s*(long|far|many\s*min))\b').hasMatch(text)) {
      return isUser
          ? ["I'm at the pickup point", 'Sending my pin now', "I'm waiting outside"]
          : ["On my way, almost there", 'About 3-5 minutes away', "I'm nearby already"];
    }

    // Arrival
    if (RegExp(r'\b(here|arrived|outside|nandito|andito|parked|naka-park)\b').hasMatch(text) ||
        RegExp(r'\bat\s*the\b').hasMatch(text)) {
      return isUser
          ? ['Coming out now!', 'I can see you', 'Give me 1 minute']
          : ['Great, come out when ready', "I'm in front", 'Take your time'];
    }

    // Wait / On the way
    if (RegExp(r'\b(wait|coming|on\s*my\s*way|almost|otw|minute|min|sec|hold\s*on|sandali|teka)\b').hasMatch(text)) {
      return isUser
          ? ['Okay, take your time', 'No rush!', "I'll wait here"]
          : ["Okay, I'll wait", 'No problem, take your time', "I'm parked here"];
    }

    // Thanks / Gratitude
    if (RegExp(r'\b(thank|thanks|thx|salamat|appreciate|great\s*(ride|service|driver))\b').hasMatch(text)) {
      return isUser
          ? ["You're welcome!", 'Thank you too!', 'Have a great day!']
          : ["You're welcome!", 'Thank you! Please rate 5 stars', 'Glad to help!'];
    }

    // Cancel intent
    if (RegExp(r"\b(cancel|cancelled|dont\s*need|don't\s*need|changed?\s*my\s*mind)\b").hasMatch(text)) {
      return isUser
          ? ['Okay, I understand', 'No problem', 'Sure, stay safe']
          : ['Understood', 'No problem, stay safe', 'Okay'];
    }

    // Traffic / Delays
    if (RegExp(r'\b(traffic|jam|stuck|slow|congestion|delay|trapik)\b').hasMatch(text)) {
      return isUser
          ? ['No worries, take your time', "Okay, I'll wait", 'Stay safe!']
          : ['Sorry for the delay', 'Heavy traffic here', "Will be there ASAP"];
    }

    // Problem / Wrong location
    if (RegExp(r'\b(wrong|different|not\s*here|problem|issue|mistake|lost|mali|di\s*ko)\b').hasMatch(text)) {
      return isUser
          ? ["Sorry, let me check the address", "I'll update my pin", 'Where exactly are you?']
          : ["What's the correct location?", 'Can you send your pin?', "I'll come to you"];
    }

    // Payment
    if (RegExp(r'\b(pay|cash|fare|money|change|exact|bayad|sukli|gcash|maya)\b').hasMatch(text)) {
      return isUser
          ? ['I have exact fare', "I'll pay via the app", 'Do you have change?']
          : ['Exact fare please', 'I have change', 'App payment is fine'];
    }

    // Route / Stop changes
    if (RegExp(r'\b(stop|different\s*route|change.*destination|drop\s*off|add\s*stop|daan)\b').hasMatch(text)) {
      return isUser
          ? ['Can we add a quick stop?', 'I need to change destination', 'One quick stop please']
          : ['Sure, no problem', 'Where should I stop?', 'Okay, updated'];
    }

    // Comfort
    if (RegExp(r'\b(ac|aircon|air\s*con|cold|hot|music|quiet|window|lamig|init)\b').hasMatch(text)) {
      return isUser
          ? ['Can you turn up the AC?', "It's fine, thanks!", 'A bit colder please']
          : ['Sure, adjusting now', 'Is that better?', 'Let me know if it\'s okay'];
    }

    // Car identification
    if (RegExp(r'\b(what\s*car|color|plate|vehicle|look\s*like|anong\s*sasakyan|find)\b').hasMatch(text)) {
      return isUser
          ? ['What color is your car?', "What's your plate number?", "I'll look for you"]
          : ["Check the app for my plate number", "I'm flashing my hazard lights", 'Look for me near the entrance'];
    }

    // Confirmation / OK
    if (RegExp(r'^(ok|okay|sure|sige|got\s*it|alright|roger|copy|noted|opo|ge)\b').hasMatch(text)) {
      return isUser
          ? ['Thanks!', 'See you!', 'Great']
          : ['See you!', 'Thanks!', 'On it'];
    }

    // Urgency
    if (RegExp(r'\b(hurry|rush|late|urgent|emergency|fast|asap|quickly|bilisan|dali)\b').hasMatch(text)) {
      return isUser
          ? ["I'm in a rush, please hurry", 'Taking the fastest route?', "Almost there?"]
          : ["On my way, going fast", "I'll take the fastest route", 'Almost there!'];
    }

    return [];
  }

  static List<String> _statusSuggestions(String status, bool isUser) {
    switch (status.toLowerCase()) {
      case 'accepted':
      case 'started':
      case 'scheduled_accepted':
        return isUser
            ? ['Where are you now?', 'How long until you arrive?', "I'm at the pickup point"]
            : ["On my way to you", "I'll be there in a few minutes", 'Are you at the pickup?'];
      case 'arrived':
        return isUser
            ? ["Coming out now!", 'I can see you', 'Where are you parked?']
            : ["I'm here, come out", "I'm at the pickup spot", 'Can you see the car?'];
      case 'picked_up':
      case 'in_progress':
        return isUser
            ? ['Thanks for the ride!', 'How long until we arrive?', 'Can we take a different route?']
            : ['Enjoy the ride!', 'Let me know if you need anything', 'Is the AC okay?'];
      case 'completed':
        return isUser
            ? ['Thanks for the ride!', 'Have a great day!', 'Great service!']
            : ['Thank you! Rate 5 stars please', 'Have a great day!', 'Thanks for riding with Xicar!'];
      default:
        return isUser
            ? ['Hello!', "I'm here", 'Where are you?']
            : ['Hello!', 'On my way', "I'm nearby"];
    }
  }
}
