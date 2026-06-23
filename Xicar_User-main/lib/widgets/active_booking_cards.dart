import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../booking_flow_screen.dart';

/// Data model for an active booking shown in the mini card.
class ActiveBookingInfo {
  final String bookingId;
  final String status;
  final String pickupLocation;
  final String destination;
  final String? driverName;
  final String? vehicleInfo;
  final String? driverPhoto;
  final double pickupLat;
  final double pickupLng;
  final double destLat;
  final double destLng;
  final List<Map<String, double>> stops;
  final List<String> stopAddresses;
  final double fare;
  final String estimatedTime;
  final DateTime createdAt;

  ActiveBookingInfo({
    required this.bookingId,
    required this.status,
    required this.pickupLocation,
    required this.destination,
    this.driverName,
    this.vehicleInfo,
    this.driverPhoto,
    required this.pickupLat,
    required this.pickupLng,
    required this.destLat,
    required this.destLng,
    this.stops = const [],
    this.stopAddresses = const [],
    required this.fare,
    this.estimatedTime = '',
    required this.createdAt,
  });
}

/// Singleton ChangeNotifier that streams active bookings from Firestore.
class ActiveBookingNotifier extends ChangeNotifier {
  ActiveBookingNotifier._();
  static final ActiveBookingNotifier instance = ActiveBookingNotifier._();

  StreamSubscription<QuerySnapshot>? _subscription;
  List<ActiveBookingInfo> _bookings = [];
  bool _initialized = false;

  List<ActiveBookingInfo> get bookings => _bookings;
  bool get hasActiveBookings => _bookings.isNotEmpty;

  void startListening() {
    if (_initialized) return;
    _initialized = true;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    _subscription = FirebaseFirestore.instance
        .collection('bookings')
        .where('userId', isEqualTo: user.uid)
        .where('status', whereIn: [
          'pending',
          'accepted',
          'scheduled_accepted',
          'started',
          'arrived',
          'picked_up',
          'in_progress',
        ])
        .orderBy('createdAt', descending: true)
        .limit(5)
        .snapshots()
        .listen(_onSnapshot, onError: (e) {
          debugPrint('[ActiveBookingNotifier] Error: $e');
        });
  }

  void _onSnapshot(QuerySnapshot snapshot) {
    _bookings = snapshot.docs.map((doc) {
      final d = doc.data() as Map<String, dynamic>;

      // Parse stops
      List<Map<String, double>> stops = [];
      List<String> stopAddresses = [];
      if (d['stops'] is List) {
        for (final s in d['stops']) {
          if (s is Map) {
            stops.add({
              'lat': (s['latitude'] as num?)?.toDouble() ?? 0,
              'lng': (s['longitude'] as num?)?.toDouble() ?? 0,
            });
            stopAddresses.add(s['address'] as String? ?? '');
          }
        }
      }

      return ActiveBookingInfo(
        bookingId: doc.id,
        status: d['status'] as String? ?? 'pending',
        pickupLocation: d['pickupLocation'] as String? ?? '',
        destination: d['destination'] as String? ?? '',
        driverName: d['riderName'] as String?,
        vehicleInfo: d['vehicleInfo'] as String?,
        driverPhoto: d['riderPhoto'] as String?,
        pickupLat: (d['pickupLatitude'] as num?)?.toDouble() ?? 0,
        pickupLng: (d['pickupLongitude'] as num?)?.toDouble() ?? 0,
        destLat: (d['destinationLatitude'] as num?)?.toDouble() ?? 0,
        destLng: (d['destinationLongitude'] as num?)?.toDouble() ?? 0,
        stops: stops,
        stopAddresses: stopAddresses,
        fare: (d['fare'] as num?)?.toDouble() ?? 0,
        estimatedTime: d['estimatedTime'] as String? ?? '',
        createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );
    }).toList();
    notifyListeners();
  }

  void stopListening() {
    _subscription?.cancel();
    _subscription = null;
    _bookings = [];
    _initialized = false;
    notifyListeners();
  }

  @override
  void dispose() {
    stopListening();
    super.dispose();
  }
}

/// Grab-style floating booking cards above the bottom nav.
class ActiveBookingCards extends StatefulWidget {
  const ActiveBookingCards({super.key});

  @override
  State<ActiveBookingCards> createState() => _ActiveBookingCardsState();
}

class _ActiveBookingCardsState extends State<ActiveBookingCards>
    with TickerProviderStateMixin {
  late final ActiveBookingNotifier _notifier;

  @override
  void initState() {
    super.initState();
    _notifier = ActiveBookingNotifier.instance;
    _notifier.startListening();
    _notifier.addListener(_onUpdate);
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _notifier.removeListener(_onUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bookings = _notifier.bookings;
    if (bookings.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Subtle top divider
        Container(
          height: 0.5,
          color: Colors.grey.withOpacity(0.2),
        ),
        Container(
          color: Colors.grey[50],
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: bookings.asMap().entries.map((entry) {
                final booking = entry.value;
                final isLast = entry.key == bookings.length - 1;
                return Padding(
                  padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
                  child: _ActiveBookingCard(
                    booking: booking,
                    onTap: () => _openBooking(context, booking),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }

  void _openBooking(BuildContext context, ActiveBookingInfo booking) {
    // Don't push another instance if a BookingFlowScreen for the same booking
    // is already on the navigation stack.
    bool alreadyOpen = false;
    Navigator.of(context).popUntil((route) {
      if (route.settings.name == 'booking_flow_${booking.bookingId}') {
        alreadyOpen = true;
      }
      return true;
    });
    if (alreadyOpen) return;

    Navigator.push(
      context,
      PageRouteBuilder(
        settings: RouteSettings(name: 'booking_flow_${booking.bookingId}'),
        pageBuilder: (context, animation, secondaryAnimation) =>
            BookingFlowScreen(
          bookingId: booking.bookingId,
          pickupLocation: booking.pickupLocation,
          destination: booking.destination,
          pickupLat: booking.pickupLat,
          pickupLng: booking.pickupLng,
          destLat: booking.destLat,
          destLng: booking.destLng,
          stops: booking.stops,
          stopAddresses: booking.stopAddresses,
          fare: booking.fare,
          estimatedTime: booking.estimatedTime,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.15),
              end: Offset.zero,
            ).animate(CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            )),
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        transitionDuration: const Duration(milliseconds: 350),
      ),
    );
  }
}

class _ActiveBookingCard extends StatefulWidget {
  final ActiveBookingInfo booking;
  final VoidCallback onTap;

  const _ActiveBookingCard({required this.booking, required this.onTap});

  @override
  State<_ActiveBookingCard> createState() => _ActiveBookingCardState();
}

class _ActiveBookingCardState extends State<_ActiveBookingCard> {
  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final config = _getStatusConfig(b.status);

    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: config.accentColor.withOpacity(0.12),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: config.accentColor.withOpacity(0.10),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                // Status icon with pulse
                _buildStatusIcon(config),
                const SizedBox(width: 14),
                // Content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Status label with live dot
                      Row(
                        children: [
                          if (config.shouldPulse) ...[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: config.accentColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              config.title,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: config.accentColor,
                                letterSpacing: -0.3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      // Subtitle — driver + destination
                      Row(
                        children: [
                          if (!config.isPending && b.driverName != null) ...[
                            Icon(
                              Icons.person_rounded,
                              size: 13,
                              color: Colors.grey[500],
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                b.driverName!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.grey[800],
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Container(
                                width: 3,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: Colors.grey[400],
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ],
                          Icon(
                            Icons.place_rounded,
                            size: 13,
                            color: Colors.grey[500],
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              b.destination,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey[600],
                                fontWeight: FontWeight.w500,
                                letterSpacing: -0.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: config.accentColor.withOpacity(0.10),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: config.accentColor,
                    size: 18,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusIcon(_StatusConfig config) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            config.accentColor.withOpacity(0.18),
            config.accentColor.withOpacity(0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: config.accentColor.withOpacity(0.25),
          width: 1,
        ),
      ),
      child: Icon(
        config.icon,
        color: config.accentColor,
        size: 22,
      ),
    );
  }
}

class _StatusConfig {
  final String title;
  final IconData icon;
  final Color accentColor;
  final bool shouldPulse;
  final bool isPending;

  const _StatusConfig({
    required this.title,
    required this.icon,
    required this.accentColor,
    this.shouldPulse = false,
    this.isPending = false,
  });
}

_StatusConfig _getStatusConfig(String status) {
  switch (status) {
    case 'pending':
      return _StatusConfig(
        title: 'Looking for a driver',
        icon: Icons.search_rounded,
        accentColor: const Color(0xFF2196F3),
        shouldPulse: true,
        isPending: true,
      );
    case 'accepted':
    case 'scheduled_accepted':
      return _StatusConfig(
        title: 'Driver is on the way',
        icon: Icons.local_taxi_rounded,
        accentColor: const Color(0xFF22C55E),
        shouldPulse: true,
      );
    case 'started':
      return _StatusConfig(
        title: 'Driver heading to you',
        icon: Icons.navigation_rounded,
        accentColor: const Color(0xFF22C55E),
        shouldPulse: true,
      );
    case 'arrived':
      return _StatusConfig(
        title: 'Driver has arrived',
        icon: Icons.location_on_rounded,
        accentColor: const Color(0xFFF59E0B),
        shouldPulse: true,
      );
    case 'picked_up':
    case 'in_progress':
      return _StatusConfig(
        title: 'On the way',
        icon: Icons.directions_car_rounded,
        accentColor: const Color(0xFF7C3AED),
      );
    default:
      return _StatusConfig(
        title: 'Active ride',
        icon: Icons.directions_car_rounded,
        accentColor: const Color(0xFF2196F3),
      );
  }
}
