import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Global singleton that tracks document image uploads across all pages.
class UploadProgressService extends ChangeNotifier {
  static final UploadProgressService _instance = UploadProgressService._();
  static UploadProgressService get instance => _instance;
  UploadProgressService._();

  bool _isUploading = false;
  int _totalImages = 0;
  int _uploadedImages = 0;
  String _currentFileName = '';
  bool _hasError = false;
  bool _isDone = false;

  bool get isUploading => _isUploading;
  int get totalImages => _totalImages;
  int get uploadedImages => _uploadedImages;
  String get currentFileName => _currentFileName;
  bool get hasError => _hasError;
  bool get isDone => _isDone;
  double get progress => _totalImages > 0 ? _uploadedImages / _totalImages : 0;

  /// Upload all provided images in the background, updating progress as each completes.
  Future<void> uploadImages({
    required String uid,
    required Map<String, File> images, // key -> File  e.g. {'profile': File(...)}
  }) async {
    if (images.isEmpty) return;

    _isUploading = true;
    _totalImages = images.length;
    _uploadedImages = 0;
    _hasError = false;
    _isDone = false;
    _currentFileName = '';
    notifyListeners();

    final imageUrls = <String, dynamic>{};

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('Not authenticated');
      await user.getIdToken(true);

      for (final entry in images.entries) {
        final key = entry.key;
        final file = entry.value;
        final fileName = _fileNameForKey(key);

        _currentFileName = _labelForKey(key);
        notifyListeners();

        try {
          final ref = FirebaseStorage.instance
              .ref()
              .child('rider_documents')
              .child(uid)
              .child(fileName);
          final snapshot = await ref.putFile(
            file,
            SettableMetadata(contentType: 'image/jpeg'),
          );
          final url = await snapshot.ref.getDownloadURL();
          imageUrls[_firestoreFieldForKey(key)] = url;
        } catch (e) {
          debugPrint('Upload error for $key: $e');
        }

        _uploadedImages++;
        notifyListeners();
      }

      // Save all URLs to Firestore
      if (imageUrls.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('riders')
            .doc(uid)
            .set(imageUrls, SetOptions(merge: true));
      }

      _isDone = true;
      _currentFileName = '';
      notifyListeners();

      // Auto-dismiss after 3 seconds
      Future.delayed(const Duration(seconds: 3), () {
        _isUploading = false;
        _isDone = false;
        notifyListeners();
      });
    } catch (e) {
      debugPrint('Background upload error: $e');
      _hasError = true;
      _currentFileName = '';
      notifyListeners();

      Future.delayed(const Duration(seconds: 4), () {
        _isUploading = false;
        _hasError = false;
        notifyListeners();
      });
    }
  }

  void dismiss() {
    _isUploading = false;
    _isDone = false;
    _hasError = false;
    notifyListeners();
  }

  String _fileNameForKey(String key) {
    switch (key) {
      case 'profile': return 'profile.jpg';
      case 'license': return 'license.jpg';
      case 'licensePlate': return 'license_plate.jpg';
      case 'vehicle': return 'vehicle.jpg';
      case 'ltfrbFranchise': return 'ltfrb_franchise.jpg';
      case 'orCr': return 'or_cr.jpg';
      default: return '$key.jpg';
    }
  }

  String _labelForKey(String key) {
    switch (key) {
      case 'profile': return 'Profile Photo';
      case 'license': return 'Driver License';
      case 'licensePlate': return 'License Plate';
      case 'vehicle': return 'Vehicle Photo';
      case 'ltfrbFranchise': return 'LTFRB Franchise';
      case 'orCr': return 'OR/CR';
      default: return key;
    }
  }

  String _firestoreFieldForKey(String key) {
    switch (key) {
      case 'profile': return 'profileImageUrl';
      case 'license': return 'licenseImageUrl';
      case 'licensePlate': return 'licensePlateImageUrl';
      case 'vehicle': return 'vehicleImageUrl';
      case 'ltfrbFranchise': return 'ltfrbFranchiseImageUrl';
      case 'orCr': return 'orCrImageUrl';
      default: return '${key}ImageUrl';
    }
  }
}

/// A floating bottom bar that shows upload progress. 
/// Place this in a Stack at the app level (e.g. in MaterialApp's builder).
class UploadProgressOverlay extends StatefulWidget {
  const UploadProgressOverlay({super.key});

  @override
  State<UploadProgressOverlay> createState() => _UploadProgressOverlayState();
}

class _UploadProgressOverlayState extends State<UploadProgressOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideController;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 350),
      vsync: this,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 1.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic));

    UploadProgressService.instance.addListener(_onProgressChanged);
  }

  void _onProgressChanged() {
    final svc = UploadProgressService.instance;
    if (svc.isUploading) {
      _slideController.forward();
    } else {
      _slideController.reverse();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    UploadProgressService.instance.removeListener(_onProgressChanged);
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final svc = UploadProgressService.instance;
    if (!svc.isUploading) return const SizedBox.shrink();

    return SlideTransition(
      position: _slideAnimation,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Material(
              elevation: 8,
              shadowColor: Colors.black26,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: LinearGradient(
                    colors: svc.hasError
                        ? [const Color(0xFFFEE2E2), const Color(0xFFFECACA)]
                        : svc.isDone
                            ? [const Color(0xFFECFDF5), const Color(0xFFD1FAE5)]
                            : [const Color(0xFFF0F4FF), const Color(0xFFE0E7FF)],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          _buildIcon(svc),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _title(svc),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: svc.hasError
                                        ? const Color(0xFFDC2626)
                                        : svc.isDone
                                            ? const Color(0xFF16A34A)
                                            : const Color(0xFF1E40AF),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _subtitle(svc),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!svc.isDone && !svc.hasError)
                            Text(
                              '${svc.uploadedImages}/${svc.totalImages}',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1E40AF),
                              ),
                            ),
                          if (svc.isDone || svc.hasError)
                            GestureDetector(
                              onTap: () => svc.dismiss(),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.05),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.close, size: 18, color: Colors.grey[500]),
                              ),
                            ),
                        ],
                      ),
                      if (!svc.isDone && !svc.hasError) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: svc.progress,
                            minHeight: 6,
                            backgroundColor: const Color(0xFF1E40AF).withValues(alpha: 0.12),
                            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF1E40AF)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIcon(UploadProgressService svc) {
    if (svc.hasError) {
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFDC2626).withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 22),
      );
    }
    if (svc.isDone) {
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF16A34A).withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 22),
      );
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E40AF).withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          value: svc.progress,
          color: const Color(0xFF1E40AF),
          backgroundColor: const Color(0xFF1E40AF).withValues(alpha: 0.2),
        ),
      ),
    );
  }

  String _title(UploadProgressService svc) {
    if (svc.hasError) return 'Upload failed';
    if (svc.isDone) return 'All documents uploaded!';
    return 'Uploading documents...';
  }

  String _subtitle(UploadProgressService svc) {
    if (svc.hasError) return 'Some images may not have uploaded. Please try again.';
    if (svc.isDone) return 'Your documents are ready for review.';
    if (svc.currentFileName.isNotEmpty) return 'Uploading ${svc.currentFileName}...';
    return 'Preparing uploads...';
  }
}
