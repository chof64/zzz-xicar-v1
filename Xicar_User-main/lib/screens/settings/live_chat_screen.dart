import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:async';
import '../../services/xicar_ai/ai_service.dart';

class LiveChatScreen extends StatefulWidget {
  static bool isOpen = false; // Track if live chat screen is visible
  const LiveChatScreen({super.key});

  @override
  State<LiveChatScreen> createState() => _LiveChatScreenState();
}

class _LiveChatScreenState extends State<LiveChatScreen> with TickerProviderStateMixin {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];
  final List<Map<String, String>> _chatHistory = []; // For AI context
  final ImagePicker _imagePicker = ImagePicker();
  bool _isTyping = false;
  bool _isAgentMode = false; // Track if user is waiting for agent
  bool _agentRequested = false; // Track agent request in Firestore
  bool _agentAccepted = false; // Track if agent accepted the request
  bool _isUploadingImage = false;
  Timer? _inactivityTimer; // Timer for auto-closing chat after 5 minutes
  String? _currentChatDocId; // Current active chat document ID
  int _lastSyncedMessageCount = 0; // Track last synced message count from Firestore
  StreamSubscription? _chatListenerSubscription; // Firestore listener subscription
  bool _isChatClosing = false; // Guard flag to prevent listener from re-adding messages during close

  @override
  void initState() {
    super.initState();
    LiveChatScreen.isOpen = true;
    _loadChatHistory();
    _listenToAgentRequestStatus();
    _startInactivityTimer();
  }

  @override
  void dispose() {
    LiveChatScreen.isOpen = false;
    _messageController.dispose();
    _scrollController.dispose();
    _inactivityTimer?.cancel();
    _chatListenerSubscription?.cancel();
    super.dispose();
  }

  // Start or reset the 5-minute inactivity timer
  void _startInactivityTimer() {
    _inactivityTimer?.cancel();
    
    _inactivityTimer = Timer(const Duration(minutes: 5), () {
      if (mounted) {
        _autoCloseChat();
      }
    });
  }

  // Auto-close chat after 5 minutes of inactivity
  Future<void> _autoCloseChat() async {
    if (_messages.isEmpty) return; // Don't close if no messages
    
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Set guard flag FIRST to prevent listener from re-adding messages
    _isChatClosing = true;

    // Cancel the Firestore listener to prevent race conditions
    await _chatListenerSubscription?.cancel();
    _chatListenerSubscription = null;
    
    // Close ALL active chat docs for this user (not just _currentChatDocId)
    await _closeAllActiveChats(user.uid, 'Inactivity - 5 minutes');
    
    // Create support ticket from conversation
    await _createTicketFromConversation();
    
    // Clear current chat doc ID
    _currentChatDocId = null;
    
    // Clear chat
    setState(() {
      _messages.clear();
      _chatHistory.clear();
      _isAgentMode = false;
      _agentRequested = false;
      _agentAccepted = false;
      _lastSyncedMessageCount = 0;
    });
    
    // Clear saved chat
    final prefs = await SharedPreferences.getInstance();
    final chatKey = 'chat_${user.uid}';
    await prefs.remove(chatKey);
    
    // Show notification
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Chat session closed due to inactivity. A support ticket has been created.'),
          backgroundColor: Colors.orange[600],
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 4),
        ),
      );
      
      // Add welcome message again
      _addWelcomeMessage();
    }

    // Reset guard flag and re-establish listener for new sessions
    _isChatClosing = false;
    _listenToAgentRequestStatus();
  }

  // Close all active (non-closed) chat documents for a user
  Future<void> _closeAllActiveChats(String userId, String reason) async {
    try {
      final activeChats = await FirebaseFirestore.instance
          .collection('liveChat')
          .where('userId', isEqualTo: userId)
          .where('isClosed', isEqualTo: false)
          .get();

      for (final doc in activeChats.docs) {
        await doc.reference.update({
          'isClosed': true,
          'closedAt': FieldValue.serverTimestamp(),
          'closedReason': reason,
        });
      }
      
    } catch (e) {
    }
  }

  // Create a support ticket from the conversation
  Future<void> _createTicketFromConversation() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _messages.isEmpty) return;
    
    try {
      // Get conversation summary (last few messages)
      String conversationSummary = '';
      int messagesToInclude = _messages.length > 10 ? 10 : _messages.length;
      
      for (int i = _messages.length - messagesToInclude; i < _messages.length; i++) {
        final msg = _messages[i];
        conversationSummary += '${msg.isUser ? "User" : "AI"}: ${msg.text}\n';
      }
      
      // Create ticket in Firestore
      await FirebaseFirestore.instance.collection('contact_us').add({
        'userId': user.uid,
        'email': user.email ?? 'No email',
        'issueType': 'Auto-closed Chat Session',
        'description': 'Chat session auto-closed after 5 minutes of inactivity.\n\nConversation Summary:\n$conversationSummary',
        'createdAt': FieldValue.serverTimestamp(),
        'status': 'pending',
        'autoGenerated': true,
      });
      
    } catch (e) {
    }
  }

  // Clear chat and create ticket with incremented ID
  Future<void> _clearChatAndCreateTicket() async {
    // Show confirmation dialog first
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Container(
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.blue.shade50, Colors.white],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.archive_outlined,
                    size: 48,
                    color: Colors.blue.shade700,
                  ),
                ),
                SizedBox(height: 20),
                
                // Title
                Text(
                  'Close This Chat?',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                SizedBox(height: 12),
                
                // Description
                Text(
                  'This conversation will be saved to your chat history. A support ticket will be created for follow-up.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey.shade700,
                    height: 1.4,
                  ),
                ),
                SizedBox(height: 24),
                
                // Buttons
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Colors.grey.shade300),
                          ),
                        ),
                        child: Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 16,
                            color: Colors.grey.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.shade600,
                          padding: EdgeInsets.symmetric(vertical: 14),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          'Close Chat',
                          style: TextStyle(
                            fontSize: 16,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    
    // If user cancelled, return
    if (confirm != true) return;
    
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    
    try {
      // 0. Set guard flag and cancel listener FIRST to prevent race conditions
      _isChatClosing = true;
      await _chatListenerSubscription?.cancel();
      _chatListenerSubscription = null;

      // 1. Create ticket from current conversation (if there are messages)
      if (_messages.isNotEmpty) {
        await _createTicketFromConversation();
      }
      
      // 2. Close ALL active chats for this user (handles null _currentChatDocId too)
      await _closeAllActiveChats(user.uid, 'User closed chat');
      
      // 3. Clear current chat doc ID so a new one will be created
      _currentChatDocId = null;
      
      // 4. Clear local UI and reset state
      setState(() {
        _messages.clear();
        _chatHistory.clear();
        _isAgentMode = false;
        _agentRequested = false;
        _agentAccepted = false;
        _lastSyncedMessageCount = 0;
      });
      
      // 5. Clear local storage
      final prefs = await SharedPreferences.getInstance();
      final chatKey = 'chat_${user.uid}';
      await prefs.remove(chatKey);
      
      // 6. Reset guard flag and re-establish listener for new sessions
      _isChatClosing = false;
      _listenToAgentRequestStatus();

      // 7. Show welcome message for new session
      setState(() {
        _addBotMessage(
          'Previous chat has been saved! 🎉\n\nHow can I help you today?',
          isWelcome: true,
        );
      });
      
      // 8. Restart inactivity timer for new session
      _startInactivityTimer();
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 12),
              Text('Chat closed and saved to history'),
            ],
          ),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      
    } catch (e) {
      // Reset guard flag even on error
      _isChatClosing = false;
      _listenToAgentRequestStatus();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.error_outline, color: Colors.white),
              SizedBox(width: 12),
              Text('Error closing chat. Please try again.'),
            ],
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }
  }

  // Load chat history from SharedPreferences (local cache)
  Future<void> _loadChatHistory() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        _addWelcomeMessage();
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final chatKey = 'chat_${user.uid}';
      final chatJson = prefs.getString(chatKey);

      if (chatJson != null) {
        final List<dynamic> chatData = json.decode(chatJson);
        
        setState(() {
          for (var msg in chatData) {
            // Convert ticket cards ISO strings back to Timestamps
            List<Map<String, dynamic>>? deserializedTickets;
            if (msg['ticketCards'] != null) {
              deserializedTickets = (msg['ticketCards'] as List).map((ticket) {
                final Map<String, dynamic> deserialized = Map.from(ticket);
                // Convert ISO string back to Timestamp
                if (deserialized['createdAt'] is String) {
                  final dateTime = DateTime.parse(deserialized['createdAt']);
                  deserialized['createdAt'] = Timestamp.fromDate(dateTime);
                }
                return deserialized;
              }).toList();
            }
            
            // Convert booking cards ISO strings back to Timestamps
            List<Map<String, dynamic>>? deserializedBookings;
            if (msg['bookingCards'] != null) {
              deserializedBookings = (msg['bookingCards'] as List).map((booking) {
                final Map<String, dynamic> deserialized = Map.from(booking);
                // Convert ISO string back to Timestamp
                if (deserialized['completedAt'] is String) {
                  final dateTime = DateTime.parse(deserialized['completedAt']);
                  deserialized['completedAt'] = Timestamp.fromDate(dateTime);
                }
                return deserialized;
              }).toList();
            }
            
            _messages.add(ChatMessage(
              text: msg['text'] ?? '',
              isUser: msg['isUser'] ?? false,
              timestamp: DateTime.parse(msg['timestamp']),
              imageUrl: msg['imageUrl'],
              suggestions: msg['suggestions'] != null 
                  ? List<String>.from(msg['suggestions'])
                  : [],
              ticketCards: deserializedTickets,
              bookingCards: deserializedBookings,
            ));
            
            // Add to chat history for AI context
            if (msg['isUser'] && msg['text'].isNotEmpty) {
              _chatHistory.add({'role': 'user', 'text': msg['text']});
            } else if (!msg['isUser']) {
              _chatHistory.add({'role': 'assistant', 'text': msg['text']});
            }
          }
        });
        _scrollToBottom();
      } else {
        _addWelcomeMessage();
      }
      
      // Check agent request status from Firestore (query active chats by userId)
      final activeChatQuery = await FirebaseFirestore.instance
          .collection('liveChat')
          .where('userId', isEqualTo: user.uid)
          .where('isClosed', isEqualTo: false)
          .limit(1)
          .get();
      
      if (activeChatQuery.docs.isNotEmpty) {
        final doc = activeChatQuery.docs.first;
        _currentChatDocId = doc.id;
        final agentRequested = doc.data()['agentRequested'] ?? false;
        if (mounted) {
          setState(() {
            _agentRequested = agentRequested;
            _isAgentMode = agentRequested;
          });
        }
      }
    } catch (e) {
      _addWelcomeMessage();
    }
  }

  void _addWelcomeMessage() {
    _addBotMessage(
      'Hello! 👋 Welcome to XICAR Support.\n\nI\'m XICAR AI, your intelligent assistant. Here are some frequently asked questions, or type anything to get started!',
      isWelcome: true,
      suggestions: [
        '📱 How to create account',
        '🔐 Reset password',
        '💰 Fare rates',
        '💳 Payment methods',
        '📧 Contact support',
        '👤 Talk to Agent',
      ],
    );
  }

  // Listen to agentRequested field changes
  void _listenToAgentRequestStatus() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Cancel any existing subscription first
    _chatListenerSubscription?.cancel();

    // Listen to active (not closed) chats for this user
    _chatListenerSubscription = FirebaseFirestore.instance
        .collection('liveChat')
        .where('userId', isEqualTo: user.uid)
        .where('isClosed', isEqualTo: false)
        .snapshots()
        .listen((snapshot) {
      // Guard: don't process if chat is being closed
      if (_isChatClosing) return;

      if (snapshot.docs.isNotEmpty) {
        final chatDoc = snapshot.docs.first;
        final chatData = chatDoc.data();
        final agentRequested = chatData['agentRequested'] ?? false;
        final agentAccepted = chatData['agentAccepted'] ?? false;
        final messages = chatData['messages'] as List<dynamic>? ?? [];
        
        // Update current chat doc ID
        if (_currentChatDocId != chatDoc.id) {
          _currentChatDocId = chatDoc.id;
          _lastSyncedMessageCount = 0; // Reset counter for new chat
        }
        
        // Sync messages from Firestore (for agent replies)
        if (messages.length > _lastSyncedMessageCount) {
          // New message(s) arrived
          for (int i = _lastSyncedMessageCount; i < messages.length; i++) {
            final msg = messages[i];
            final isUser = msg['isUser'] as bool? ?? false;
            final text = msg['text'] as String? ?? '';
            final imageUrl = msg['imageUrl'] as String?; // CSR-sent image
            final timestamp = (msg['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now();
            
            // Skip the auto-generated "agent joined" message
            if (text.contains('has joined the chat!')) {
              continue;
            }
            
            // Only add if not from user (agent/AI messages)
            if (!isUser) {
              // Check if message already exists in local list — match on
              // imageUrl too so that an agent image and a future text reply
              // with identical placeholder text don't collide.
              bool alreadyExists = _messages.any((m) =>
                m.text == text &&
                m.isUser == false &&
                m.imageUrl == imageUrl &&
                m.timestamp.difference(timestamp).abs().inSeconds < 2
              );
              
              if (!alreadyExists) {
                setState(() {
                  _messages.add(ChatMessage(
                    text: text,
                    isUser: false,
                    timestamp: timestamp,
                    imageUrl: imageUrl,
                  ));
                });
                
                // Auto-scroll to bottom
                Future.delayed(Duration(milliseconds: 100), () {
                  if (_scrollController.hasClients) {
                    _scrollController.animateTo(
                      _scrollController.position.maxScrollExtent,
                      duration: Duration(milliseconds: 300),
                      curve: Curves.easeOut,
                    );
                  }
                });
              }
            }
          }
          
          // Update last synced count
          _lastSyncedMessageCount = messages.length;
        }
        
        // Check if agent just accepted
        if (agentAccepted && !_agentAccepted) {
          // Agent just accepted! Update status
          setState(() {
            _agentAccepted = true;
          });
        }
        
        if (mounted && _agentRequested != agentRequested) {
          setState(() {
            _agentRequested = agentRequested;
            _isAgentMode = agentRequested;
          });
        }
      }
    });
  }

  // Save message to Firestore
  Future<void> _saveMessageToFirestore(String text, bool isUser, {String? imageUrl}) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Get user data from Firestore
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      
      final userData = userDoc.data();
      final userName = userData?['fullName'] ?? 'User';
      final userEmail = user.email ?? 'No email';
      final userProfileUrl = userData?['profileImageUrl'];

      // If no current chat document ID, create a new chat document
      if (_currentChatDocId == null) {
        // Find active (not closed) chat for this user
        final activeChatQuery = await FirebaseFirestore.instance
            .collection('liveChat')
            .where('userId', isEqualTo: user.uid)
            .where('isClosed', isEqualTo: false)
            .limit(1)
            .get();
        
        if (activeChatQuery.docs.isNotEmpty) {
          // Use existing active chat
          _currentChatDocId = activeChatQuery.docs.first.id;
        } else {
          // Create new chat document with random ID
          final newChatRef = FirebaseFirestore.instance.collection('liveChat').doc();
          _currentChatDocId = newChatRef.id;
          
          // Initialize the document
          await newChatRef.set({
            'userId': user.uid,
            'userName': userName,
            'userEmail': userEmail,
            'userProfileUrl': userProfileUrl,
            'agentRequested': false,
            'isClosed': false,
            'messages': [],
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }
      
      final chatRef = FirebaseFirestore.instance.collection('liveChat').doc(_currentChatDocId);
      
      // Update chat document with new message
      await chatRef.update({
        'messages': FieldValue.arrayUnion([{
          'text': text,
          'isUser': isUser,
          'timestamp': Timestamp.now(),
          // ELLIECODE — persist the image so the admin live chat can see it.
          if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
        }]),
        'lastMessageAt': Timestamp.now(),
        'lastMessageBy': isUser ? 'user' : 'ai',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
    }
  }

  // Save chat to SharedPreferences (local cache with images)
  Future<void> _saveChatToLocalCache() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final prefs = await SharedPreferences.getInstance();
      final chatKey = 'chat_${user.uid}';
      
      // Convert messages to JSON
      final List<Map<String, dynamic>> chatData = _messages.map((msg) {
        // Convert ticket cards Timestamps to strings for JSON serialization
        List<Map<String, dynamic>>? serializedTickets;
        if (msg.ticketCards != null) {
          serializedTickets = msg.ticketCards!.map((ticket) {
            final Map<String, dynamic> serialized = Map.from(ticket);
            // Convert Firestore Timestamp to ISO string
            if (serialized['createdAt'] is Timestamp) {
              serialized['createdAt'] = (serialized['createdAt'] as Timestamp).toDate().toIso8601String();
            }
            return serialized;
          }).toList();
        }
        
        return {
          'text': msg.text,
          'isUser': msg.isUser,
          'timestamp': msg.timestamp.toIso8601String(),
          'imageUrl': msg.imageUrl,
          'suggestions': msg.suggestions,
          'ticketCards': serializedTickets,
        };
      }).toList();
      
      await prefs.setString(chatKey, json.encode(chatData));
    } catch (e) {
    }
  }

  // Update agent requested status
  Future<void> _updateAgentRequestStatus(bool requested) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      // Make sure we have a current chat document
      if (_currentChatDocId != null) {
        await FirebaseFirestore.instance
            .collection('liveChat')
            .doc(_currentChatDocId)
            .update({
          'agentRequested': requested,
          'agentRequestedAt': requested ? Timestamp.now() : null,
        });
      }

      setState(() {
        _agentRequested = requested;
        _isAgentMode = requested;
      });
    } catch (e) {
    }
  }

  void _addBotMessage(
    String text, {
    bool isWelcome = false,
    List<String> suggestions = const [],
    List<Map<String, dynamic>>? ticketCards,
    List<Map<String, dynamic>>? bookingCards,
  }) {
    setState(() {
      _messages.add(ChatMessage(
        text: text,
        isUser: false,
        timestamp: DateTime.now(),
        isWelcome: isWelcome,
        suggestions: suggestions,
        ticketCards: ticketCards,
        bookingCards: bookingCards,
      ));
    });
    _scrollToBottom();
    
    // Save to Firestore (don't save welcome message if it's first load)
    if (!isWelcome) {
      _saveMessageToFirestore(text, false);
      _saveChatToLocalCache(); // Save to SharedPreferences
    }
  }

  // ====================================
  // FAQ AUTO-ANSWER SYSTEM
  // ====================================
  static final List<Map<String, dynamic>> _faqEntries = [
    {
      'keywords': ['create account', 'sign up', 'register', 'make account', 'new account', 'how to register', 'how to sign up'],
      'answer': 'To create an account:\n\n1. Download the XICAR app from the App Store or Google Play\n2. Open the app and tap "Sign Up"\n3. Enter your mobile number\n4. Verify via OTP sent to your phone\n5. Fill in your name, email, and set a password\n6. You\'re all set! 🎉\n\nNeed more help getting started?',
      'suggestions': ['📱 Login help', '🔐 Password reset', '👤 Talk to Agent'],
    },
    {
      'keywords': ['login', 'log in', 'sign in', 'cant login', 'can\'t login', 'unable to login', 'login problem', 'how to login'],
      'answer': 'To log in to your XICAR account:\n\n1. Open the XICAR app\n2. Enter your registered mobile number or email\n3. Enter your password\n4. Tap "Log In"\n\n💡 If you forgot your password, tap "Forgot Password?" on the login screen.\n\nStill having issues? Make sure you\'re using the correct number/email associated with your account.',
      'suggestions': ['🔐 Reset password', '📱 Create account', '👤 Talk to Agent'],
    },
    {
      'keywords': ['forgot password', 'reset password', 'change password', 'password reset', 'lost password', 'new password'],
      'answer': 'To reset your password:\n\n1. On the login screen, tap "Forgot Password?"\n2. Enter your registered email address\n3. Check your email for a password reset link\n4. Click the link and set a new password\n5. Log in with your new password\n\n📧 If you don\'t see the email, check your spam/junk folder.\n\n⏱️ The reset link expires in 1 hour.',
      'suggestions': ['📱 Login help', '📧 Contact support', '👤 Talk to Agent'],
    },
    {
      'keywords': ['update profile', 'change name', 'change email', 'change number', 'edit profile', 'update info', 'change profile', 'change phone'],
      'answer': 'To update your profile:\n\n1. Open the XICAR app\n2. Tap the menu icon (☰) or your profile picture\n3. Go to "Profile" or "Account Settings"\n4. Tap "Edit" next to the info you want to change\n5. Update your name, email, or phone number\n6. Tap "Save" to confirm\n\n📱 Note: Changing your phone number may require OTP verification.',
      'suggestions': ['🔐 Change password', '❌ Delete account', '👤 Talk to Agent'],
    },
    {
      'keywords': ['delete account', 'remove account', 'deactivate account', 'close account', 'delete my account'],
      'answer': 'To request account deletion:\n\n1. Open the app and go to Settings\n2. Scroll down and tap "Delete Account"\n3. Confirm your identity with your password\n4. Your account will be scheduled for deletion\n\n⚠️ Important:\n• All your data, ride history, and wallet balance will be permanently removed\n• This action cannot be undone\n• Pending bookings must be completed or cancelled first\n• It may take up to 30 days to fully process\n\nAlternatively, contact us at support@xicarapp.com for assistance.',
      'suggestions': ['📧 Email support', '🔐 Change password', '👤 Talk to Agent'],
    },
    {
      'keywords': ['locked account', 'account locked', 'account suspended', 'account blocked', 'suspended', 'blocked', 'cant access account'],
      'answer': 'If your account is locked or suspended:\n\n🔒 Common reasons:\n• Multiple failed login attempts\n• Suspicious activity detected\n• Policy violations\n• Payment disputes\n\n✅ To unlock your account:\n1. Wait 30 minutes and try again (for failed login attempts)\n2. Check your email for any notifications from XICAR\n3. Contact support at support@xicarapp.com with your registered email/phone\n\nOur team will review your account and get back to you within 24-48 hours.',
      'suggestions': ['📧 Email support', '🔐 Reset password', '👤 Talk to Agent'],
    },
    {
      'keywords': ['contact support', 'contact us', 'reach support', 'support email', 'support number', 'help contact', 'customer service', 'how to contact'],
      'answer': 'You can reach XICAR Support through:\n\n📧 Email: support@xicarapp.com\n📘 Facebook: XICAR Official Page\n💬 In-App: You\'re already here! I\'m happy to help.\n\n🕐 Response times:\n• In-app AI: Instant\n• Email: Within 24 hours\n• Facebook: Within 24 hours\n\nFor urgent issues, I recommend staying in this chat or emailing us directly.',
      'suggestions': ['📧 Email support', '👤 Talk to Agent', '📝 Create ticket'],
    },
    {
      'keywords': ['data privacy', 'privacy policy', 'personal data', 'data protection', 'my data', 'privacy', 'data safe', 'information safe'],
      'answer': 'XICAR takes your data privacy seriously! 🔐\n\n🛡️ How we protect your data:\n• All data is encrypted in transit and at rest\n• We use Firebase/Google Cloud security infrastructure\n• Your payment info is processed securely (never stored on our servers)\n• Location data is only used during active rides\n\n📋 Your rights:\n• Access your personal data anytime in Profile settings\n• Request data export or deletion\n• Opt out of marketing communications\n\nFor our full privacy policy, visit our website or contact support@xicarapp.com.',
      'suggestions': ['❌ Delete account', '📧 Contact support', '👤 Talk to Agent'],
    },
    {
      'keywords': ['surge', 'surging', 'surge fee', 'surge pricing', 'peak', 'peak hours', 'peak pricing', 'dynamic pricing', 'price increase', 'higher fare', 'extra charge during'],
      'answer': 'Nope! XICAR does NOT have any surge or dynamic pricing. 🎉\n\nUnlike other ride-hailing apps, your fare stays the same no matter what time of day it is or how busy it gets. What you see in the fare estimate is what you pay — no surprises!\n\n✅ No surge fees\n✅ No peak hour markups\n✅ Consistent fares 24/7\n\nWe believe in fair, transparent pricing for all our riders.',
      'suggestions': ['💰 Fare rates', '🚗 Book a ride', '👤 Talk to Agent'],
    },
    {
      'keywords': ['fare', 'pricing', 'how much', 'cost', 'rate', 'price', 'fare rate', 'base fare', 'per km', 'per kilometer'],
      'answer': 'XICAR Fare Structure:\n\n💰 Standard Rates:\n• Base Fare: ₱50.00\n• Per Kilometer: ₱13.50/km\n• Per Minute: ₱2.00/min\n\n📊 Additional Info:\n• Minimum fare applies for short trips\n• No surge pricing — fares stay consistent anytime\n• Toll fees and parking fees (if any) are added to your fare\n• You can see the estimated fare before confirming your ride\n\n💡 Tip: Check the fare estimate on the booking screen before confirming!',
      'suggestions': ['🚗 Book a ride', '💳 Payment methods', '👤 Talk to Agent'],
    },
    {
      'keywords': ['payment method', 'pay', 'cash', 'gcash', 'online payment', 'how to pay', 'payment option', 'wallet', 'top up'],
      'answer': 'XICAR Payment Options:\n\n💵 Cash: Pay your driver directly after the ride\n📱 XICAR Wallet: Preloaded balance for quick payments\n\n🏦 To top up your wallet:\n1. Go to "Wallet" from the main menu\n2. Tap "Top Up"\n3. Choose your preferred amount\n4. Pay via GCash, bank transfer, or other available methods\n\n💡 Wallet payments are processed instantly and you can track all transactions in your wallet history.',
      'suggestions': ['💰 Fare rates', '🚗 Book a ride', '👤 Talk to Agent'],
    },
  ];

  /// Check if user message matches any FAQ and return the answer, or null if no match
  Map<String, dynamic>? _matchFAQ(String userMessage) {
    final normalizedMessage = userMessage.toLowerCase().trim();
    
    // Skip very short messages
    if (normalizedMessage.length < 3) return null;
    
    int bestScore = 0;
    Map<String, dynamic>? bestMatch;
    
    for (final faq in _faqEntries) {
      final keywords = faq['keywords'] as List<String>;
      int score = 0;
      
      for (final keyword in keywords) {
        if (normalizedMessage.contains(keyword.toLowerCase())) {
          // Longer keyword matches score higher
          score += keyword.length;
        }
      }
      
      // Also check individual word overlap
      final messageWords = normalizedMessage.split(RegExp(r'\s+')).toSet();
      for (final keyword in keywords) {
        final keywordWords = keyword.toLowerCase().split(RegExp(r'\s+')).toSet();
        final overlap = messageWords.intersection(keywordWords).length;
        if (overlap >= keywordWords.length) {
          score += overlap * 3;
        }
      }
      
      if (score > bestScore) {
        bestScore = score;
        bestMatch = faq;
      }
    }
    
    // Require minimum score threshold to avoid false positives
    if (bestScore >= 4 && bestMatch != null) {
      return bestMatch;
    }
    
    return null;
  }

  void _addUserMessage(String text, {String? imageUrl}) {
    setState(() {
      _messages.add(ChatMessage(
        text: text,
        isUser: true,
        timestamp: DateTime.now(),
        imageUrl: imageUrl,
      ));
      // Add to chat history for AI context
      if (text.isNotEmpty) {
        _chatHistory.add({'role': 'user', 'text': text});
      }
    });
    _scrollToBottom();
    
    // Save to Firestore
    _saveMessageToFirestore(text, true, imageUrl: imageUrl);
    _saveChatToLocalCache(); // Save to SharedPreferences
    
    // Skip AI response if it's just an image (AI will analyze it separately)
    if (imageUrl != null) return;
    
    // Check if user is requesting to see all tickets
    if (XicarAIService.isRequestingAllTickets(text)) {
      _handleShowAllTickets();
      return;
    }
    
    // Check if user is requesting agent
    if (XicarAIService.isRequestingAgent(text) && !_isAgentMode) {
      _handleAgentRequest();
      return;
    }
    
    // If agent is requested (agentRequested = true), AI won't respond
    if (_agentRequested) {
      return;
    }
    
    // Don't call AI if agent is connected
    if (_agentAccepted) {
      // Agent is handling the chat, don't respond with AI
      return;
    }
    
    // FAQ auto-answer: check if the question matches a FAQ before calling AI
    final faqMatch = _matchFAQ(text);
    if (faqMatch != null) {
      setState(() => _isTyping = true);
      // Simulate brief typing delay for natural feel
      Future.delayed(Duration(milliseconds: 800), () {
        if (mounted) {
          setState(() => _isTyping = false);
          _addBotMessage(
            faqMatch['answer'] as String,
            suggestions: List<String>.from(faqMatch['suggestions'] as List),
          );
          _chatHistory.add({'role': 'assistant', 'text': faqMatch['answer'] as String});
        }
      });
      return;
    }
    
    // Simulate bot typing
    setState(() => _isTyping = true);
    
    // Call AI service
    _getAIResponse(text);
  }

  // Handle showing all user tickets
  Future<void> _handleShowAllTickets() async {
    setState(() => _isTyping = true);
    
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() => _isTyping = false);
        _addBotMessage('Please log in to view your support tickets.');
        return;
      }

      final tickets = await XicarAIService.getAllUserTickets(user.uid);
      
      setState(() => _isTyping = false);
      
      if (tickets.isEmpty) {
        _addBotMessage(
          'You don\'t have any support tickets yet. Would you like to create one?',
          suggestions: ['📝 Create ticket', 'Contact support'],
        );
      } else {
        _addBotMessage(
          'Here are your support tickets (${tickets.length}). Tap any card to view details:',
          ticketCards: tickets,
        );
      }
    } catch (e) {
      setState(() => _isTyping = false);
      _addBotMessage('Sorry, I couldn\'t fetch your tickets. Please try again.');
    }
  }

  Future<void> _getAIResponse(String userMessage) async {
    try {
      final responseData = await XicarAIService.chat(userMessage, chatHistory: _chatHistory);
      
      // Extract text and structured data
      final responseText = responseData['text'] as String;
      final bookingCards = (responseData['bookingCards'] as List?)
          ?.map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      
      // Generate smart suggestions based on AI response
      final suggestions = _generateSuggestions(userMessage, responseText);
      
      if (mounted) {
        setState(() => _isTyping = false);
        _addBotMessage(responseText, suggestions: suggestions, bookingCards: bookingCards);
        // Add AI response to history
        _chatHistory.add({'role': 'assistant', 'text': responseText});
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isTyping = false);
        _addBotMessage(
          'Oops! I\'m having trouble right now. Would you like to talk to a human agent? 🤔',
          suggestions: ['👤 Talk to Agent', 'Try again'],
        );
      }
    }
  }

  // Generate context-aware suggestions based on conversation
  List<String> _generateSuggestions(String userMessage, String aiResponse) {
    final lowercaseMessage = userMessage.toLowerCase();
    final lowercaseResponse = aiResponse.toLowerCase();
    
    List<String> suggestions = [];
    
    // Booking-related suggestions
    if (lowercaseMessage.contains('book') || lowercaseResponse.contains('book')) {
      suggestions.addAll(['📍 Book a ride', 'View booking history']);
    }
    
    // Payment-related suggestions
    if (lowercaseMessage.contains('pay') || lowercaseResponse.contains('payment') || 
        lowercaseMessage.contains('cash') || lowercaseMessage.contains('card')) {
      suggestions.addAll(['💳 Payment methods', 'Add payment card']);
    }
    
    // Driver-related suggestions
    if (lowercaseMessage.contains('driver') || lowercaseResponse.contains('driver')) {
      suggestions.addAll(['🚗 Find driver', 'Rate my ride']);
    }
    
    // Cancellation-related suggestions
    if (lowercaseMessage.contains('cancel') || lowercaseResponse.contains('cancel')) {
      suggestions.addAll(['📋 Cancellation policy', 'View bookings']);
    }
    
    // Account-related suggestions
    if (lowercaseMessage.contains('account') || lowercaseMessage.contains('profile') ||
        lowercaseResponse.contains('account') || lowercaseResponse.contains('profile')) {
      suggestions.addAll(['👤 Edit profile', 'Account settings']);
    }
    
    // Price/fare suggestions
    if (lowercaseMessage.contains('price') || lowercaseMessage.contains('fare') ||
        lowercaseMessage.contains('cost') || lowercaseResponse.contains('fare')) {
      suggestions.addAll(['💰 View fare rates', 'Estimate fare']);
    }
    
    // General helpful suggestions if none matched
    if (suggestions.isEmpty) {
      suggestions = [
        '📍 Book a ride',
        '💳 Payment help',
        '👤 Talk to Agent',
      ];
    } else {
      // Always include "Talk to Agent" option
      if (!suggestions.contains('👤 Talk to Agent')) {
        suggestions.add('👤 Talk to Agent');
      }
    }
    
    // Limit to 3-4 suggestions
    return suggestions.take(4).toList();
  }

  void _handleAgentRequest() {
    setState(() {
      _isTyping = true;
    });
    
    // Update agent requested status in Firestore
    _updateAgentRequestStatus(true);
    
    Future.delayed(const Duration(milliseconds: 1000), () {
      if (mounted) {
        setState(() => _isTyping = false);
        final agentMessage = XicarAIService.getAgentTransferResponse();
        _addBotMessage(
          agentMessage,
          suggestions: [
            '📞 Call support',
            '📧 Email us',
            'Cancel request',
          ],
        );
        _chatHistory.add({'role': 'assistant', 'text': agentMessage});
      }
    });
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    // Reset inactivity timer on new message
    _startInactivityTimer();
    
    _addUserMessage(text);
    _messageController.clear();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // Show report dialog and create support ticket
  Future<void> _showReportDialog(Map<String, dynamic> booking) async {
    final bookingId = booking['id'] ?? 'N/A';
    final pickupLocation = booking['pickupLocation'] ?? booking['pickup'] ?? 'Unknown';
    final destination = booking['destination'] ?? booking['dropoff'] ?? 'Unknown';
    final totalFare = (booking['totalFare'] ?? booking['fare'] ?? 0.0) as num;
    
    String selectedIssue = 'Wrong Fare';
    final List<String> issueTypes = [
      'Wrong Fare',
      'Driver Issue',
      'Route Problem',
      'Payment Issue',
      'Safety Concern',
      'Other',
    ];
    
    final TextEditingController detailsController = TextEditingController();
    
    final result = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.flag, color: Colors.orange[700]),
                  const SizedBox(width: 10),
                  const Text('Report Ride Issue'),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Booking Info
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Booking ID: ${bookingId.substring(0, bookingId.length > 12 ? 12 : bookingId.length)}...',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$pickupLocation → $destination',
                            style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                          ),
                          Text(
                            'Fare: ₱${totalFare.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Issue Type
                    const Text(
                      'What\'s the issue?',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedIssue,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      items: issueTypes.map((issue) {
                        return DropdownMenuItem(
                          value: issue,
                          child: Text(issue, style: const TextStyle(fontSize: 14)),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() {
                          selectedIssue = value!;
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    // Details
                    const Text(
                      'Describe the problem',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: detailsController,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText: 'Please provide details about the issue...',
                        hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        contentPadding: const EdgeInsets.all(12),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.send, size: 16),
                  label: const Text('Submit Report'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange[600],
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    
    if (result == true) {
      // Create support ticket
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      try {
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        
        final userName = userDoc.data()?['fullName'] ?? 'User';
        final userEmail = user.email ?? 'no-email@xicar.com';
        final userPhone = userDoc.data()?['phone'] ?? 'No phone';
        
        final ticketMessage = '''
Issue Type: $selectedIssue

Booking Details:
- Booking ID: $bookingId
- Route: $pickupLocation → $destination
- Fare: ₱${totalFare.toStringAsFixed(2)}

Problem Description:
${detailsController.text.isNotEmpty ? detailsController.text : 'No additional details provided'}
''';
        
        final ticketDoc = await FirebaseFirestore.instance.collection('contact_us').add({
          'userId': user.uid,
          'name': userName,
          'email': userEmail,
          'phone': userPhone,
          'category': 'Ride Issue - $selectedIssue',
          'message': ticketMessage,
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
          'bookingId': bookingId,
          'issueType': selectedIssue,
        });
        
        // Show success message in chat
        if (mounted) {
          _addBotMessage(
            '✅ Report submitted successfully!\n\n'
            'Ticket ID: ${ticketDoc.id.substring(0, 12)}...\n'
            'Issue: $selectedIssue\n\n'
            'Our team will review your report and contact you within 24 hours. '
            'You can track the status by asking me "show ticket ${ticketDoc.id}"',
            suggestions: ['View my tickets', 'Talk to agent'],
          );
          
          // Show snackbar
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('✅ Report submitted! Support ticket created.'),
              backgroundColor: Colors.green[600],
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error submitting report: ${e.toString()}'),
              backgroundColor: Colors.red[600],
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFF7F8FA),
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(70),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E3A5F), Color(0xFF2D5F8B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 8, offset: Offset(0, 2)),
            ],
          ),
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                  SizedBox(width: 4),
                  // Avatar with glow
                  Container(
                    padding: EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: _isAgentMode
                            ? [Color(0xFFF59E0B), Color(0xFFFBBF24)]
                            : [Color(0xFF60A5FA), Color(0xFF93C5FD)],
                      ),
                    ),
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: Colors.white,
                      child: Icon(
                        _isAgentMode ? Icons.headset_mic_rounded : Icons.auto_awesome,
                        color: _isAgentMode ? Color(0xFFF59E0B) : Color(0xFF3B82F6),
                        size: 22,
                      ),
                    ),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _agentAccepted ? 'Support Agent' : (_isAgentMode ? 'Support Agent' : 'XICAR AI'),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -0.3),
                        ),
                        SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 8, height: 8,
                              decoration: BoxDecoration(
                                color: _agentAccepted ? Color(0xFF22C55E) : (_isAgentMode ? Color(0xFFFBBF24) : Color(0xFF22C55E)),
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(width: 6),
                            Text(
                              _agentAccepted ? 'Connected' : (_isAgentMode ? 'Connecting...' : 'Online • Ready to help'),
                              style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.8), fontWeight: FontWeight.w400),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.more_vert_rounded, color: Colors.white.withOpacity(0.9), size: 22),
                    onPressed: _showOptionsMenu,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          color: Color(0xFFF7F8FA),
        ),
        child: Column(
          children: [
            // Chat Messages
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                itemCount: _messages.length + (_isTyping ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index == _messages.length && _isTyping) {
                    return _buildTypingIndicator();
                  }
                  return _buildMessageBubble(_messages[index]);
                },
              ),
            ),

            // Message Input
            _buildMessageInput(),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage message) {
    final isUser = message.isUser;
    
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            Container(
              width: 32,
              height: 32,
              margin: EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.auto_awesome, color: Colors.white, size: 16),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: isUser ? Color(0xFF1E3A5F) : Colors.white,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(20),
                      topRight: Radius.circular(20),
                      bottomLeft: Radius.circular(isUser ? 20 : 6),
                      bottomRight: Radius.circular(isUser ? 6 : 20),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isUser
                            ? Color(0xFF1E3A5F).withOpacity(0.2)
                            : Colors.black.withOpacity(0.04),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.imageUrl != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            message.imageUrl!,
                            width: 200,
                            height: 200,
                            fit: BoxFit.cover,
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return Container(
                                width: 200,
                                height: 200,
                                decoration: BoxDecoration(
                                  color: Colors.grey[100],
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation(Color(0xFF3B82F6)),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (message.text.isNotEmpty) const SizedBox(height: 8),
                      ],
                      if (message.text.isNotEmpty)
                        _buildFormattedText(message.text, isUser),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    DateFormat('h:mm a').format(message.timestamp),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey[400],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                // Suggestion Chips
                if (!isUser && message.suggestions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: message.suggestions.map((suggestion) {
                      return _buildSuggestionCard(suggestion);
                    }).toList(),
                  ),
                ],
                // Ticket Cards
                if (!isUser && message.ticketCards != null && message.ticketCards!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: message.ticketCards!.map((ticket) => _buildTicketCard(ticket)).toList(),
                  ),
                ],
                // Booking Cards
                if (!isUser && message.bookingCards != null && message.bookingCards!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: message.bookingCards!.map((booking) => _buildBookingCard(booking)).toList(),
                  ),
                ],
              ],
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            Container(
              width: 32,
              height: 32,
              margin: EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Color(0xFF1E3A5F),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.person_rounded, color: Colors.white, size: 16),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTicketCard(Map<String, dynamic> ticket) {
    final ticketId = ticket['id'] ?? 'N/A';
    final category = ticket['category'] ?? 'General';
    final status = ticket['status'] ?? 'pending';
    final message = ticket['message'] ?? '';
    final createdAt = ticket['createdAt'] as Timestamp?;
    
    // Color coding based on status
    Color statusColor;
    Color bgColor;
    IconData statusIcon;
    
    switch (status.toLowerCase()) {
      case 'resolved':
        statusColor = Colors.green[700]!;
        bgColor = Colors.green[50]!;
        statusIcon = Icons.check_circle;
        break;
      case 'in_progress':
        statusColor = Colors.blue[700]!;
        bgColor = Colors.blue[50]!;
        statusIcon = Icons.pending;
        break;
      case 'closed':
        statusColor = Colors.grey[700]!;
        bgColor = Colors.grey[50]!;
        statusIcon = Icons.cancel;
        break;
      default: // pending
        statusColor = Colors.orange[700]!;
        bgColor = Colors.orange[50]!;
        statusIcon = Icons.schedule;
    }
    
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            // Send ticket ID back to chat
            _messageController.text = 'Show ticket $ticketId';
            _sendMessage();
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: statusColor.withOpacity(0.3), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(statusIcon, color: statusColor, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${ticketId.length > 20 ? '${ticketId.substring(0, 20)}...' : ticketId}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: statusColor,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        status.toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.category, color: Colors.grey[600], size: 14),
                    const SizedBox(width: 4),
                    Text(
                      category,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey[700],
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    if (createdAt != null) ...[
                      Icon(Icons.access_time, color: Colors.grey[600], size: 14),
                      const SizedBox(width: 4),
                      Text(
                        DateFormat('MMM d, y').format(createdAt.toDate()),
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ],
                ),
                if (message.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    message.length > 80 ? '${message.substring(0, 80)}...' : message,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[800],
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      'Tap to view details',
                      style: TextStyle(
                        fontSize: 10,
                        color: statusColor,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_forward, color: statusColor, size: 12),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBookingCard(Map<String, dynamic> booking) {
    final bookingId = booking['id'] ?? 'N/A';
    final pickupLocation = booking['pickupLocation'] ?? booking['pickup'] ?? 'Location not recorded';
    final destination = booking['destination'] ?? booking['dropoff'] ?? 'Destination not recorded';
    final totalFare = (booking['totalFare'] ?? booking['fare'] ?? 0.0) as num;
    final driverName = booking['riderName'] ?? booking['driverName'] ?? 'Driver';
    final rawRiderRating = booking['riderRating'];
    final rawDriverRating = booking['driverRating'];
    final driverRating = ((rawRiderRating != null && rawRiderRating > 0) ? rawRiderRating : (rawDriverRating != null && rawDriverRating > 0) ? rawDriverRating : 5.0 as num).toDouble();
    final paymentMethod = booking['paymentMethod'] ?? booking['payment'] ?? 'Cash';
    final completedAt = booking['completedAt'] ?? booking['timestamp'];
    
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.blue[50]!, Colors.blue[100]!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.blue[300]!, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withOpacity(0.15),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with Date and Fare
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blue[700],
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(15),
                topRight: Radius.circular(15),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_today, color: Colors.white, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      completedAt != null 
                          ? DateFormat('MMM dd, yyyy').format(completedAt.toDate())
                          : 'N/A',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green[400],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '₱${totalFare.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Trip Details
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Pickup Location
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.green[100],
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.circle, color: Colors.green[700], size: 12),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pickup',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey[600],
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            pickupLocation,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.black87,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
                  child: Container(
                    width: 2,
                    height: 20,
                    color: Colors.grey[400],
                  ),
                ),
                // Destination
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.red[100],
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.location_on, color: Colors.red[700], size: 12),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Destination',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey[600],
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            destination,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Colors.black87,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Driver Info
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.blue[200]!),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.blue[50],
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.person, color: Colors.blue[700], size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              driverName,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Icon(Icons.star, color: Colors.amber[700], size: 14),
                                const SizedBox(width: 4),
                                Text(
                                  driverRating.toStringAsFixed(1),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[700],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.blue[50],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          paymentMethod,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.blue[800],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Action Buttons
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.7),
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(15),
                bottomRight: Radius.circular(15),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      _messageController.text = 'Show details for booking $bookingId';
                      _sendMessage();
                    },
                    icon: const Icon(Icons.info_outline, size: 16),
                    label: const Text('Details', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.blue[700],
                      side: BorderSide(color: Colors.blue[300]!),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _showReportDialog(booking),
                    icon: const Icon(Icons.flag_outlined, size: 16),
                    label: const Text('Report', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange[600],
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      elevation: 2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF3B82F6), Color(0xFF60A5FA)],
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.auto_awesome, color: Colors.white, size: 16),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(6),
                bottomRight: Radius.circular(20),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTypingDot(0),
                const SizedBox(width: 5),
                _buildTypingDot(1),
                const SizedBox(width: 5),
                _buildTypingDot(2),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingDot(int index) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 600),
      builder: (context, value, child) {
        final delay = index * 0.2;
        final animValue = ((value - delay) * 2).clamp(0.0, 1.0);
        return Transform.translate(
          offset: Offset(0, -4 * (1 - (animValue - 0.5).abs() * 2)),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: Color(0xFF94A3B8),
              shape: BoxShape.circle,
            ),
          ),
        );
      },
    );
  }

  // Pick and upload image
  Future<void> _pickAndSendImage() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );

      if (image == null) return;

      // Show preview dialog
      final captionController = TextEditingController();
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8, // Max 80% of screen
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Title
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Send Image',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(context, false),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    
                    // Image preview
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(image.path),
                        height: 250,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 12),
                    
                    // Caption input
                    TextField(
                      controller: captionController,
                      decoration: InputDecoration(
                        hintText: 'Add a message (optional)...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        filled: true,
                        fillColor: Colors.grey[100],
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    const SizedBox(height: 12),
                    
                    // Send button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => Navigator.pop(context, true),
                        icon: const Icon(Icons.send),
                        label: const Text('Send Image'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue[600],
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      if (result != true) return;

      setState(() => _isUploadingImage = true);

      // Upload to Firebase Storage
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final storageRef = FirebaseStorage.instance
          .ref()
          .child('chat_images')
          .child(user.uid)
          .child('${DateTime.now().millisecondsSinceEpoch}.jpg');

      await storageRef.putFile(File(image.path));
      final imageUrl = await storageRef.getDownloadURL();

      // Convert image to base64 for AI analysis
      final bytes = await File(image.path).readAsBytes();
      final base64Image = base64Encode(bytes);

      setState(() => _isUploadingImage = false);

      // Get caption text
      final caption = captionController.text.trim();
      
      // Add user message with image (no text if caption is empty)
      _addUserMessage(caption.isEmpty ? '' : caption, imageUrl: imageUrl);

      // Get AI analysis of the image with caption context
      _getAIImageAnalysis(base64Image, imageUrl, caption: caption);
      
      captionController.dispose();
    } catch (e) {
      setState(() => _isUploadingImage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to upload image: $e')),
      );
    }
  }

  // Get AI analysis of image
  Future<void> _getAIImageAnalysis(String base64Image, String imageUrl, {String? caption}) async {
    // ELLIECODE — when a human agent has taken over the chat, the AI must NOT
    // analyze/reply to the image (the agent will handle it).
    if (_agentRequested || _agentAccepted) return;
    setState(() => _isTyping = true);

    try {
      final response = await XicarAIService.analyzeImage(
        base64Image, 
        chatHistory: _chatHistory,
        userCaption: caption,
      );
      
      // Generate suggestions based on response
      final suggestions = _generateSuggestions('image', response);
      
      if (mounted) {
        setState(() => _isTyping = false);
        _addBotMessage(response, suggestions: suggestions);
        _chatHistory.add({'role': 'assistant', 'text': response});
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isTyping = false);
        _addBotMessage(
          'I can see the image, but I\'m having trouble analyzing it right now. Would you like to talk to a human agent? 🤔',
          suggestions: ['👤 Talk to Agent', 'Try again'],
        );
      }
    }
  }

  // Build formatted text with smart detection of contact info
  Widget _buildFormattedText(String text, bool isUser) {
    // Check if message contains contact information
    final hasEmail = text.contains('support@xicarapp.com');
    final hasFacebook = text.contains('facebook.com/profile');
    final hasContactInfo = hasEmail || hasFacebook || text.contains('📧') || text.contains('📘');
    
    // If it's a bot message with contact info, display in cards
    if (!isUser && hasContactInfo) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Main message text (before contact details)
          if (text.split('\n').first.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                text.split('\n').first,
                style: TextStyle(
                  color: Colors.black87,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
            ),
          
          // Email card
          if (hasEmail)
            _buildContactInfoCard(
              icon: Icons.email,
              title: 'Email Us',
              value: 'support@xicarapp.com',
              color: Colors.blue,
              onTap: () {
                Clipboard.setData(ClipboardData(text: 'support@xicarapp.com'));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Email copied to clipboard!'),
                    backgroundColor: Colors.green[600],
                    behavior: SnackBarBehavior.floating,
                    duration: Duration(seconds: 2),
                  ),
                );
              },
            ),
          
          // Facebook card
          if (hasFacebook)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _buildContactInfoCard(
                icon: Icons.facebook,
                title: 'Facebook Page',
                value: 'XICAR Official',
                color: Color(0xFF1877F2),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: 'https://web.facebook.com/profile.php?id=61572667375003'));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Facebook link copied!'),
                      backgroundColor: Colors.green[600],
                      behavior: SnackBarBehavior.floating,
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
              ),
            ),
        ],
      );
    }
    
    // Regular text display
    return Text(
      text,
      style: TextStyle(
        color: isUser ? Colors.white.withOpacity(0.95) : Color(0xFF374151),
        fontSize: 14.5,
        height: 1.5,
        letterSpacing: -0.1,
      ),
    );
  }

  // Build contact info card
  Widget _buildContactInfoCard({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [color.withOpacity(0.1), color.withOpacity(0.05)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3), width: 1.5),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.copy, color: color, size: 18),
          ],
        ),
      ),
    );
  }

  // Build suggestion card with better styling
  Widget _buildSuggestionCard(String suggestion) {
    final isAgentButton = suggestion.contains('Agent');
    
    return InkWell(
      onTap: () {
        if (isAgentButton) {
          _handleAgentRequest();
        } else {
          _messageController.text = suggestion.replaceAll(RegExp(r'[^\w\s]'), '').trim();
          _sendMessage();
        }
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isAgentButton ? Color(0xFFF59E0B).withOpacity(0.5) : Color(0xFF3B82F6).withOpacity(0.3),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 4,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: Text(
          suggestion,
          style: TextStyle(
            color: isAgentButton ? Color(0xFFD97706) : Color(0xFF2563EB),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageInput() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            // Image picker
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(
                color: Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                icon: Icon(Icons.image_outlined, color: Color(0xFF6B7280), size: 20),
                onPressed: _isUploadingImage ? null : _pickAndSendImage,
                padding: EdgeInsets.zero,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _messageController,
                  decoration: InputDecoration(
                    hintText: _isUploadingImage ? 'Uploading image...' : 'Ask me anything...',
                    border: InputBorder.none,
                    hintStyle: TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                  maxLines: null,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _sendMessage(),
                  style: TextStyle(fontSize: 14, color: Color(0xFF1F2937)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: _sendMessage,
              child: Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1E3A5F), Color(0xFF2D5F8B)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0xFF1E3A5F).withOpacity(0.3),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(Icons.send_rounded, color: Colors.white, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showOptionsMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 12),
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                color: Color(0xFFE5E7EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(height: 20),
            _buildOptionsTile(
              icon: Icons.history_rounded,
              color: Color(0xFF8B5CF6),
              title: 'Chat History',
              subtitle: 'View past conversations',
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (context) => ChatHistoryScreen()));
              },
            ),
            _buildOptionsTile(
              icon: Icons.archive_rounded,
              color: Color(0xFFF59E0B),
              title: 'Close Chat',
              subtitle: 'Save and start new chat',
              onTap: () async {
                Navigator.pop(context);
                await _clearChatAndCreateTicket();
              },
            ),
            _buildOptionsTile(
              icon: Icons.phone_rounded,
              color: Color(0xFF22C55E),
              title: 'Call Support',
              subtitle: 'Coming soon',
              onTap: () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Phone support coming soon! Use email or Facebook.'),
                    backgroundColor: Color(0xFFF59E0B),
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                );
              },
            ),
            _buildOptionsTile(
              icon: Icons.email_rounded,
              color: Color(0xFF3B82F6),
              title: 'Email Support',
              subtitle: 'support@xicarapp.com',
              onTap: () async {
                Navigator.pop(context);
                final Uri emailUri = Uri(
                  scheme: 'mailto',
                  path: 'support@xicarapp.com',
                  query: 'subject=XICAR Support Request',
                );
                if (await canLaunchUrl(emailUri)) {
                  await launchUrl(emailUri);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Could not open email app')),
                  );
                }
              },
            ),
            SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionsTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF1F2937))),
                  SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF))),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Color(0xFFD1D5DB), size: 20),
          ],
        ),
      ),
    );
  }
}

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isWelcome;
  final List<String> suggestions; // AI-generated suggestions
  final String? imageUrl; // Firebase Storage URL for images
  final List<Map<String, dynamic>>? ticketCards; // Support ticket cards
  final List<Map<String, dynamic>>? bookingCards; // Booking history cards

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isWelcome = false,
    this.suggestions = const [],
    this.imageUrl,
    this.ticketCards,
    this.bookingCards,
  });
}

// ====================================
// CHAT HISTORY SCREEN
// ====================================

class ChatHistoryScreen extends StatelessWidget {
  const ChatHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: Text(
          'Chat History',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: Colors.blue.shade700,
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.white),
      ),
      body: user == null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.login, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text(
                    'Please log in to view chat history',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            )
          : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('liveChat')
                  .where('userId', isEqualTo: user.uid)
                  .where('isClosed', isEqualTo: true)
                  .orderBy('closedAt', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline, size: 64, color: Colors.red),
                        SizedBox(height: 16),
                        Text(
                          'Error loading chat history',
                          style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
                        ),
                        SizedBox(height: 8),
                        Text(
                          snapshot.error.toString(),
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  );
                }

                final chats = snapshot.data?.docs ?? [];

                if (chats.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          size: 80,
                          color: Colors.grey.shade300,
                        ),
                        SizedBox(height: 24),
                        Text(
                          'No Chat History',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Your closed conversations will appear here',
                          style: TextStyle(
                            fontSize: 15,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  padding: EdgeInsets.all(16),
                  itemCount: chats.length,
                  itemBuilder: (context, index) {
                    final chatDoc = chats[index];
                    final chatData = chatDoc.data() as Map<String, dynamic>;
                    final messages = chatData['messages'] as List<dynamic>? ?? [];
                    final closedAt = (chatData['closedAt'] as Timestamp?)?.toDate();
                    final agentRequested = chatData['agentRequested'] as bool? ?? false;

                    // Get last message preview
                    String lastMessagePreview = 'No messages';
                    if (messages.isNotEmpty) {
                      final lastMsg = messages.last;
                      lastMessagePreview = lastMsg['text'] ?? '';
                      if (lastMessagePreview.length > 60) {
                        lastMessagePreview = '${lastMessagePreview.substring(0, 60)}...';
                      }
                    }

                    return Card(
                      margin: EdgeInsets.only(bottom: 12),
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: InkWell(
                        onTap: () {
                          // Open chat detail view
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => ChatDetailScreen(
                                chatId: chatDoc.id,
                                chatData: chatData,
                              ),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Header Row
                              Row(
                                children: [
                                  Container(
                                    padding: EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: agentRequested
                                          ? Colors.purple.shade50
                                          : Colors.blue.shade50,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      agentRequested
                                          ? Icons.support_agent
                                          : Icons.smart_toy,
                                      color: agentRequested
                                          ? Colors.purple
                                          : Colors.blue,
                                      size: 24,
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          agentRequested ? 'Agent Chat' : 'AI Assistant',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.black87,
                                          ),
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          closedAt != null
                                              ? _formatDateTime(closedAt)
                                              : 'Unknown date',
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    color: Colors.grey.shade400,
                                  ),
                                ],
                              ),
                              SizedBox(height: 12),

                              // Last Message Preview
                              Container(
                                padding: EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.message_outlined,
                                      size: 16,
                                      color: Colors.grey.shade600,
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        lastMessagePreview,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: Colors.grey.shade700,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(height: 12),

                              // Footer
                              Row(
                                children: [
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.shade50,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: Colors.orange.shade200,
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.archive,
                                          size: 14,
                                          color: Colors.orange.shade700,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'Closed',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.orange.shade700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Spacer(),
                                  Text(
                                    '${messages.length} messages',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }

  String _formatDateTime(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inDays == 0) {
      return 'Today at ${DateFormat('h:mm a').format(dateTime)}';
    } else if (difference.inDays == 1) {
      return 'Yesterday at ${DateFormat('h:mm a').format(dateTime)}';
    } else if (difference.inDays < 7) {
      return DateFormat('EEEE, h:mm a').format(dateTime);
    } else {
      return DateFormat('MMM d, yyyy').format(dateTime);
    }
  }
}

// ====================================
// CHAT DETAIL SCREEN
// ====================================

class ChatDetailScreen extends StatelessWidget {
  final String chatId;
  final Map<String, dynamic> chatData;

  const ChatDetailScreen({
    super.key,
    required this.chatId,
    required this.chatData,
  });

  @override
  Widget build(BuildContext context) {
    final messages = chatData['messages'] as List<dynamic>? ?? [];
    final closedAt = (chatData['closedAt'] as Timestamp?)?.toDate();
    final closedReason = chatData['closedReason'] as String? ?? 'Unknown';
    final agentRequested = chatData['agentRequested'] as bool? ?? false;

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              agentRequested ? 'Agent Chat' : 'AI Assistant',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            if (closedAt != null)
              Text(
                DateFormat('MMM d, yyyy • h:mm a').format(closedAt),
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white70,
                ),
              ),
          ],
        ),
        backgroundColor: Colors.blue.shade700,
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          // Closed Badge
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            color: Colors.orange.shade50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.archive, size: 16, color: Colors.orange.shade700),
                SizedBox(width: 8),
                Text(
                  'This chat was closed: $closedReason',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.orange.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          // Messages List
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Text(
                      'No messages in this chat',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.all(16),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];
                      final isUser = msg['isUser'] as bool? ?? false;
                      final text = msg['text'] as String? ?? '';
                      final timestamp = (msg['timestamp'] as Timestamp?)?.toDate();

                      return Align(
                        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: EdgeInsets.only(bottom: 12),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.75,
                          ),
                          padding: EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isUser
                                ? Colors.blue.shade600
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.05),
                                blurRadius: 5,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                text,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: isUser ? Colors.white : Colors.black87,
                                  height: 1.4,
                                ),
                              ),
                              if (timestamp != null) ...[
                                SizedBox(height: 6),
                                Text(
                                  DateFormat('h:mm a').format(timestamp),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isUser
                                        ? Colors.white70
                                        : Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
