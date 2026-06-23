import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'services/chat_notification_service.dart';
import 'services/smart_reply_service.dart';
import 'widgets/smart_reply_chips.dart';

class ChatPage extends StatefulWidget {
  final Map<String, dynamic> booking;

  const ChatPage({
    super.key,
    required this.booking,
  });

  @override
  _ChatPageState createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String? _currentUserId;
  String? _chatId;
  StreamSubscription<QuerySnapshot>? _messagesSubscription;
  StreamSubscription<DocumentSnapshot>? _bookingStatusSub;
  final ImagePicker _imagePicker = ImagePicker();
  bool _isSendingImage = false;
  File? _selectedImage;
  String? _driverProfileImageUrl;

  List<String> _smartSuggestions = [];
  String _bookingStatus = 'accepted';

  @override
  void initState() {
    super.initState();
    ChatNotificationService.instance.isChatScreenOpen = true;
    _bookingStatus = widget.booking['status'] ?? 'accepted';
    // Show default suggestions immediately before Firestore stream connects
    _smartSuggestions = SmartReplyService.getSuggestions(
      lastMessageText: '',
      bookingStatus: _bookingStatus,
      senderRole: 'driver',
    );
    _initializeChat();
    _loadDriverProfile();
  }

  @override
  void dispose() {
    ChatNotificationService.instance.isChatScreenOpen = false;
    _messageController.dispose();
    _scrollController.dispose();
    _messagesSubscription?.cancel();
    _bookingStatusSub?.cancel();
    super.dispose();
  }

  void _initializeChat() {
    _currentUserId = _auth.currentUser?.uid;
    if (_currentUserId != null) {
      _chatId = widget.booking['id'] ?? widget.booking['bookingId'];
      _listenToMessages();
      _listenToBookingStatus();
    }
  }

  Future<void> _loadDriverProfile() async {
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) return;
      final doc = await FirebaseFirestore.instance
          .collection('riders')
          .doc(uid)
          .get();
      if (doc.exists && mounted) {
        setState(() {
          _driverProfileImageUrl = doc.data()?['profileImageUrl'] as String?;
        });
      }
    } catch (e) {
    }
  }

  void _listenToBookingStatus() {
    if (_chatId == null) return;
    _bookingStatusSub = _firestore
        .collection('bookings')
        .doc(_chatId)
        .snapshots()
        .listen((snap) {
      if (snap.exists && mounted) {
        setState(() {
          _bookingStatus = snap.data()?['status'] ?? _bookingStatus;
        });
      }
    });
  }

  void _listenToMessages() {
    if (_chatId == null) return;

    _messagesSubscription = _firestore
        .collection('messages')
        .doc(_chatId)
        .collection('chat')
        .orderBy('timestamp', descending: false)
        .snapshots()
        .listen((snapshot) {
      // Auto scroll to bottom when new messages arrive
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });

      // Compute smart reply suggestions from last received message
      if (mounted) {
        if (snapshot.docs.isEmpty) {
          // No messages yet — show default greeting suggestions
          setState(() {
            _smartSuggestions = SmartReplyService.getSuggestions(
              lastMessageText: '',
              bookingStatus: _bookingStatus,
              senderRole: 'driver',
            );
          });
        } else {
          String? lastOtherMessage;
          for (int i = snapshot.docs.length - 1; i >= 0; i--) {
            final msg = snapshot.docs[i].data();
            if (msg['senderId'] != _currentUserId) {
              lastOtherMessage = msg['text'] as String?;
              break;
            }
          }
          // Show context suggestions if last message is from the other party
          final lastMsg = snapshot.docs.last.data();
          final lastIsFromOther = lastMsg['senderId'] != _currentUserId;

          if (lastIsFromOther && lastOtherMessage != null) {
            setState(() {
              _smartSuggestions = SmartReplyService.getSuggestions(
                lastMessageText: lastOtherMessage!,
                bookingStatus: _bookingStatus,
                senderRole: 'driver',
              );
            });
          } else {
            // Last message is ours — show default suggestions
            setState(() {
              _smartSuggestions = SmartReplyService.getSuggestions(
                lastMessageText: '',
                bookingStatus: _bookingStatus,
                senderRole: 'driver',
              );
            });
          }
        }
      }
    });
  }

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (image != null && mounted) {
        setState(() => _selectedImage = File(image.path));
      }
    } catch (e) {
    }
  }

  Future<void> _takePhoto() async {
    try {
      final XFile? photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (photo != null && mounted) {
        setState(() => _selectedImage = File(photo.path));
      }
    } catch (e) {
    }
  }

  Future<void> _sendMessage() async {
    final messageText = _messageController.text.trim();
    final imageToSend = _selectedImage;
    if ((messageText.isEmpty && imageToSend == null) || _chatId == null || _currentUserId == null) return;

    _messageController.clear();
    setState(() {
      _smartSuggestions = [];
      _selectedImage = null;
    });

    // Upload image if present
    String? imageUrl;
    if (imageToSend != null) {
      setState(() => _isSendingImage = true);
      try {
        final fileName = '${DateTime.now().millisecondsSinceEpoch}.jpg';
        final storageRef = FirebaseStorage.instance
            .ref()
            .child('chat_images')
            .child(_chatId!)
            .child(fileName);
        await storageRef.putFile(imageToSend);
        imageUrl = await storageRef.getDownloadURL();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to upload image'), backgroundColor: Colors.red),
          );
        }
        if (mounted) setState(() => _isSendingImage = false);
        return;
      }
    }

    try {
      final msgData = <String, dynamic>{
        'text': messageText,
        'senderId': _currentUserId,
        'senderType': 'driver',
        'senderName': 'Driver',
        'timestamp': FieldValue.serverTimestamp(),
        'bookingId': widget.booking['id'],
      };
      if (imageUrl != null) msgData['imageUrl'] = imageUrl;

      await _firestore
          .collection('messages')
          .doc(_chatId)
          .collection('chat')
          .add(msgData);

      final lastMsg = imageUrl != null
          ? (messageText.isNotEmpty ? '\ud83d\udcf7 $messageText' : '\ud83d\udcf7 Photo')
          : messageText;

      await _firestore
          .collection('messages')
          .doc(_chatId)
          .set({
        'bookingId': widget.booking['id'],
        'driverId': _currentUserId,
        'userId': widget.booking['userId'],
        'userName': widget.booking['userName'] ?? 'Unknown User',
        'userProfileImage': widget.booking['userProfileImage'],
        'lastMessage': lastMsg,
        'lastMessageTime': FieldValue.serverTimestamp(),
        'participants': [_currentUserId, widget.booking['userId']],
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send message'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSendingImage = false);
    }
  }

  void _showFullImage(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(16),
        child: Stack(
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(imageUrl, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.close, color: Colors.white, size: 20),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(Map<String, dynamic> message, bool isMe) {
    final passengerPhoto = widget.booking['userProfileImage'];
    return Padding(
      padding: EdgeInsets.only(
        left: isMe ? 60 : 16,
        right: isMe ? 16 : 60,
        top: 4,
        bottom: 4,
      ),
      child: Row(
        mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            CircleAvatar(
              radius: 15,
              backgroundImage: passengerPhoto != null
                  ? NetworkImage(passengerPhoto)
                  : null,
              backgroundColor: const Color(0xFF1E3A8A),
              child: passengerPhoto == null
                  ? const Icon(Icons.person, size: 15, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: isMe
                    ? const LinearGradient(
                        colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: isMe ? null : Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: isMe ? const Radius.circular(18) : const Radius.circular(4),
                  bottomRight: isMe ? const Radius.circular(4) : const Radius.circular(18),
                ),
                boxShadow: [
                  BoxShadow(
                    color: isMe
                        ? const Color(0xFF2563EB).withOpacity(0.25)
                        : Colors.black.withOpacity(0.07),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message['imageUrl'] != null && (message['imageUrl'] as String).isNotEmpty) ...[
                    GestureDetector(
                      onTap: () => _showFullImage(context, message['imageUrl']),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          message['imageUrl'],
                          width: 200,
                          height: 200,
                          fit: BoxFit.cover,
                          loadingBuilder: (context, child, progress) {
                            if (progress == null) return child;
                            return Container(
                              width: 200,
                              height: 200,
                              color: Colors.grey[200],
                              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                            );
                          },
                          errorBuilder: (context, error, stack) => Container(
                            width: 200,
                            height: 200,
                            color: Colors.grey[200],
                            child: Icon(Icons.broken_image, color: Colors.grey[400]),
                          ),
                        ),
                      ),
                    ),
                    if ((message['text'] ?? '').isNotEmpty) SizedBox(height: 6),
                  ],
                  if ((message['text'] ?? '').isNotEmpty)
                    Text(
                      message['text'],
                      style: TextStyle(
                        color: isMe ? Colors.white : const Color(0xFF1E293B),
                        fontSize: 15,
                        height: 1.4,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    _formatTimestamp(message['timestamp']),
                    style: TextStyle(
                      color: isMe ? Colors.white60 : Colors.grey[400],
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isMe) ...[
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 15,
              backgroundColor: const Color(0xFF1E3A8A),
              backgroundImage: (_driverProfileImageUrl?.isNotEmpty == true)
                  ? NetworkImage(_driverProfileImageUrl!)
                  : (widget.booking['riderProfileImage']?.isNotEmpty == true
                      ? NetworkImage(widget.booking['riderProfileImage'])
                      : null),
              child: (_driverProfileImageUrl?.isNotEmpty != true && widget.booking['riderProfileImage']?.isNotEmpty != true)
                  ? const Icon(Icons.person, size: 15, color: Colors.white)
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  String _formatTimestamp(Timestamp? timestamp) {
    if (timestamp == null) return '';

    final now = DateTime.now();
    final messageTime = timestamp.toDate();
    final difference = now.difference(messageTime);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inDays < 1) {
      return '${difference.inHours}h ago';
    } else {
      return '${messageTime.day}/${messageTime.month}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final passengerName = widget.booking['userName'] ?? 'Passenger';
    final passengerPhoto = widget.booking['userProfileImage'];

    return Scaffold(
      backgroundColor: const Color(0xFFF0F4FF),
      appBar: AppBar(
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundImage: passengerPhoto != null
                      ? NetworkImage(passengerPhoto)
                      : null,
                  backgroundColor: Colors.white24,
                  child: passengerPhoto == null
                      ? const Icon(Icons.person, size: 20, color: Colors.white)
                      : null,
                ),
                Positioned(
                  bottom: 1,
                  right: 1,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  passengerName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const Text(
                  'Passenger · Active',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: IconButton(
              icon: const Icon(Icons.phone, color: Colors.white, size: 20),
              tooltip: 'Call rider',
              onPressed: () async {
                final phone = widget.booking['userPhone'];
                if (phone == null) return;
                final sanitized = phone.toString().replaceAll(RegExp(r'[^0-9+]'), '');
                if (sanitized.isEmpty) return;
                final uri = Uri(scheme: 'tel', path: sanitized);
                bool ok = false;
                try {
                  // platformDefault is the most reliable across Android OEMs for tel:
                  ok = await launchUrl(uri, mode: LaunchMode.platformDefault);
                } catch (_) {}
                if (!ok) {
                  // Fallback to externalApplication if platformDefault failed
                  try {
                    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
                  } catch (_) {}
                }
                if (!ok) {
                  await Clipboard.setData(ClipboardData(text: phone.toString()));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Row(
                        children: [
                          const Icon(Icons.check_circle, color: Colors.white, size: 18),
                          const SizedBox(width: 8),
                          Text('No dialer — copied: $phone'),
                        ],
                      ),
                      backgroundColor: const Color(0xFF1E3A8A),
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      margin: const EdgeInsets.all(12),
                    ),
                  );
                }
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Chat Messages
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _chatId != null
                  ? _firestore
                      .collection('messages')
                      .doc(_chatId)
                      .collection('chat')
                      .orderBy('timestamp', descending: false)
                      .snapshots()
                  : null,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline, size: 48, color: Colors.red[300]),
                        const SizedBox(height: 12),
                        Text(
                          'Could not load messages',
                          style: TextStyle(color: Colors.grey[600], fontSize: 15),
                        ),
                      ],
                    ),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(
                      color: Color(0xFF2563EB),
                      strokeWidth: 2.5,
                    ),
                  );
                }

                final messages = snapshot.data!.docs;

                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF2563EB).withOpacity(0.12),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.chat_bubble_rounded,
                            size: 48,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'No messages yet',
                          style: TextStyle(
                            fontSize: 18,
                            color: Color(0xFF1E3A8A),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Say hello to your passenger!',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index].data() as Map<String, dynamic>;
                    final isMe = message['senderId'] == _currentUserId;
                    return _buildMessageBubble(message, isMe);
                  },
                );
              },
            ),
          ),

          // Smart reply suggestions
          SmartReplyChips(
            suggestions: _smartSuggestions,
            onTap: (suggestion) {
              _messageController.text = suggestion;
              _sendMessage();
            },
          ),

          // Image preview
          if (_selectedImage != null)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              color: Colors.white,
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      _selectedImage!,
                      height: 80,
                      width: 80,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    top: 2,
                    right: 2,
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedImage = null),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close, color: Colors.white, size: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Message Input — Grab-style
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.07),
                  blurRadius: 16,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // + button (gallery)
                  GestureDetector(
                    onTap: _isSendingImage ? null : _pickImage,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F4FF),
                        shape: BoxShape.circle,
                      ),
                      child: _isSendingImage
                          ? Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2563EB)),
                            )
                          : Icon(Icons.add, color: Color(0xFF1E3A8A), size: 22),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Text input
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40, maxHeight: 120),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F4FF),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFFBFD3FF), width: 1),
                      ),
                      child: TextField(
                        controller: _messageController,
                        maxLines: null,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(fontSize: 15, color: Color(0xFF1E293B)),
                        decoration: InputDecoration(
                          hintText: 'Type your message',
                          border: InputBorder.none,
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 15),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Camera button
                  GestureDetector(
                    onTap: _isSendingImage ? null : _takePhoto,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F4FF),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.camera_alt, color: Color(0xFF1E3A8A), size: 22),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Send button
                  GestureDetector(
                    onTap: _isSendingImage ? null : _sendMessage,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x402563EB),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: _isSendingImage
                          ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
