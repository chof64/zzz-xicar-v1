# XICAR Live Chat System - Complete Breakdown

## 📋 Table of Contents
1. [System Overview](#system-overview)
2. [Architecture](#architecture)
3. [User Flow](#user-flow)
4. [Agent Request Flow](#agent-request-flow)
5. [Database Structure](#database-structure)
6. [Key Features](#key-features)
7. [Implementation Guide for Website](#implementation-guide-for-website)

---

## 🎯 System Overview

The XICAR Live Chat is a **hybrid AI-to-Human support system** that:
- Starts with AI assistance (Google Gemini 2.0-flash)
- Allows escalation to human agents
- Auto-saves conversations as support tickets
- Automatically closes inactive sessions after 5 minutes
- Stores chat history locally (SharedPreferences) and remotely (Firestore)

---

## 🏗️ Architecture

### Tech Stack
```
Frontend (Flutter App)
    ↓
AI Service (Google Gemini API)
    ↓
Firebase Firestore (Database)
    ↓
Admin Dashboard (for human agents - future)
```

### Data Flow
```
User Input → AI Processing → Response Generation → UI Display
                ↓
         Save to Firestore
                ↓
         Cache Locally
```

---

## 👤 User Flow

### 1. **Chat Initialization**
```dart
// On screen load
void initState() {
  _loadChatHistory();        // Load from local cache
  _listenToAgentRequestStatus(); // Listen for agent assignment
  _startInactivityTimer();   // Start 5-min auto-close timer
}
```

**What happens:**
- Loads previous chat from `SharedPreferences` (local storage)
- Shows welcome message if first time
- Starts listening to Firestore for agent status changes
- Starts 5-minute inactivity countdown

---

### 2. **User Sends Message**

```dart
void _sendMessage() {
  final text = _messageController.text.trim();
  
  // Reset 5-minute timer
  _startInactivityTimer();
  
  // Add to UI
  _addUserMessage(text);
  
  // Save to Firestore
  _saveMessageToFirestore(text, isUser: true);
  
  // Get AI response (if not in agent mode)
  if (!_isAgentMode) {
    _getAIResponse(text);
  }
}
```

**What happens:**
1. User types and sends message
2. Timer resets (prevents auto-close)
3. Message added to chat UI
4. Message saved to Firestore: `liveChat/{userId}/messages[]`
5. If AI mode: Get AI response
6. If agent mode: Queue for human agent

---

### 3. **AI Response Generation**

```dart
Future<void> _getAIResponse(String userMessage) async {
  setState(() => _isTyping = true);
  
  // Add to chat history for context
  _chatHistory.add({'role': 'user', 'text': userMessage});
  
  // Call AI service
  final responseData = await XicarAIService.chat(
    userMessage, 
    _chatHistory, 
    userId
  );
  
  // Extract response
  final aiText = responseData['text'];
  final bookingCards = responseData['bookingCards'];
  final ticketCards = responseData['ticketCards'];
  
  // Display in UI
  _addBotMessage(
    aiText,
    bookingCards: bookingCards,
    ticketCards: ticketCards,
    suggestions: ['My Rides', 'Wallet', 'Talk to Agent']
  );
  
  setState(() => _isTyping = false);
}
```

**What happens:**
1. Shows "typing..." indicator
2. Sends user message + conversation history to Gemini AI
3. AI analyzes request and may:
   - Fetch booking history from Firestore
   - Check wallet balance
   - Retrieve support tickets
   - Answer questions
4. Returns structured response with:
   - Text message
   - Optional booking cards
   - Optional ticket cards
   - Suggestion chips
5. UI displays response in beautiful cards

---

## 👨‍💼 Agent Request Flow

### Step 1: User Requests Agent

```dart
void _handleAgentRequest() {
  setState(() => _isTyping = true);
  
  // Update Firestore
  _updateAgentRequestStatus(true);
  
  // Show confirmation message
  _addBotMessage(
    "Connecting you to a human agent...",
    suggestions: ['📞 Call support', '📧 Email us', 'Cancel request']
  );
}
```

**Firestore Update:**
```javascript
liveChat/{userId} = {
  agentRequested: true,
  agentRequestedAt: Timestamp.now(),
  messages: [...],
  lastMessageAt: Timestamp.now()
}
```

---

### Step 2: Real-time Agent Status Listener

```dart
void _listenToAgentRequestStatus() {
  FirebaseFirestore.instance
    .collection('liveChat')
    .doc(userId)
    .snapshots()
    .listen((snapshot) {
      final agentRequested = snapshot.data()?['agentRequested'] ?? false;
      final agentId = snapshot.data()?['agentId'];
      final agentName = snapshot.data()?['agentName'];
      
      setState(() {
        _isAgentMode = agentRequested;
        _agentRequested = agentRequested;
      });
      
      // Show "Agent joined" message when assigned
      if (agentId != null && agentName != null) {
        _showAgentJoinedMessage(agentName);
      }
    });
}
```

**What happens:**
- App listens to Firestore document in real-time
- When admin assigns an agent, document updates:
  ```javascript
  {
    agentRequested: true,
    agentId: "agent_123",
    agentName: "John Doe",
    agentJoinedAt: Timestamp.now()
  }
  ```
- User sees: "John Doe has joined the chat"

---

### Step 3: Agent Dashboard (Admin Side - To Be Built)

**Future Implementation:**

```javascript
// Admin dashboard queries pending requests
const pendingChats = await firestore
  .collection('liveChat')
  .where('agentRequested', '==', true)
  .where('agentId', '==', null)
  .orderBy('agentRequestedAt', 'desc')
  .get();

// Agent claims chat
await firestore.collection('liveChat').doc(userId).update({
  agentId: currentAgent.id,
  agentName: currentAgent.name,
  agentJoinedAt: firebase.firestore.FieldValue.serverTimestamp()
});

// Agent sends message
await firestore.collection('liveChat').doc(userId).update({
  messages: firebase.firestore.FieldValue.arrayUnion({
    text: "Hello! I'm here to help.",
    isUser: false,
    isAgent: true,
    agentName: currentAgent.name,
    timestamp: firebase.firestore.FieldValue.serverTimestamp()
  })
});
```

---

## 🗄️ Database Structure

### Firestore Collections

#### 1. `liveChat/{userId}`
```javascript
{
  userId: "user_123",
  agentRequested: false,
  agentId: null,              // Set when agent joins
  agentName: null,            // Agent's display name
  agentRequestedAt: null,     // Timestamp
  agentJoinedAt: null,        // Timestamp
  lastMessageAt: Timestamp,
  messages: [
    {
      text: "Hello!",
      isUser: true,
      isAgent: false,
      timestamp: Timestamp,
      imageUrl: null          // Optional
    },
    {
      text: "Hi! How can I help?",
      isUser: false,
      isAgent: false,         // AI message
      timestamp: Timestamp,
      suggestions: ["My rides", "Wallet"]
    }
  ]
}
```

#### 2. `contact_us/` (Support Tickets)
```javascript
{
  userId: "user_123",
  email: "user@example.com",
  issueType: "Auto-closed Chat Session",
  description: "Chat auto-closed after 5 min...",
  createdAt: Timestamp,
  status: "pending",           // pending, in-progress, resolved
  autoGenerated: true,         // If created by auto-close
  assignedTo: null             // Agent ID
}
```

---

## ⚡ Key Features

### 1. **Auto-Close After 5 Minutes**
```dart
Timer? _inactivityTimer;

void _startInactivityTimer() {
  _inactivityTimer?.cancel();
  
  _inactivityTimer = Timer(Duration(minutes: 5), () {
    _autoCloseChat();
  });
}

Future<void> _autoCloseChat() async {
  // Create support ticket from conversation
  await _createTicketFromConversation();
  
  // Clear chat
  _messages.clear();
  _chatHistory.clear();
  
  // Show notification
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Chat closed due to inactivity'))
  );
  
  // Add welcome message again
  _addWelcomeMessage();
}
```

**Purpose:**
- Treats each chat session as a separate ticket
- Prevents abandoned conversations
- Auto-creates support ticket with last 10 messages

---

### 2. **Smart Contact Info Cards**
```dart
Widget _buildFormattedText(String text, bool isUser) {
  // Detects email and Facebook in AI response
  final hasEmail = text.contains('support@xicarapp.com');
  final hasFacebook = text.contains('facebook.com');
  
  if (!isUser && (hasEmail || hasFacebook)) {
    return Column(
      children: [
        _buildContactInfoCard(
          icon: Icons.email,
          title: 'Email Us',
          value: 'support@xicarapp.com',
          color: Colors.blue,
          onTap: () => copyToClipboard()
        ),
        _buildContactInfoCard(
          icon: Icons.facebook,
          title: 'Facebook Page',
          value: 'XICAR Taxi Official',
          color: Color(0xFF1877F2),
          onTap: () => copyToClipboard()
        ),
      ],
    );
  }
  
  return Text(text);
}
```

**Result:**
- AI mentions email → Beautiful blue gradient card appears
- AI mentions Facebook → Facebook-blue card appears
- Tap to copy to clipboard

---

### 3. **Beautiful Suggestion Cards**
```dart
Widget _buildSuggestionCard(String suggestion) {
  return Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [Colors.blue[500]!, Colors.blue[400]!],
      ),
      borderRadius: BorderRadius.circular(12),
      boxShadow: [
        BoxShadow(
          color: Colors.blue.withOpacity(0.3),
          blurRadius: 6,
        ),
      ],
    ),
    child: Row(
      children: [
        Icon(Icons.chat_bubble_outline, color: Colors.white),
        Text(suggestion, style: TextStyle(color: Colors.white)),
      ],
    ),
  );
}
```

**Features:**
- Gradient backgrounds (blue or orange)
- Icon + text
- Elevated shadow
- Tap to auto-send

---

### 4. **Booking & Ticket Cards**

AI can display structured data in cards:

```dart
_addBotMessage(
  "Here are your recent rides!",
  bookingCards: [
    {
      'id': 'booking_123',
      'pickupLocation': 'SM Manila',
      'destination': 'Makati City Hall',
      'totalFare': 245.50,
      'driverName': 'Juan Dela Cruz',
      'completedAt': Timestamp
    }
  ]
);
```

**UI Displays:**
- Green pickup dot → Dotted line → Red destination pin
- Driver profile photo (circular)
- Rating stars
- Payment method
- "Details" and "Report" buttons

---

## 🌐 Implementation Guide for Website

### 1. **Backend Setup**

#### Option A: Firebase (Recommended)
```javascript
// Firebase Config
const firebaseConfig = {
  apiKey: "YOUR_API_KEY",
  projectId: "xicarv2",
  // ... other config
};

firebase.initializeApp(firebaseConfig);
const db = firebase.firestore();
const auth = firebase.auth();
```

#### Option B: Node.js + Socket.io
```javascript
const io = require('socket.io')(server);

io.on('connection', (socket) => {
  socket.on('user_message', async (data) => {
    // Save to database
    await saveMessage(data.userId, data.text, true);
    
    // Get AI response
    const aiResponse = await getGeminiResponse(data.text);
    socket.emit('ai_message', aiResponse);
  });
  
  socket.on('request_agent', async (data) => {
    // Update database
    await db.collection('liveChat').doc(data.userId).update({
      agentRequested: true,
      agentRequestedAt: new Date()
    });
    
    // Notify admin dashboard
    io.to('admin_room').emit('new_agent_request', {
      userId: data.userId,
      userName: data.userName
    });
  });
});
```

---

### 2. **Frontend Setup (React Example)**

```javascript
import { useState, useEffect } from 'react';
import { db } from './firebase';

function LiveChat({ userId }) {
  const [messages, setMessages] = useState([]);
  const [isAgentMode, setIsAgentMode] = useState(false);
  const [inputText, setInputText] = useState('');
  
  // Listen to agent status
  useEffect(() => {
    const unsubscribe = db
      .collection('liveChat')
      .doc(userId)
      .onSnapshot((doc) => {
        const data = doc.data();
        setIsAgentMode(data?.agentRequested || false);
        setMessages(data?.messages || []);
      });
    
    return () => unsubscribe();
  }, [userId]);
  
  // Send message
  const sendMessage = async () => {
    const newMessage = {
      text: inputText,
      isUser: true,
      timestamp: new Date()
    };
    
    // Update Firestore
    await db.collection('liveChat').doc(userId).update({
      messages: firebase.firestore.FieldValue.arrayUnion(newMessage),
      lastMessageAt: firebase.firestore.FieldValue.serverTimestamp()
    });
    
    // Get AI response if not in agent mode
    if (!isAgentMode) {
      const aiResponse = await fetch('/api/ai/chat', {
        method: 'POST',
        body: JSON.stringify({ message: inputText, userId })
      });
      const data = await aiResponse.json();
      
      await db.collection('liveChat').doc(userId).update({
        messages: firebase.firestore.FieldValue.arrayUnion({
          text: data.response,
          isUser: false,
          timestamp: new Date()
        })
      });
    }
    
    setInputText('');
  };
  
  return (
    <div className="chat-container">
      <div className="messages">
        {messages.map((msg, idx) => (
          <div key={idx} className={msg.isUser ? 'user-msg' : 'bot-msg'}>
            {msg.text}
          </div>
        ))}
      </div>
      
      <input 
        value={inputText}
        onChange={(e) => setInputText(e.target.value)}
        onKeyPress={(e) => e.key === 'Enter' && sendMessage()}
      />
    </div>
  );
}
```

---

### 3. **Admin Dashboard (Agent Interface)**

```javascript
function AgentDashboard() {
  const [pendingChats, setPendingChats] = useState([]);
  const [activeChat, setActiveChat] = useState(null);
  
  // Load pending agent requests
  useEffect(() => {
    const unsubscribe = db
      .collection('liveChat')
      .where('agentRequested', '==', true)
      .where('agentId', '==', null)
      .onSnapshot((snapshot) => {
        const chats = snapshot.docs.map(doc => ({
          id: doc.id,
          ...doc.data()
        }));
        setPendingChats(chats);
      });
    
    return () => unsubscribe();
  }, []);
  
  // Claim chat
  const claimChat = async (chatId) => {
    await db.collection('liveChat').doc(chatId).update({
      agentId: currentAgent.id,
      agentName: currentAgent.name,
      agentJoinedAt: firebase.firestore.FieldValue.serverTimestamp()
    });
    
    setActiveChat(chatId);
  };
  
  // Send message as agent
  const sendAgentMessage = async (text) => {
    await db.collection('liveChat').doc(activeChat).update({
      messages: firebase.firestore.FieldValue.arrayUnion({
        text,
        isUser: false,
        isAgent: true,
        agentName: currentAgent.name,
        timestamp: new Date()
      })
    });
  };
  
  return (
    <div className="admin-dashboard">
      <div className="pending-chats">
        <h3>Pending Requests ({pendingChats.length})</h3>
        {pendingChats.map(chat => (
          <div key={chat.id} onClick={() => claimChat(chat.id)}>
            User: {chat.userId}
            Waiting: {getWaitTime(chat.agentRequestedAt)}
          </div>
        ))}
      </div>
      
      {activeChat && (
        <ChatInterface 
          chatId={activeChat}
          onSend={sendAgentMessage}
        />
      )}
    </div>
  );
}
```

---

### 4. **AI Integration (Gemini API)**

```javascript
// Backend API endpoint
app.post('/api/ai/chat', async (req, res) => {
  const { message, userId, chatHistory } = req.body;
  
  // Call Gemini API
  const response = await fetch(
    'https://generativelanguage.googleapis.com/v1/models/gemini-2.0-flash:generateContent',
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': process.env.GEMINI_API_KEY
      },
      body: JSON.stringify({
        contents: [
          {
            role: 'user',
            parts: [{ text: systemPrompt }]
          },
          ...chatHistory.map(msg => ({
            role: msg.role === 'user' ? 'user' : 'model',
            parts: [{ text: msg.text }]
          })),
          {
            role: 'user',
            parts: [{ text: message }]
          }
        ],
        generationConfig: {
          temperature: 0.7,
          maxOutputTokens: 800
        }
      })
    }
  );
  
  const data = await response.json();
  const aiText = data.candidates[0].content.parts[0].text;
  
  // Check if AI needs to fetch data
  if (aiText.includes('FETCH_BOOKINGS')) {
    const bookings = await getBookingsFromFirestore(userId);
    return res.json({ 
      response: "Here are your recent rides!",
      bookingCards: bookings
    });
  }
  
  res.json({ response: aiText });
});
```

---

## 📊 Monitoring & Analytics

### Track These Metrics:

```javascript
// Average response time
const avgResponseTime = await db.collection('analytics')
  .doc('chat_metrics')
  .get();

// Agent request volume
const agentRequests = await db.collection('liveChat')
  .where('agentRequested', '==', true)
  .where('createdAt', '>=', startOfDay)
  .count();

// Auto-closed sessions
const autoClosedSessions = await db.collection('contact_us')
  .where('autoGenerated', '==', true)
  .where('createdAt', '>=', startOfDay)
  .count();

// Customer satisfaction (optional)
const satisfactionRatings = await db.collection('chat_ratings')
  .where('createdAt', '>=', startOfMonth)
  .get();
```

---

## ✅ Summary

### The Complete Flow:
1. **User opens chat** → Loads history, starts 5-min timer
2. **User sends message** → Saved to Firestore, AI responds
3. **AI analyzes** → May fetch bookings/wallet/tickets from database
4. **AI responds** → Text + cards + suggestions displayed
5. **User requests agent** → Firestore updated, admin notified
6. **Agent joins** → Real-time sync, user sees "Agent joined"
7. **Conversation continues** → All messages synced via Firestore
8. **5 min no activity** → Auto-creates ticket, clears chat

### Key Technologies:
- ✅ **Firebase Firestore** - Real-time database
- ✅ **Google Gemini AI** - Intelligent responses
- ✅ **SharedPreferences** - Local caching
- ✅ **Flutter** - Mobile UI
- ✅ **React** (for website) - Web UI

### For Your Website:
You can use the **exact same Firestore structure** and just build a React/Vue frontend that:
1. Authenticates users
2. Listens to `liveChat/{userId}` in real-time
3. Calls your Node.js backend for AI responses
4. Updates Firestore when messages are sent

---

## 🚀 Next Steps

1. Build admin dashboard for agents
2. Add typing indicators
3. Add file/image upload
4. Add customer satisfaction ratings
5. Add chat transcripts export
6. Add multi-language support

---

**Created:** November 1, 2025  
**Last Updated:** November 1, 2025  
**Version:** 1.0
