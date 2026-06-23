# XICAR Live Chat System - Complete Documentation

## 📋 Table of Contents
1. [System Overview](#system-overview)
2. [Firestore Structure](#firestore-structure)
3. [User Flow](#user-flow)
4. [Agent Request Flow](#agent-request-flow)
5. [Auto-Close Mechanism](#auto-close-mechanism)
6. [Push Notifications](#push-notifications)
7. [API Integration](#api-integration)
8. [Web Implementation Guide](#web-implementation-guide)

---

## 🎯 System Overview

The XICAR Live Chat is a hybrid AI-powered customer support system with human agent escalation capabilities. It features:

- **AI-First Support**: Google Gemini 2.0-flash API handles initial customer queries
- **Agent Escalation**: Users can request human agent support
- **Auto-Close**: Sessions close after 5 minutes of inactivity
- **Push Notifications**: Real-time notifications when AI/agent replies
- **Support Tickets**: Automatic ticket creation on chat close

---

## 🗄️ Firestore Structure

### Collection: `liveChat`
**Document ID**: `{userId}` (User's Firebase UID)

```javascript
{
  // User Information
  "userId": "abc123xyz",                    // Firebase Auth UID
  "userName": "Juan Dela Cruz",             // User's display name
  "userEmail": "juan@example.com",          // User's email
  "userProfileUrl": "https://...",          // Profile photo URL (optional)
  
  // Chat Status
  "agentRequested": false,                  // Boolean: Is user waiting for human agent?
  "isClosed": false,                        // Boolean: Is chat session closed?
  
  // Timestamps
  "createdAt": Timestamp,                   // When chat session started
  "updatedAt": Timestamp,                   // Last update time
  "lastMessageAt": Timestamp,               // Last message timestamp
  "closedAt": Timestamp,                    // When session closed (if closed)
  "agentRequestedAt": Timestamp,            // When agent was requested (if applicable)
  
  // Metadata
  "lastMessageBy": "ai",                    // "user" | "ai" | "agent"
  "closedReason": "Inactivity - 5 minutes", // Reason for closing (if closed)
  
  // Messages Array
  "messages": [
    {
      "text": "Hello, how can I help?",
      "isUser": false,                      // true = user message, false = AI/agent message
      "timestamp": Timestamp
    },
    {
      "text": "I need help with my ride",
      "isUser": true,
      "timestamp": Timestamp
    }
  ]
}
```

---

## 👤 User Flow

### 1. Chat Initialization
```dart
void initState() {
  super.initState();
  _loadChatHistory();           // Load from SharedPreferences (local cache)
  _listenToAgentRequestStatus(); // Listen to Firestore for agent status
  _startInactivityTimer();      // Start 5-minute auto-close timer
}
```

### 2. Sending a Message

**User Action**: User types and sends message

**Flutter Code**:
```dart
void _sendMessage() {
  final text = _messageController.text.trim();
  if (text.isEmpty) return;
  
  // Reset 5-minute timer
  _startInactivityTimer();
  
  // Add to local UI
  _addUserMessage(text);
  
  // Save to Firestore
  _saveMessageToFirestore(text, isUser: true);
  
  // Get AI response (if not in agent mode)
  if (!_isAgentMode) {
    _getAIResponse(text);
  }
}
```

**Firestore Update**:
```javascript
// Document: liveChat/{userId}
{
  "messages": [
    // ... existing messages,
    {
      "text": "User's message here",
      "isUser": true,
      "timestamp": Timestamp.now()
    }
  ],
  "lastMessageAt": Timestamp.now(),
  "lastMessageBy": "user",
  "isClosed": false,
  "updatedAt": Timestamp.now()
}
```

### 3. Receiving AI Response

**API Call to Google Gemini**:
```dart
Future<Map<String, dynamic>> chat(String userMessage, String userId) async {
  // Build conversation history
  final conversationHistory = [...];
  
  // API Request to Gemini
  final response = await http.post(
    Uri.parse(XicarAIConfig.apiEndpoint),
    headers: {'Content-Type': 'application/json'},
    body: json.encode({
      'contents': conversationHistory,
      'generationConfig': {
        'temperature': 0.7,
        'maxOutputTokens': 800,
      }
    }),
  );
  
  // Parse response and format
  final aiText = parseResponse(response);
  
  return {
    'text': aiText,
    'bookingCards': bookingCards, // If fetched booking data
  };
}
```

**Save AI Response to Firestore**:
```dart
_saveMessageToFirestore(aiResponse, isUser: false);
```

**Firestore Update**:
```javascript
{
  "messages": [
    // ... previous messages,
    {
      "text": "AI's response here",
      "isUser": false,
      "timestamp": Timestamp.now()
    }
  ],
  "lastMessageAt": Timestamp.now(),
  "lastMessageBy": "ai"
}
```

---

## 🙋 Agent Request Flow

### Step 1: User Requests Agent

**UI Trigger**: User clicks "Talk to Agent" suggestion button

**Flutter Code**:
```dart
void _handleAgentRequest() {
  // Show typing indicator
  setState(() => _isTyping = true);
  
  // Update Firestore
  _updateAgentRequestStatus(true);
  
  // Show agent transfer message
  Future.delayed(Duration(milliseconds: 1000), () {
    final agentMessage = XicarAIService.getAgentTransferResponse();
    _addBotMessage(agentMessage, suggestions: [
      '📞 Call support',
      '📧 Email us',
      'Cancel request',
    ]);
  });
}
```

**Firestore Update**:
```javascript
// Document: liveChat/{userId}
{
  "agentRequested": true,
  "agentRequestedAt": Timestamp.now(),
  "lastMessageBy": "ai",
  "isClosed": false
}
```

### Step 2: Real-time Listener (User Side)

**Flutter Listener**:
```dart
void _listenToAgentRequestStatus() {
  final user = FirebaseAuth.instance.currentUser;
  
  FirebaseFirestore.instance
    .collection('liveChat')
    .doc(user.uid)
    .snapshots()
    .listen((snapshot) {
      if (snapshot.exists) {
        final agentRequested = snapshot.data()?['agentRequested'] ?? false;
        setState(() {
          _agentRequested = agentRequested;
          _isAgentMode = agentRequested;
        });
      }
    });
}
```

### Step 3: Agent Dashboard (Web - To Be Implemented)

**Query for Pending Chats**:
```javascript
// Get all active chats waiting for agent
const pendingChats = await db.collection('liveChat')
  .where('agentRequested', '==', true)
  .where('isClosed', '==', false)
  .orderBy('agentRequestedAt', 'desc')
  .get();

// Display list to agent
pendingChats.forEach(chat => {
  console.log({
    userId: chat.id,
    userName: chat.data().userName,
    userEmail: chat.data().userEmail,
    lastMessage: chat.data().messages[chat.data().messages.length - 1].text,
    waitingSince: chat.data().agentRequestedAt
  });
});
```

### Step 4: Agent Sends Message (Web)

**Agent Dashboard Code**:
```javascript
async function sendAgentMessage(userId, messageText) {
  const chatRef = db.collection('liveChat').doc(userId);
  
  await chatRef.update({
    messages: firebase.firestore.FieldValue.arrayUnion({
      text: messageText,
      isUser: false,  // false = agent message
      timestamp: firebase.firestore.Timestamp.now()
    }),
    lastMessageAt: firebase.firestore.Timestamp.now(),
    lastMessageBy: 'agent'
  });
  
  console.log('Agent message sent to', userId);
}
```

### Step 5: User Receives Agent Message

**Flutter receives update via Firestore listener** → Shows message in chat UI → Push notification sent (via Cloud Function)

---

## ⏱️ Auto-Close Mechanism

### How It Works

**5-Minute Inactivity Timer**:
```dart
Timer? _inactivityTimer;

void _startInactivityTimer() {
  // Cancel existing timer
  _inactivityTimer?.cancel();
  
  // Start new 5-minute timer
  _inactivityTimer = Timer(const Duration(minutes: 5), () {
    if (mounted) {
      _autoCloseChat();
    }
  });
}
```

**Timer Resets On**:
- User sends a message
- User opens chat screen

**Auto-Close Logic**:
```dart
Future<void> _autoCloseChat() async {
  if (_messages.isEmpty) return;
  
  final user = FirebaseAuth.instance.currentUser;
  
  // 1. Mark as closed in Firestore
  await FirebaseFirestore.instance
    .collection('liveChat')
    .doc(user.uid)
    .update({
      'isClosed': true,
      'closedAt': FieldValue.serverTimestamp(),
      'closedReason': 'Inactivity - 5 minutes',
    });
  
  // 2. Create support ticket from conversation
  await _createTicketFromConversation();
  
  // 3. Clear local chat
  setState(() {
    _messages.clear();
    _chatHistory.clear();
    _isAgentMode = false;
    _agentRequested = false;
  });
  
  // 4. Show notification
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('Chat closed due to inactivity. Ticket created.'),
    ),
  );
}
```

---

## 🧹 Clear Chat Feature

### User-Initiated Chat Clearing

Users can manually clear their chat using the **three-dot menu** (⋮) in the top-right corner. This feature:

1. **Creates a Support Ticket** from the current conversation
2. **Archives the Chat** to `liveChatHistory` collection with incremented session number
3. **Clears the UI** and starts a fresh chat session
4. **Preserves History** - old chats are never deleted, only moved to history

**Location**: Three-dot menu → "Clear Chat"

### Clear Chat Flow

```dart
Future<void> _clearChatAndCreateTicket() async {
  final user = FirebaseAuth.instance.currentUser;
  
  // 1. Create ticket from current conversation
  if (_messages.isNotEmpty) {
    await _createTicketFromConversation();
  }
  
  // 2. Get session number (count existing archived sessions)
  final historyQuery = await FirebaseFirestore.instance
      .collection('liveChatHistory')
      .where('userId', isEqualTo: user.uid)
      .get();
  
  final sessionNumber = historyQuery.docs.length + 1;
  
  // 3. Archive current chat to liveChatHistory collection
  final liveChatDoc = await FirebaseFirestore.instance
      .collection('liveChat')
      .doc(user.uid)
      .get();
  
  if (liveChatDoc.exists) {
    await FirebaseFirestore.instance
        .collection('liveChatHistory')
        .add({
      ...liveChatDoc.data()!,
      'isClosed': true,
      'closedAt': FieldValue.serverTimestamp(),
      'closedReason': 'User cleared chat',
      'sessionNumber': sessionNumber,
      'originalChatId': user.uid,
    });
  }
  
  // 4. Delete active chat document
  await FirebaseFirestore.instance
      .collection('liveChat')
      .doc(user.uid)
      .delete();
  
  // 5. Clear local UI
  setState(() {
    _messages.clear();
    _chatHistory.clear();
    _isAgentMode = false;
    _agentRequested = false;
  });
  
  // 6. Show welcome message for new session
  _addBotMessage('Previous chat saved! How can I help you?', isWelcome: true);
}
```

### Chat History Storage

**Collection**: `liveChatHistory`

**Document Structure**:
```javascript
{
  // All fields from original liveChat document, PLUS:
  "sessionNumber": 1,                      // Incremented session number
  "originalChatId": "abc123xyz",           // Original user ID
  "isClosed": true,                        // Always true in history
  "closedAt": Timestamp,                   // When archived
  "closedReason": "User cleared chat",     // Reason for archiving
  
  // Original chat data preserved:
  "userId": "abc123xyz",
  "userName": "Juan Dela Cruz",
  "userEmail": "juan@example.com",
  "messages": [...],                       // Full conversation preserved
  "createdAt": Timestamp,                  // Original creation time
  // ... all other original fields
}
```

### Querying Chat History (Web Dashboard)

**Get All Sessions for a User**:
```javascript
// Get all archived chat sessions for a specific user
const userChatHistory = await db.collection('liveChatHistory')
  .where('userId', '==', userId)
  .orderBy('sessionNumber', 'desc')
  .get();

userChatHistory.forEach(session => {
  console.log({
    sessionNumber: session.data().sessionNumber,
    closedReason: session.data().closedReason,
    messageCount: session.data().messages.length,
    closedAt: session.data().closedAt
  });
});
```

**Get Latest Archived Session**:
```javascript
const latestSession = await db.collection('liveChatHistory')
  .where('userId', '==', userId)
  .orderBy('sessionNumber', 'desc')
  .limit(1)
  .get();
```

### Support Ticket Creation
```dart
Future<void> _createTicketFromConversation() async {
  // Get last 10 messages
  String conversationSummary = '';
  int messagesToInclude = min(_messages.length, 10);
  
  for (int i = _messages.length - messagesToInclude; i < _messages.length; i++) {
    final msg = _messages[i];
    conversationSummary += '${msg.isUser ? "User" : "AI"}: ${msg.text}\n';
  }
  
  // Create ticket in Firestore
  await FirebaseFirestore.instance
    .collection('contact_us')
    .add({
      'userId': user.uid,
      'email': user.email,
      'issueType': 'Auto-closed Chat Session',
      'description': 'Chat auto-closed after 5 minutes.\n\n$conversationSummary',
      'createdAt': FieldValue.serverTimestamp(),
      'status': 'pending',
      'autoGenerated': true,
    });
}
```

---

## 🔔 Push Notifications

### Cloud Function: `notifyUserOnChatReply`

**Trigger**: Firestore `liveChat/{userId}` document updated

**Location**: `functions/index.js`

**Code**:
```javascript
exports.notifyUserOnChatReply = onDocumentUpdated(
  {
    document: "liveChat/{userId}",
    region: "us-central1",
  },
  async (event) => {
    const beforeData = event.data.before.data();
    const afterData = event.data.after.data();
    const userId = event.params.userId;

    // Check for new message
    const beforeMessages = beforeData.messages || [];
    const afterMessages = afterData.messages || [];

    if (afterMessages.length <= beforeMessages.length) {
      return null; // No new message
    }

    // Get latest message
    const latestMessage = afterMessages[afterMessages.length - 1];

    // Only notify if message is from AI/agent (not user)
    if (latestMessage.isUser === true) {
      return null;
    }

    // Get user's FCM token
    const userDoc = await admin.firestore()
      .collection("users")
      .doc(userId)
      .get();

    const fcmToken = userDoc.data().fcmToken;
    if (!fcmToken) return null;

    // Determine sender
    const isAgentMode = afterData.agentRequested || false;
    const senderName = isAgentMode 
      ? "XICAR Support Agent" 
      : "XICAR AI Assistant";

    // Send notification
    const message = {
      token: fcmToken,
      notification: {
        title: senderName,
        body: latestMessage.text.substring(0, 100) + "...",
      },
      data: {
        type: "chat_reply",
        userId: userId,
        isAgentMode: isAgentMode.toString(),
      },
      android: {
        priority: "high",
        notification: {
          sound: "default",
          channelId: "chat_channel",
        },
      },
    };

    await admin.messaging().send(message);
  }
);
```

**Notification Received on User's Phone**:
```
Title: XICAR AI Assistant (or "XICAR Support Agent")
Body: "Here are your recent rides! You have 3 completed..."
```

---

## 🌐 Web Implementation Guide

### For Agent Dashboard (Website)

#### 1. Setup Firebase Web SDK

```html
<!-- Firebase -->
<script src="https://www.gstatic.com/firebasejs/9.x.x/firebase-app-compat.js"></script>
<script src="https://www.gstatic.com/firebasejs/9.x.x/firebase-firestore-compat.js"></script>
<script src="https://www.gstatic.com/firebasejs/9.x.x/firebase-auth-compat.js"></script>

<script>
  // Initialize Firebase
  const firebaseConfig = {
    apiKey: "YOUR_API_KEY",
    authDomain: "xicarv2.firebaseapp.com",
    projectId: "xicarv2",
    // ... other config
  };
  firebase.initializeApp(firebaseConfig);
  const db = firebase.firestore();
</script>
```

#### 2. Agent Login

```javascript
// Agent authentication
async function loginAgent(email, password) {
  try {
    await firebase.auth().signInWithEmailAndPassword(email, password);
    console.log('Agent logged in');
    loadPendingChats();
  } catch (error) {
    console.error('Login error:', error);
  }
}
```

#### 3. Load Pending Chats

```javascript
function loadPendingChats() {
  db.collection('liveChat')
    .where('agentRequested', '==', true)
    .where('isClosed', '==', false)
    .orderBy('agentRequestedAt', 'desc')
    .onSnapshot((snapshot) => {
      const chatList = document.getElementById('chat-list');
      chatList.innerHTML = '';
      
      snapshot.forEach((doc) => {
        const chat = doc.data();
        const userId = doc.id;
        
        // Create chat preview card
        const chatCard = `
          <div class="chat-card" onclick="openChat('${userId}')">
            <img src="${chat.userProfileUrl || 'default-avatar.png'}" 
                 class="avatar">
            <div class="chat-info">
              <h4>${chat.userName}</h4>
              <p>${chat.userEmail}</p>
              <small>Waiting since: ${formatTime(chat.agentRequestedAt)}</small>
            </div>
            <span class="badge">NEW</span>
          </div>
        `;
        
        chatList.innerHTML += chatCard;
      });
    });
}
```

#### 4. Open Chat Window

```javascript
function openChat(userId) {
  // Store active chat ID
  window.activeChat = userId;
  
  // Listen to messages in real-time
  db.collection('liveChat')
    .doc(userId)
    .onSnapshot((doc) => {
      if (!doc.exists) return;
      
      const chat = doc.data();
      const messagesContainer = document.getElementById('messages');
      messagesContainer.innerHTML = '';
      
      // Display all messages
      chat.messages.forEach((msg) => {
        const messageDiv = document.createElement('div');
        messageDiv.className = msg.isUser ? 'user-message' : 'agent-message';
        messageDiv.innerHTML = `
          <p>${msg.text}</p>
          <small>${formatTime(msg.timestamp)}</small>
        `;
        messagesContainer.appendChild(messageDiv);
      });
      
      // Scroll to bottom
      messagesContainer.scrollTop = messagesContainer.scrollHeight;
    });
}
```

#### 5. Send Agent Message

```javascript
async function sendMessage() {
  const messageInput = document.getElementById('message-input');
  const messageText = messageInput.value.trim();
  
  if (!messageText || !window.activeChat) return;
  
  const chatRef = db.collection('liveChat').doc(window.activeChat);
  
  await chatRef.update({
    messages: firebase.firestore.FieldValue.arrayUnion({
      text: messageText,
      isUser: false,  // Agent message
      timestamp: firebase.firestore.Timestamp.now()
    }),
    lastMessageAt: firebase.firestore.Timestamp.now(),
    lastMessageBy: 'agent',
    updatedAt: firebase.firestore.Timestamp.now()
  });
  
  messageInput.value = '';
  console.log('Message sent!');
}
```

#### 6. Close Chat Session

```javascript
async function closeChat(userId) {
  await db.collection('liveChat')
    .doc(userId)
    .update({
      isClosed: true,
      closedAt: firebase.firestore.Timestamp.now(),
      closedReason: 'Resolved by agent',
      agentRequested: false
    });
  
  console.log('Chat closed');
  loadPendingChats(); // Refresh list
}
```

---

## 📱 API Integration Summary

### Google Gemini API

**Endpoint**: `https://generativelanguage.googleapis.com/v1/models/gemini-2.0-flash:generateContent`

**Request**:
```json
{
  "contents": [
    {
      "role": "user",
      "parts": [{"text": "User's message here"}]
    }
  ],
  "generationConfig": {
    "temperature": 0.7,
    "maxOutputTokens": 800
  }
}
```

**Response**:
```json
{
  "candidates": [
    {
      "content": {
        "parts": [
          {"text": "AI's response here"}
        ]
      }
    }
  ]
}
```

### Firebase Cloud Messaging (FCM)

**Send from Cloud Function**:
```javascript
const message = {
  token: userFcmToken,
  notification: {
    title: "XICAR AI Assistant",
    body: "Your message preview..."
  },
  data: {
    type: "chat_reply",
    userId: userId
  }
};

await admin.messaging().send(message);
```

---

## 🔐 Security Rules

### Firestore Rules for `liveChat`

```javascript
match /liveChat/{userId} {
  // Users can only read/write their own chat
  allow read, write: if request.auth != null 
                     && request.auth.uid == userId;
  
  // Agents can read all chats (requires custom claim)
  allow read: if request.auth != null 
              && request.auth.token.isAgent == true;
  
  // Agents can write to any chat
  allow write: if request.auth != null 
               && request.auth.token.isAgent == true;
}
```

---

## 📊 Analytics & Monitoring

### Key Metrics to Track

1. **Average Response Time**: Time between user message and AI response
2. **Agent Request Rate**: % of chats that request human agent
3. **Auto-Close Rate**: % of chats closed due to inactivity
4. **User Satisfaction**: Post-chat ratings
5. **Message Volume**: Messages per day/hour

### Firebase Analytics Events

```dart
// Log when chat starts
FirebaseAnalytics.instance.logEvent(
  name: 'chat_started',
  parameters: {'user_id': userId},
);

// Log when agent requested
FirebaseAnalytics.instance.logEvent(
  name: 'agent_requested',
  parameters: {'user_id': userId},
);

// Log when chat closes
FirebaseAnalytics.instance.logEvent(
  name: 'chat_closed',
  parameters: {
    'user_id': userId,
    'reason': closedReason,
    'duration': chatDuration,
  },
);
```

---

## 🚀 Deployment Checklist

- [ ] Deploy Cloud Functions: `firebase deploy --only functions`
- [ ] Set up Firestore indexes for queries
- [ ] Configure FCM for push notifications
- [ ] Set up SendGrid for email notifications
- [ ] Test Gemini API integration
- [ ] Create agent dashboard website
- [ ] Set up monitoring and alerts
- [ ] Train support team on agent dashboard

---

## 📝 Summary

The XICAR Live Chat system is a complete customer support solution with:

✅ **AI-powered responses** using Google Gemini  
✅ **Human agent escalation** with real-time updates  
✅ **Auto-close after 5 minutes** of inactivity  
✅ **Push notifications** when AI/agent replies  
✅ **Support ticket creation** on chat close  
✅ **Firestore database** with userId as document ID  
✅ **User profile information** (name, email, photo)  
✅ **Web dashboard ready** for agent implementation  

This system provides excellent customer support while minimizing the need for human agents, but allows seamless escalation when needed.

---

**Last Updated**: November 1, 2025  
**Version**: 1.0  
**Author**: Ellie (Lead Developer)
