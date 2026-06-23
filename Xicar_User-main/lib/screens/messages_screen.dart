import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../services/chat_notification_service.dart';
import '../services/smart_reply_service.dart';
import '../widgets/smart_reply_chips.dart';

class MessagesScreen extends StatefulWidget {
  final Map<String, dynamic> booking;
  final Map<String, dynamic> riderData;

  const MessagesScreen({
    super.key,
    required this.booking,
    required this.riderData,
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final ImagePicker _imagePicker = ImagePicker();
  late String _chatId;
  late String _currentUserId;
  bool _isSendingImage = false;
  File? _selectedImage;
  String? _userProfileImageUrl;

  List<String> _smartSuggestions = [];
  String _bookingStatus = 'accepted';
  StreamSubscription<DocumentSnapshot>? _bookingStatusSub;
  StreamSubscription<QuerySnapshot>? _chatSub;

  @override
  void initState() {
    super.initState();
    _currentUserId = _auth.currentUser!.uid;
    _chatId = widget.booking['id'] ?? widget.booking['bookingId'] ?? _currentUserId;
    _bookingStatus = widget.booking['status'] ?? 'accepted';
    // Show default suggestions immediately before Firestore stream connects
    _smartSuggestions = SmartReplyService.getSuggestions(
      lastMessageText: '',
      bookingStatus: _bookingStatus,
      senderRole: 'user',
    );
    _markMessagesAsRead();
    ChatNotificationService.instance.isChatScreenOpen = true;
    _listenToBookingStatus();
    _listenForSuggestions();
    _loadUserProfile();
  }

  void _listenToBookingStatus() {
    _bookingStatusSub = FirebaseFirestore.instance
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

  void _listenForSuggestions() {
    _chatSub = FirebaseFirestore.instance
        .collection('messages')
        .doc(_chatId)
        .collection('chat')
        .orderBy('timestamp', descending: true)
        .limit(5)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      // If no messages yet, show default greeting suggestions
      if (snap.docs.isEmpty) {
        setState(() {
          _smartSuggestions = SmartReplyService.getSuggestions(
            lastMessageText: '',
            bookingStatus: _bookingStatus,
            senderRole: 'user',
          );
        });
        return;
      }
      final lastMsg = snap.docs.first.data();
      if (lastMsg['senderId'] != _currentUserId && lastMsg['text'] != null) {
        setState(() {
          _smartSuggestions = SmartReplyService.getSuggestions(
            lastMessageText: lastMsg['text'],
            bookingStatus: _bookingStatus,
            senderRole: 'user',
          );
        });
      } else {
        // Even when last message is our own, show context-based suggestions
        setState(() {
          _smartSuggestions = SmartReplyService.getSuggestions(
            lastMessageText: '',
            bookingStatus: _bookingStatus,
            senderRole: 'user',
          );
        });
      }
    });
  }

  Future<void> _markMessagesAsRead() async {
    // Mark messages as read (you can implement this later if needed)
  }

  Future<void> _loadUserProfile() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(_currentUserId)
          .get();
      if (doc.exists && mounted) {
        setState(() {
          _userProfileImageUrl = doc.data()?['profileImageUrl'] as String?;
        });
      }
    } catch (e) {
    }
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
    if (messageText.isEmpty && imageToSend == null) return;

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
            .child(_chatId)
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
      final messageData = <String, dynamic>{
        'text': messageText,
        'senderId': _currentUserId,
        'senderType': 'user',
        'senderName': _auth.currentUser!.displayName ?? 'User',
        'timestamp': FieldValue.serverTimestamp(),
        'bookingId': widget.booking['id'] ?? widget.booking['bookingId'],
      };
      if (imageUrl != null) messageData['imageUrl'] = imageUrl;

      await FirebaseFirestore.instance
          .collection('messages')
          .doc(_chatId)
          .collection('chat')
          .add(messageData);

      final lastMsg = imageUrl != null 
          ? (messageText.isNotEmpty ? '📷 $messageText' : '📷 Photo')
          : messageText;

      await FirebaseFirestore.instance
          .collection('messages')
          .doc(_chatId)
          .set({
        'lastMessage': lastMsg,
        'lastMessageTime': FieldValue.serverTimestamp(),
        'participants': [_currentUserId, widget.riderData['riderId'] ?? widget.riderData['driverId'] ?? 'unknown'],
        'bookingId': widget.booking['id'] ?? widget.booking['bookingId'],
        'userName': _auth.currentUser!.displayName ?? 'User',
        'userProfileImage': _auth.currentUser!.photoURL ?? '',
        'driverId': widget.riderData['riderId'] ?? widget.riderData['driverId'] ?? 'unknown',
        'riderName': widget.riderData['name'] ?? 'Driver',
        'riderProfileImage': widget.riderData['profileImage'] ?? '',
      }, SetOptions(merge: true));

      Future.delayed(Duration(milliseconds: 100), () {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });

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

  /// Open the native phone dialer with the driver's number pre-filled.
  /// Falls back to copying the number to the clipboard if no dialer is available.
  Future<void> _callDriver() async {
    final phone = (widget.riderData['phone'] ?? widget.riderData['phoneNumber'] ?? '').toString();
    final sanitized = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (sanitized.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Driver phone number unavailable')),
      );
      return;
    }
    final uri = Uri(scheme: 'tel', path: sanitized);
    bool ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.platformDefault);
    } catch (_) {}
    if (!ok) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: phone));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No dialer — copied: $phone'),
          backgroundColor: Colors.blue[700],
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: Colors.blue[100],
              backgroundImage: widget.riderData['profileImage']?.isNotEmpty == true
                  ? NetworkImage(widget.riderData['profileImage'])
                  : null,
              onBackgroundImageError: (widget.riderData['profileImage']?.isNotEmpty == true)
                  ? (_, __) {}
                  : null,
              child: widget.riderData['profileImage']?.isEmpty != false
                  ? Icon(Icons.person, size: 20, color: Colors.blue[600])
                  : null,
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.riderData['name'] ?? 'Driver',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${widget.riderData['plateNumber'] ?? ''} \u2022 ${widget.riderData['carModel'] ?? ''}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[600],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.phone, color: Colors.black87),
            tooltip: 'Call driver',
            onPressed: () => _callDriver(),
          ),
        ],
      ),
      body: Column(
        children: [
          // Xicar system welcome message
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: Colors.grey[50],
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.blue[600],
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text('X', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.blue[200]!, width: 1.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Xicar',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue[700],
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '\u{1F44B} Your driver is on the way! ${widget.riderData['name'] ?? 'Your driver'} (${widget.riderData['plateNumber'] ?? ''}) is heading to your pickup point. Please be ready to avoid any delays.',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.black87,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Messages list
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('messages')
                  .doc(_chatId)
                  .collection('chat')
                  .orderBy('timestamp', descending: false)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error loading messages'));
                }

                if (!snapshot.hasData) {
                  return Center(child: CircularProgressIndicator());
                }

                final messages = snapshot.data!.docs;

                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scrollController.hasClients) {
                    _scrollController.animateTo(
                      _scrollController.position.maxScrollExtent,
                      duration: Duration(milliseconds: 300),
                      curve: Curves.easeOut,
                    );
                  }
                });

                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.message, size: 64, color: Colors.grey[400]),
                        SizedBox(height: 16),
                        Text(
                          'No messages yet',
                          style: TextStyle(
                            fontSize: 18,
                            color: Colors.grey[600],
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Start a conversation with your driver',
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
                  padding: EdgeInsets.all(16),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index].data() as Map<String, dynamic>;
                    final isCurrentUser = message['senderId'] == _currentUserId;
                    final timestamp = message['timestamp'] as Timestamp?;

                    return Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: isCurrentUser
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.start,
                        children: [
                          if (!isCurrentUser) ...[
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Colors.blue[100],
                              backgroundImage: widget.riderData['profileImage']?.isNotEmpty == true
                                  ? NetworkImage(widget.riderData['profileImage'])
                                  : null,
                              onBackgroundImageError: (widget.riderData['profileImage']?.isNotEmpty == true)
                                  ? (_, __) {}
                                  : null,
                              child: widget.riderData['profileImage']?.isEmpty != false
                                  ? Icon(Icons.person, size: 16, color: Colors.blue[600])
                                  : null,
                            ),
                            SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Container(
                              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: isCurrentUser ? Colors.blue[600] : Colors.grey[100],
                                borderRadius: BorderRadius.only(
                                  topLeft: Radius.circular(isCurrentUser ? 16 : 4),
                                  topRight: Radius.circular(isCurrentUser ? 4 : 16),
                                  bottomLeft: Radius.circular(16),
                                  bottomRight: Radius.circular(16),
                                ),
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
                                        color: isCurrentUser ? Colors.white : Colors.black87,
                                        fontSize: 16,
                                      ),
                                    ),
                                  SizedBox(height: 4),
                                  Text(
                                    timestamp != null
                                        ? DateFormat('HH:mm').format(timestamp.toDate())
                                        : '',
                                    style: TextStyle(
                                      color: isCurrentUser ? Colors.white70 : Colors.grey[600],
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (isCurrentUser) ...[
                            SizedBox(width: 8),
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Colors.blue[600],
                              backgroundImage: (_userProfileImageUrl?.isNotEmpty == true)
                                  ? NetworkImage(_userProfileImageUrl!)
                                  : (_auth.currentUser!.photoURL?.isNotEmpty == true
                                      ? NetworkImage(_auth.currentUser!.photoURL!)
                                      : null),
                              onBackgroundImageError: ((_userProfileImageUrl?.isNotEmpty == true) || (_auth.currentUser!.photoURL?.isNotEmpty == true))
                                  ? (_, __) {}
                                  : null,
                              child: (_userProfileImageUrl?.isNotEmpty != true && _auth.currentUser!.photoURL?.isNotEmpty != true)
                                  ? Icon(Icons.person, size: 16, color: Colors.white)
                                  : null,
                            ),
                          ],
                        ],
                      ),
                    );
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
              padding: EdgeInsets.fromLTRB(12, 6, 12, 0),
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
                        padding: EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.close, color: Colors.white, size: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Message input — Grab-style
          Container(
            padding: EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(
                top: BorderSide(color: Colors.grey[200]!, width: 1),
              ),
            ),
            child: SafeArea(
              top: false,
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
                        color: Colors.grey[100],
                        shape: BoxShape.circle,
                      ),
                      child: _isSendingImage
                          ? Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.blue[600]),
                            )
                          : Icon(Icons.add, color: Colors.grey[700], size: 22),
                    ),
                  ),
                  SizedBox(width: 8),
                  // Text input
                  Expanded(
                    child: Container(
                      constraints: BoxConstraints(minHeight: 40),
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: TextField(
                        controller: _messageController,
                        decoration: InputDecoration(
                          hintText: 'Type your message',
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 15),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                        maxLines: null,
                        style: TextStyle(fontSize: 15),
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                  ),
                  SizedBox(width: 8),
                  // Camera button
                  GestureDetector(
                    onTap: _isSendingImage ? null : _takePhoto,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.camera_alt, color: Colors.grey[700], size: 22),
                    ),
                  ),
                  SizedBox(width: 8),
                  // Send button
                  GestureDetector(
                    onTap: _isSendingImage ? null : _sendMessage,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.blue[600],
                        shape: BoxShape.circle,
                      ),
                      child: _isSendingImage
                          ? Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Icon(Icons.send, color: Colors.white, size: 18),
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

  @override
  void dispose() {
    _bookingStatusSub?.cancel();
    _chatSub?.cancel();
    ChatNotificationService.instance.isChatScreenOpen = false;
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}
