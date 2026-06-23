import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../../services/theme_service.dart';

class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key});

  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            expandedHeight: 160,
            floating: false,
            pinned: true,
            elevation: 0,
            backgroundColor: ThemeService.c600,
            foregroundColor: Colors.white,
            systemOverlayStyle: SystemUiOverlayStyle.light,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [ThemeService.c700, ThemeService.c500],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 50, 20, 50),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.support_agent_rounded,
                                  color: Colors.white, size: 24),
                            ),
                            const SizedBox(width: 14),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Support Tickets',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'We\'re here to help',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: Colors.white,
              indicatorWeight: 3,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              labelStyle:
                  const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              tabs: const [
                Tab(text: 'All'),
                Tab(text: 'Open'),
                Tab(text: 'Resolved'),
              ],
            ),
          ),
        ],
        body: currentUser == null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.login, size: 64, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  Text('Please log in to view tickets',
                      style:
                          TextStyle(fontSize: 16, color: Colors.grey[500])),
                ],
              ),
            )
          : TabBarView(
              controller: _tabController,
              children: [
                _buildTicketsList(currentUser.uid, 'all'),
                _buildTicketsList(currentUser.uid, 'open'),
                _buildTicketsList(currentUser.uid, 'resolved'),
              ],
            ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateTicketSheet(),
        backgroundColor: ThemeService.c600,
        icon: const Icon(Icons.add_rounded, color: Colors.white),
        label: const Text('New Ticket',
            style:
                TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        elevation: 4,
      ),
    );
  }

  Widget _buildTicketsList(String userId, String filter) {
    Query query = FirebaseFirestore.instance
        .collection('contact_us')
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true);

    if (filter == 'open') {
      query = query.where('status', whereIn: ['pending', 'in-progress']);
    } else if (filter == 'resolved') {
      query = query.where('status', isEqualTo: 'resolved');
    }

    return StreamBuilder<QuerySnapshot>(
      stream: query.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
              child:
                  CircularProgressIndicator(color: ThemeService.c500));
        }

        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 56, color: Colors.red[300]),
                const SizedBox(height: 12),
                Text('Error loading tickets',
                    style:
                        TextStyle(fontSize: 15, color: Colors.grey[600])),
              ],
            ),
          );
        }

        final tickets = snapshot.data?.docs ?? [];

        if (tickets.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: ThemeService.c500.withOpacity(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.support_agent_rounded,
                    size: 56,
                    color: ThemeService.c500.withOpacity(0.4),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  filter == 'all'
                      ? 'No tickets yet'
                      : filter == 'open'
                          ? 'No open tickets'
                          : 'No resolved tickets',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tap the + button to create a ticket',
                  style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
          itemCount: tickets.length,
          itemBuilder: (context, index) {
            final ticket =
                tickets[index].data() as Map<String, dynamic>;
            final ticketId = tickets[index].id;
            return _buildTicketCard(ticket, ticketId);
          },
        );
      },
    );
  }

  Widget _buildTicketCard(Map<String, dynamic> ticket, String ticketId) {
    final status = ticket['status'] ?? 'pending';
    final category = ticket['category'] ?? 'General';
    final message = ticket['message'] ?? '';
    final createdAt = ticket['createdAt'] as Timestamp?;
    final dateStr = createdAt != null
        ? DateFormat('MMM dd, yyyy').format(createdAt.toDate())
        : 'Just now';
    final replies = ticket['replies'] as List<dynamic>? ?? [];
    final hasUnread =
        replies.isNotEmpty && replies.last['sender'] == 'admin';

    Color statusColor;
    String statusText;

    switch (status) {
      case 'pending':
        statusColor = const Color(0xFFF59E0B);
        statusText = 'Pending';
        break;
      case 'in-progress':
        statusColor = const Color(0xFF3B82F6);
        statusText = 'In Progress';
        break;
      case 'resolved':
        statusColor = const Color(0xFF10B981);
        statusText = 'Resolved';
        break;
      default:
        statusColor = Colors.grey;
        statusText = 'Unknown';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
        border: hasUnread
            ? Border.all(
                color: ThemeService.c500.withOpacity(0.4),
                width: 1.5)
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TicketConversationPage(
                  ticketId: ticketId,
                ),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color:
                            ThemeService.c500.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _getCategoryIcon(category),
                        size: 18,
                        color: ThemeService.c600,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            category,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1F2937),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(dateStr,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey[500])),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: statusColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[600],
                    height: 1.4,
                  ),
                ),
                if (replies.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Icons.chat_bubble_outline_rounded,
                          size: 14, color: Colors.grey[400]),
                      const SizedBox(width: 4),
                      Text(
                        '${replies.length} ${replies.length == 1 ? 'reply' : 'replies'}',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey[500],
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (hasUnread) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: ThemeService.c600,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'NEW',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCreateTicketSheet() {
    final messageController = TextEditingController();
    String selectedCategory = 'General';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 6),
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      ThemeService.c600,
                                      ThemeService.c400
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                    Icons.support_agent_rounded,
                                    color: Colors.white,
                                    size: 24),
                              ),
                              const SizedBox(width: 14),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Send us a message',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF1F2937),
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      'We usually respond within a few hours',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          const Text(
                            'What do you need help with?',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF374151),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              'General',
                              'Booking Issue',
                              'Payment Problem',
                              'Driver Complaint',
                              'Feature Request',
                              'Other',
                            ].map((cat) {
                              final isSelected =
                                  selectedCategory == cat;
                              return GestureDetector(
                                onTap: () => setSheetState(
                                    () => selectedCategory = cat),
                                child: AnimatedContainer(
                                  duration: const Duration(
                                      milliseconds: 200),
                                  padding:
                                      const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? ThemeService.c600
                                        : const Color(0xFFF3F4F6),
                                    borderRadius:
                                        BorderRadius.circular(12),
                                    border: isSelected
                                        ? null
                                        : Border.all(
                                            color: const Color(
                                                0xFFE5E7EB)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _getCategoryIcon(cat),
                                        size: 15,
                                        color: isSelected
                                            ? Colors.white
                                            : const Color(0xFF6B7280),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        cat,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: isSelected
                                              ? Colors.white
                                              : const Color(
                                                  0xFF374151),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 24),
                          const Text(
                            'Describe your issue',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF374151),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFF9FAFB),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: const Color(0xFFE5E7EB)),
                            ),
                            child: TextField(
                              controller: messageController,
                              maxLines: 4,
                              decoration: const InputDecoration(
                                hintText:
                                    'Tell us what happened so we can help you better...',
                                hintStyle: TextStyle(
                                    color: Color(0xFFADB5BD),
                                    fontSize: 14),
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.all(16),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              onPressed: () async {
                                if (messageController.text
                                    .trim()
                                    .isEmpty) {
                                  ScaffoldMessenger.of(ctx)
                                      .showSnackBar(
                                    SnackBar(
                                      content: const Text(
                                          'Please describe your issue'),
                                      backgroundColor:
                                          Colors.red[400],
                                      behavior:
                                          SnackBarBehavior.floating,
                                      shape:
                                          RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius
                                                      .circular(
                                                          10)),
                                    ),
                                  );
                                  return;
                                }
                                await _createTicket(
                                    selectedCategory,
                                    messageController.text
                                        .trim());
                                if (ctx.mounted) {
                                  Navigator.pop(ctx);
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    ThemeService.c600,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius:
                                        BorderRadius.circular(14)),
                                elevation: 0,
                              ),
                              child: const Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.send_rounded,
                                      size: 20),
                                  SizedBox(width: 8),
                                  Text('Submit Ticket',
                                      style: TextStyle(
                                          fontSize: 16,
                                          fontWeight:
                                              FontWeight.w700)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  IconData _getCategoryIcon(String category) {
    switch (category) {
      case 'Booking Issue':
        return Icons.book_outlined;
      case 'Payment Problem':
        return Icons.payment;
      case 'Driver Complaint':
        return Icons.person_outline;
      case 'Feature Request':
        return Icons.lightbulb_outline;
      case 'Other':
        return Icons.more_horiz;
      default:
        return Icons.help_outline;
    }
  }

  Future<void> _createTicket(String category, String message) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .get();

      final userData = userDoc.data();
      final userName =
          userData?['name'] ?? currentUser.displayName ?? 'User';
      final userEmail =
          userData?['email'] ?? currentUser.email ?? 'Not provided';
      final userPhone = userData?['phone'] ??
          currentUser.phoneNumber ??
          'Not provided';

      await FirebaseFirestore.instance.collection('contact_us').add({
        'userId': currentUser.uid,
        'name': userName,
        'email': userEmail,
        'phone': userPhone,
        'category': category,
        'message': message,
        'status': 'pending',
        'replies': [],
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Ticket created successfully!'),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to create ticket: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    }
  }
}

class TicketConversationPage extends StatefulWidget {
  final String ticketId;

  const TicketConversationPage({super.key, required this.ticketId});

  @override
  State<TicketConversationPage> createState() =>
      _TicketConversationPageState();
}

class _TicketConversationPageState extends State<TicketConversationPage> {
  final _replyController = TextEditingController();
  final _scrollController = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _replyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendReply() async {
    final text = _replyController.text.trim();
    if (text.isEmpty) return;

    setState(() => _sending = true);

    try {
      await FirebaseFirestore.instance
          .collection('contact_us')
          .doc(widget.ticketId)
          .update({
        'replies': FieldValue.arrayUnion([
          {
            'message': text,
            'sender': 'user',
            'timestamp': Timestamp.now(),
          }
        ]),
        'status': 'pending',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _replyController.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to send: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _resolveTicket() async {
    try {
      await FirebaseFirestore.instance
          .collection('contact_us')
          .doc(widget.ticketId)
          .update({
        'status': 'resolved',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Ticket marked as resolved'),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error resolving ticket: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [ThemeService.c700, ThemeService.c500],
            ),
          ),
          child: AppBar(
            title: Text(
              'Ticket #${widget.ticketId.substring(0, 8).toUpperCase()}',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            elevation: 0,
            actions: [
              StreamBuilder<DocumentSnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('contact_us')
                    .doc(widget.ticketId)
                    .snapshots(),
                builder: (context, snapshot) {
                  final status = (snapshot.data?.data()
                          as Map<String, dynamic>?)?['status'] ??
                      'pending';
                  if (status != 'resolved') {
                    return TextButton.icon(
                      onPressed: _resolveTicket,
                      icon: const Icon(Icons.check_circle_outline,
                          color: Colors.white70, size: 18),
                      label: const Text('Resolve',
                          style: TextStyle(
                              color: Colors.white70, fontSize: 13)),
                    );
                  }
                  return const SizedBox.shrink();
                },
              ),
            ],
          ),
        ),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('contact_us')
            .doc(widget.ticketId)
            .snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
                child: CircularProgressIndicator(
                    color: Color(0xFF10B981)));
          }

          final ticket =
              snapshot.data!.data() as Map<String, dynamic>? ?? {};
          final status = ticket['status'] ?? 'pending';
          final category = ticket['category'] ?? 'General';
          final message = ticket['message'] ?? '';
          final createdAt = ticket['createdAt'] as Timestamp?;
          final replies =
              (ticket['replies'] as List<dynamic>?) ?? [];

          _scrollToBottom();

          return Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scrollController,
                  padding:
                      const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color:
                                Colors.black.withOpacity(0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding:
                                    const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: ThemeService.c500
                                      .withOpacity(0.1),
                                  borderRadius:
                                      BorderRadius.circular(8),
                                ),
                                child: Icon(
                                    _getCategoryIcon(category),
                                    size: 16,
                                    color: ThemeService.c600),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                category,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF374151),
                                ),
                              ),
                              const Spacer(),
                              _buildStatusChip(status),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (createdAt != null)
                            Text(
                              DateFormat(
                                      'MMMM dd, yyyy \u2022 hh:mm a')
                                  .format(createdAt.toDate()),
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey[500]),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildMessageBubble(
                      text: message,
                      isUser: true,
                      timestamp: createdAt,
                    ),
                    ...replies.map<Widget>((reply) {
                      final r =
                          reply as Map<String, dynamic>;
                      final isAdmin =
                          r['sender'] == 'admin';
                      return _buildMessageBubble(
                        text: r['message'] ?? '',
                        isUser: !isAdmin,
                        timestamp:
                            r['timestamp'] as Timestamp?,
                        senderLabel:
                            isAdmin ? 'Support Team' : null,
                      );
                    }),
                    if (status == 'resolved')
                      Padding(
                        padding:
                            const EdgeInsets.only(top: 20),
                        child: Center(
                          child: Container(
                            padding:
                                const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withOpacity(0.1),
                              borderRadius:
                                  BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                    Icons
                                        .check_circle_rounded,
                                    size: 16,
                                    color:
                                        Color(0xFF10B981)),
                                SizedBox(width: 6),
                                Text(
                                  'Ticket Resolved',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color:
                                        Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (status != 'resolved')
                Container(
                  padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      12 +
                          MediaQuery.of(context)
                              .padding
                              .bottom),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.06),
                        blurRadius: 10,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius:
                                BorderRadius.circular(24),
                          ),
                          child: TextField(
                            controller: _replyController,
                            textCapitalization:
                                TextCapitalization.sentences,
                            maxLines: null,
                            decoration:
                                const InputDecoration(
                              hintText: 'Type a reply...',
                              hintStyle: TextStyle(
                                  color: Color(0xFFADB5BD),
                                  fontSize: 14),
                              border: InputBorder.none,
                              contentPadding:
                                  EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: ThemeService.c600,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap:
                              _sending ? null : _sendReply,
                          child: Container(
                            padding:
                                const EdgeInsets.all(12),
                            child: _sending
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child:
                                        CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.send_rounded,
                                    color: Colors.white,
                                    size: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMessageBubble({
    required String text,
    required bool isUser,
    Timestamp? timestamp,
    String? senderLabel,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color:
                    ThemeService.c500.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.support_agent_rounded,
                  size: 18, color: ThemeService.c600),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isUser
                    ? ThemeService.c600
                    : Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft:
                      Radius.circular(isUser ? 16 : 4),
                  bottomRight:
                      Radius.circular(isUser ? 4 : 16),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (senderLabel != null)
                    Padding(
                      padding:
                          const EdgeInsets.only(bottom: 4),
                      child: Text(
                        senderLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isUser
                              ? Colors.white70
                              : ThemeService.c600,
                        ),
                      ),
                    ),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 14,
                      color: isUser
                          ? Colors.white
                          : const Color(0xFF374151),
                      height: 1.5,
                    ),
                  ),
                  if (timestamp != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      DateFormat('MMM dd, hh:mm a')
                          .format(timestamp.toDate()),
                      style: TextStyle(
                        fontSize: 10,
                        color: isUser
                            ? Colors.white54
                            : Colors.grey[400],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isUser) const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _buildStatusChip(String status) {
    Color color;
    String text;
    switch (status) {
      case 'pending':
        color = const Color(0xFFF59E0B);
        text = 'Pending';
        break;
      case 'in-progress':
        color = const Color(0xFF3B82F6);
        text = 'In Progress';
        break;
      case 'resolved':
        color = const Color(0xFF10B981);
        text = 'Resolved';
        break;
      default:
        color = Colors.grey;
        text = 'Unknown';
    }
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color),
      ),
    );
  }

  IconData _getCategoryIcon(String category) {
    switch (category) {
      case 'Booking Issue':
        return Icons.book_outlined;
      case 'Payment Problem':
        return Icons.payment;
      case 'Driver Complaint':
        return Icons.person_outline;
      case 'Feature Request':
        return Icons.lightbulb_outline;
      default:
        return Icons.help_outline;
    }
  }
}
