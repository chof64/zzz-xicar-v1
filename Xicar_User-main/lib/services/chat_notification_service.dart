import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Global singleton that listens for incoming chat messages on the active
/// booking and fires a local notification when the driver sends a message
/// (and the user is NOT currently viewing the chat screen).
class ChatNotificationService {
  ChatNotificationService._();
  static final ChatNotificationService instance = ChatNotificationService._();

  StreamSubscription<QuerySnapshot>? _chatSubscription;
  String? _activeBookingId;

  /// Set to `true` when MessagesScreen is visible so we don't double-alert.
  bool isChatScreenOpen = false;

  /// Timestamp from when we start listening – we only notify for messages
  /// that arrive *after* this so we don't replay old history.
  DateTime? _listeningSince;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  /// Begin listening for driver messages on [bookingId].
  void startListening(String bookingId) {
    if (_activeBookingId == bookingId) return; // already listening
    stopListening();

    _activeBookingId = bookingId;
    _listeningSince = DateTime.now();

    _chatSubscription = FirebaseFirestore.instance
        .collection('messages')
        .doc(bookingId)
        .collection('chat')
        .orderBy('timestamp', descending: true)
        .limit(1)
        .snapshots()
        .listen(_onChatSnapshot);

  }

  /// Stop listening (ride ended / cancelled / user logged out).
  void stopListening() {
    _chatSubscription?.cancel();
    _chatSubscription = null;
    _activeBookingId = null;
    _listeningSince = null;
  }

  void _onChatSnapshot(QuerySnapshot snapshot) {
    if (snapshot.docs.isEmpty) return;

    final doc = snapshot.docs.first;
    final data = doc.data() as Map<String, dynamic>;

    // Only care about messages from the driver
    if (data['senderType'] != 'driver') return;

    // Ignore messages older than when we started listening
    final ts = data['timestamp'] as Timestamp?;
    if (ts == null) return;
    if (_listeningSince != null && ts.toDate().isBefore(_listeningSince!)) return;

    // Don't notify if the chat screen is currently open
    if (isChatScreenOpen) return;

    // Don't notify about our own messages
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUid != null && data['senderId'] == currentUid) return;

    final senderName = data['senderName'] ?? 'Driver';
    final messageText = data['text'] ?? '';

    _showNotification(senderName, messageText);
  }

  Future<void> _showNotification(String senderName, String messageText) async {
    const androidDetails = AndroidNotificationDetails(
      'chat_messages',
      'Chat Messages',
      channelDescription: 'Notifications for in-ride chat messages',
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      playSound: true,
      enableVibration: true,
      icon: '@mipmap/ic_launcher',
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: 'default',
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.show(
      'chat_message'.hashCode, // fixed ID so successive messages replace each other
      '💬 $senderName',
      messageText,
      details,
      payload: 'chat:$_activeBookingId',
    );

  }
}
