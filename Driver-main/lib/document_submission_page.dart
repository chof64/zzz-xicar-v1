import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'services/upload_progress_service.dart';

class DocumentSubmissionPage extends StatefulWidget {
  const DocumentSubmissionPage({super.key});

  @override
  _DocumentSubmissionPageState createState() => _DocumentSubmissionPageState();
}

class _DocumentSubmissionPageState extends State<DocumentSubmissionPage> with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();
  final _scrollController = ScrollController();
  
  // Controllers for text fields
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _licenseNumberController = TextEditingController();
  final TextEditingController _ltfrbCaseNumberController = TextEditingController();
  final TextEditingController _licensePlateController = TextEditingController();
  final TextEditingController _vehicleColorController = TextEditingController();
  final TextEditingController _bodyNumberController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _zipController = TextEditingController();
  final TextEditingController _otherVehicleTypeController = TextEditingController();
  
  // Vehicle registration date (expires after 7 years)
  DateTime? _vehicleRegistrationDate;

  // Calculate expiration: 7 years from registration date
  DateTime? get _vehicleExpirationDate => _vehicleRegistrationDate != null
      ? DateTime(_vehicleRegistrationDate!.year + 7, _vehicleRegistrationDate!.month, _vehicleRegistrationDate!.day)
      : null;

  bool get _isVehicleRegistrationExpired => _vehicleExpirationDate != null && _vehicleExpirationDate!.isBefore(DateTime.now());
  
  // Image files
  File? _profileImage;
  File? _licenseImage;
  File? _licensePlateImage;
  File? _vehicleImage;
  File? _ltfrbFranchiseImage;
  File? _orCrImage;
  
  // Dropdown values
  String? _selectedVehicleType;
  String? _selectedProvince;
  
  bool _isSubmitting = false;
  bool _isLoadingExistingData = true;
  bool _hasExistingApplication = false;
  String? _applicationStatus;
  String? _driverStatus;
  String? _rejectionReason;

  // Current step for stepper
  int _currentStep = 0;

  // Training video
  static const String _trainingVideoId = '8bVa06OM5hQ';
  bool _showTrainingVideo = false;
  
  final List<String> _vehicleTypes = [
    'Avanza', 'Xpander', 'Vios', 'Montero', 'Aion Y',
    'Nat E05', 'Mirage', 'Accent', 'Motorcycle', 'Tricycle', 'Others'
  ];
  
  final List<String> _provinces = [
    'Abra', 'Agusan del Norte', 'Agusan del Sur', 'Aklan', 'Albay', 
    'Antique', 'Apayao', 'Aurora', 'Basilan', 'Bataan', 'Batanes', 
    'Batangas', 'Benguet', 'Biliran', 'Bohol', 'Bukidnon', 'Bulacan', 
    'Cagayan', 'Camarines Norte', 'Camarines Sur', 'Camiguin', 
    'Capiz', 'Catanduanes', 'Cavite', 'Cebu', 'Cotabato', 
    'Davao de Oro', 'Davao del Norte', 'Davao del Sur', 'Davao Occidental', 
    'Davao Oriental', 'Dinagat Islands', 'Eastern Samar', 'Guimaras', 
    'Ifugao', 'Ilocos Norte', 'Ilocos Sur', 'Iloilo', 'Isabela', 
    'Kalinga', 'La Union', 'Laguna', 'Lanao del Norte', 'Lanao del Sur', 
    'Leyte', 'Maguindanao', 'Marinduque', 'Masbate', 'Metro Manila', 
    'Misamis Occidental', 'Misamis Oriental', 'Mountain Province', 
    'Negros Occidental', 'Negros Oriental', 'Northern Samar', 'Nueva Ecija', 
    'Nueva Vizcaya', 'Occidental Mindoro', 'Oriental Mindoro', 'Palawan', 
    'Pampanga', 'Pangasinan', 'Quezon', 'Quirino', 'Rizal', 'Romblon', 
    'Samar', 'Sarangani', 'Siquijor', 'Sorsogon', 'South Cotabato', 
    'Southern Leyte', 'Sultan Kudarat', 'Sulu', 'Surigao del Norte', 
    'Surigao del Sur', 'Tarlac', 'Tawi-Tawi', 'Zambales', 'Zamboanga del Norte', 
    'Zamboanga del Sur', 'Zamboanga Sibugay'
  ];

  @override
  void initState() {
    super.initState();
    _loadExistingData();
    // 🔥 If we were just relaunched after Android killed us during gallery
    // picking, recover the photo the user already chose AND the form draft.
    // Note: retrieveLostData() is an Android-only API — calling it on iOS
    // throws UnimplementedError. iOS doesn't kill the host app for the
    // gallery picker, so there's nothing to recover there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreDraftIfAny();
      if (!Platform.isAndroid) return;
      _picker.retrieveLostData().then((response) {
        if (!mounted || response.isEmpty || response.file == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Recovered a photo you selected before the app reloaded. '
              'Tap the document slot to re-attach it.',
            ),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 4),
          ),
        );
      }).catchError((_) {});
    });
  }

  static const String _draftKey = 'doc_submission_draft_v1';

  /// Save the currently-typed form values so we can restore them if the OS
  /// kills the app while the user is in the gallery picker (common on
  /// low-RAM Android devices).
  Future<void> _persistDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final draft = <String, String>{
        'fullName': _fullNameController.text,
        'licenseNumber': _licenseNumberController.text,
        'ltfrbCaseNumber': _ltfrbCaseNumberController.text,
        'licensePlate': _licensePlateController.text,
        'vehicleColor': _vehicleColorController.text,
        'bodyNumber': _bodyNumberController.text,
        'address': _addressController.text,
        'city': _cityController.text,
        'zip': _zipController.text,
        'otherVehicleType': _otherVehicleTypeController.text,
        'vehicleType': _selectedVehicleType ?? '',
        'province': _selectedProvince ?? '',
        'regDate': _vehicleRegistrationDate?.toIso8601String() ?? '',
        'currentStep': _currentStep.toString(),
      };
      // Encode as simple line-delimited key=value (no JSON dep needed).
      final encoded = draft.entries.map((e) => '${e.key}\t${e.value.replaceAll("\n", " ")}').join('\n');
      await prefs.setString(_draftKey, encoded);
    } catch (_) {}
  }

  /// Restore a draft saved before the app got killed. Only applies values
  /// that are currently empty so we never clobber freshly-loaded data.
  Future<void> _restoreDraftIfAny() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString(_draftKey);
      if (encoded == null || encoded.isEmpty) return;
      final draft = <String, String>{};
      for (final line in encoded.split('\n')) {
        final i = line.indexOf('\t');
        if (i <= 0) continue;
        draft[line.substring(0, i)] = line.substring(i + 1);
      }
      void apply(TextEditingController c, String key) {
        final v = draft[key];
        if (v != null && v.isNotEmpty && c.text.isEmpty) c.text = v;
      }
      apply(_fullNameController, 'fullName');
      apply(_licenseNumberController, 'licenseNumber');
      apply(_ltfrbCaseNumberController, 'ltfrbCaseNumber');
      apply(_licensePlateController, 'licensePlate');
      apply(_vehicleColorController, 'vehicleColor');
      apply(_bodyNumberController, 'bodyNumber');
      apply(_addressController, 'address');
      apply(_cityController, 'city');
      apply(_zipController, 'zip');
      apply(_otherVehicleTypeController, 'otherVehicleType');
      if (mounted) {
        setState(() {
          if ((_selectedVehicleType == null || _selectedVehicleType!.isEmpty) &&
              (draft['vehicleType']?.isNotEmpty ?? false)) {
            _selectedVehicleType = draft['vehicleType'];
          }
          if ((_selectedProvince == null || _selectedProvince!.isEmpty) &&
              (draft['province']?.isNotEmpty ?? false)) {
            _selectedProvince = draft['province'];
          }
          if (_vehicleRegistrationDate == null && (draft['regDate']?.isNotEmpty ?? false)) {
            _vehicleRegistrationDate = DateTime.tryParse(draft['regDate']!);
          }
          final step = int.tryParse(draft['currentStep'] ?? '');
          if (step != null && step >= 0 && step <= 2) _currentStep = step;
        });
      }
    } catch (_) {}
  }

  /// Clear the cached draft (after a successful submit).
  Future<void> _clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftKey);
    } catch (_) {}
  }

  Future<void> _loadExistingData() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('riders')
            .doc(user.uid)
            .get();
        
        if (doc.exists) {
          final data = doc.data()!;
          setState(() {
            _fullNameController.text = data['fullName'] ?? '';
            _licenseNumberController.text = data['licenseNumber'] ?? '';
            _ltfrbCaseNumberController.text = data['ltfrbCaseNumber'] ?? '';
            _licensePlateController.text = data['licensePlate'] ?? '';
            _vehicleColorController.text = data['vehicleColor'] ?? '';
            _bodyNumberController.text = data['bodyNumber'] ?? '';
            _addressController.text = data['address'] ?? '';
            _cityController.text = data['city'] ?? '';
            _zipController.text = data['zipCode'] ?? '';
            final savedVehicleType = data['vehicleType'];
            if (savedVehicleType == null || (savedVehicleType is String && savedVehicleType.trim().isEmpty)) {
              _selectedVehicleType = null;
            } else if (_vehicleTypes.contains(savedVehicleType)) {
              _selectedVehicleType = savedVehicleType;
            } else {
              _selectedVehicleType = 'Others';
              _otherVehicleTypeController.text = savedVehicleType.toString();
            }
            _selectedProvince = data['province'];
            
            if (data['vehicleRegistrationDate'] != null) {
              _vehicleRegistrationDate = (data['vehicleRegistrationDate'] as Timestamp).toDate();
            } else if (data['vehicleExpirationDate'] != null) {
              // Backward compatibility: old data had expiration date, convert to registration date (subtract 7 years)
              final oldExpiry = (data['vehicleExpirationDate'] as Timestamp).toDate();
              _vehicleRegistrationDate = DateTime(oldExpiry.year - 7, oldExpiry.month, oldExpiry.day);
            }
            
            _applicationStatus = data['applicationStatus'];
            _driverStatus = data['status'];
            _rejectionReason = data['rejectionReason'];
            
            _hasExistingApplication = data['applicationStatus'] != null && 
                                    (data['applicationStatus'] == 'submitted' ||
                                     data['applicationStatus'] == 'approved' ||
                                     data['applicationStatus'] == 'updated' ||
                                     data['applicationStatus'] == 'pending_approval');
          });
        }
      }

      // Show training video on first visit
      final prefs = await SharedPreferences.getInstance();
      final hasSeenVideo = prefs.getBool('hasSeenTrainingVideo') ?? false;
      if (!_hasExistingApplication && !hasSeenVideo && mounted) {
        await prefs.setBool('hasSeenTrainingVideo', true);
        setState(() { _showTrainingVideo = true; });
      }
    } finally {
      if (mounted) {
        setState(() { _isLoadingExistingData = false; });
      }
    }
  }

  Future<void> _pickImage(ImageSource source, String type) async {
    try {
      // 🔥 LOW-MEMORY MITIGATION (esp. low-end Android):
      // - Persist form state BEFORE launching the picker so if Android kills
      //   us we can restore it on relaunch.
      // - Cap output to 1024x1024 @ q60 (was 800x800 @ q70 — 1024 is the
      //   safe sweet spot for OCR-readability while still keeping the
      //   decoded bitmap small).
      // - requestFullMetadata: false skips EXIF parsing in the plugin which
      //   meaningfully reduces peak memory on Android during decode.
      await _persistDraft();
      final XFile? image = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 60,
        requestFullMetadata: false,
      );
      if (image != null) {
        _applyPickedImage(image, type);
      } else {
        // 🔥 LOST-DATA RECOVERY: Android (and iOS) can kill us while the
        // gallery picker is open. The picked file can still be retrieved
        // via retrieveLostData() on the next launch — try it now in case
        // we were just relaunched.
        await _restoreLostImage(type);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error selecting image: $e'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  void _applyPickedImage(XFile image, String type) {
    if (!mounted) return;
    setState(() {
      switch (type) {
        case 'profile': _profileImage = File(image.path); break;
        case 'license': _licenseImage = File(image.path); break;
        case 'licensePlate': _licensePlateImage = File(image.path); break;
        case 'vehicle': _vehicleImage = File(image.path); break;
        case 'ltfrbFranchise': _ltfrbFranchiseImage = File(image.path); break;
        case 'orCr': _orCrImage = File(image.path); break;
      }
    });
  }

  /// Recover an image the OS lost while the app was killed during gallery
  /// picking (iOS memory pressure). Safe to call any time; no-op if nothing
  /// to recover.
  Future<void> _restoreLostImage(String type) async {
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty) return;
      final file = response.file;
      if (file != null) {
        _applyPickedImage(file, type);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Recovered your selected photo.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (_) {
      // Best-effort — ignore.
    }
  }

  void _showImageSourceSheet(String type, String label) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              margin: EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2)),
            ),
            Text('Upload $label', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _imageSourceOption(
                    icon: Icons.camera_alt_rounded,
                    label: 'Camera',
                    onTap: () { Navigator.pop(ctx); _pickImage(ImageSource.camera, type); },
                  ),
                ),
                SizedBox(width: 16),
                Expanded(
                  child: _imageSourceOption(
                    icon: Icons.photo_library_rounded,
                    label: 'Gallery',
                    onTap: () { Navigator.pop(ctx); _pickImage(ImageSource.gallery, type); },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _imageSourceOption({required IconData icon, required String label, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          color: Color(0xFFF0F4FF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Color(0xFF1E40AF).withValues(alpha: 0.15)),
        ),
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(color: Color(0xFF1E40AF).withValues(alpha: 0.1), shape: BoxShape.circle),
              child: Icon(icon, color: Color(0xFF1E40AF), size: 28),
            ),
            SizedBox(height: 8),
            Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1E40AF))),
          ],
        ),
      ),
    );
  }

  Future<void> _submitApplication() async {
    if (!_formKey.currentState!.validate()) {
      // Find first step with errors and go to it
      if (_fullNameController.text.trim().isEmpty || _licenseNumberController.text.trim().isEmpty ||
          _addressController.text.trim().isEmpty || _cityController.text.trim().isEmpty ||
          _selectedProvince == null || _zipController.text.trim().isEmpty) {
        setState(() { _currentStep = 0; });
      } else if (_selectedVehicleType == null ||
          (_selectedVehicleType == 'Others' && _otherVehicleTypeController.text.trim().isEmpty) ||
          _licensePlateController.text.trim().isEmpty ||
          _vehicleColorController.text.trim().isEmpty || _bodyNumberController.text.trim().isEmpty ||
          _vehicleRegistrationDate == null) {
        setState(() { _currentStep = 1; });
      } else {
        setState(() { _currentStep = 2; });
      }
      return;
    }

    setState(() { _isSubmitting = true; });

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('User not authenticated');

      // Force token refresh
      await user.getIdToken(true);

      final currentDoc = await FirebaseFirestore.instance.collection('riders').doc(user.uid).get();
      final currentStatus = currentDoc.data()?['status'];
      final isAlreadyApproved = currentStatus == 'approved';

      // Step 1: Save text data to Firestore IMMEDIATELY (fast)
      final docData = {
        'fullName': _fullNameController.text.trim(),
        'licenseNumber': _licenseNumberController.text.trim(),
        'ltfrbCaseNumber': _ltfrbCaseNumberController.text.trim(),
        'licensePlate': _licensePlateController.text.trim(),
        'vehicleColor': _vehicleColorController.text.trim(),
        'bodyNumber': _bodyNumberController.text.trim(),
        'address': _addressController.text.trim(),
        'city': _cityController.text.trim(),
        'zipCode': _zipController.text.trim(),
        'vehicleType': _selectedVehicleType == 'Others'
            ? _otherVehicleTypeController.text.trim()
            : _selectedVehicleType,
        'province': _selectedProvince,
        if (_vehicleRegistrationDate != null) 'vehicleRegistrationDate': Timestamp.fromDate(_vehicleRegistrationDate!),
        if (_vehicleExpirationDate != null) 'vehicleExpirationDate': Timestamp.fromDate(_vehicleExpirationDate!),
        'email': user.email,
        'submittedAt': FieldValue.serverTimestamp(),
        'applicationStatus': isAlreadyApproved ? 'updated' : 'submitted',
        'status': isAlreadyApproved ? 'pending_reapproval' : 'pending_approval',
        'isOnline': false,
      };

      await FirebaseFirestore.instance.collection('riders').doc(user.uid).set(docData, SetOptions(merge: true));

      // Step 2: Show success dialog immediately
      if (mounted) {
        setState(() { _isSubmitting = false; });
        await _clearDraft();
        _showSuccessDialog();
      }

      // Step 3: Upload images in the background via global progress service
      final imagesToUpload = <String, File>{};
      if (_profileImage != null) imagesToUpload['profile'] = _profileImage!;
      if (_licenseImage != null) imagesToUpload['license'] = _licenseImage!;
      if (_licensePlateImage != null) imagesToUpload['licensePlate'] = _licensePlateImage!;
      if (_vehicleImage != null) imagesToUpload['vehicle'] = _vehicleImage!;
      if (_ltfrbFranchiseImage != null) imagesToUpload['ltfrbFranchise'] = _ltfrbFranchiseImage!;
      if (_orCrImage != null) imagesToUpload['orCr'] = _orCrImage!;

      UploadProgressService.instance.uploadImages(uid: user.uid, images: imagesToUpload);

    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() { _isSubmitting = false; });
    }
  }

  void _showSuccessDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Color(0xFFECFDF5),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 56),
              ),
              SizedBox(height: 20),
              Text(
                _hasExistingApplication ? 'Application Updated!' : 'Application Submitted!',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF111827)),
              ),
              SizedBox(height: 12),
              Text(
                _hasExistingApplication
                    ? 'Your updated documents have been submitted for review.'
                    : 'Your application is now under review. We\'ll notify you once it\'s approved.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Colors.grey[600], height: 1.5),
              ),
              SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () { Navigator.of(ctx).pop(); Navigator.of(context).pop(); },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: Text('Done', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openTrainingVideo() {
    setState(() { _showTrainingVideo = true; });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingExistingData) {
      return Scaffold(
        backgroundColor: Color(0xFFF8FAFC),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 48, height: 48, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF1E40AF))),
              SizedBox(height: 16),
              Text('Loading application...', style: TextStyle(color: Colors.grey[500], fontSize: 15)),
            ],
          ),
        ),
      );
    }

    // Show training video overlay
    if (_showTrainingVideo) {
      return _buildTrainingVideoScreen();
    }

    return Scaffold(
      backgroundColor: Color(0xFFF8FAFC),
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          // Modern App Bar
          SliverAppBar(
            expandedHeight: 140,
            pinned: true,
            stretch: true,
            backgroundColor: Color(0xFF1E40AF),
            foregroundColor: Colors.white,
            leading: IconButton(
              icon: Container(
                padding: EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              ),
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              // Training video button
              IconButton(
                icon: Container(
                  padding: EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.play_circle_outline_rounded, size: 22),
                ),
                tooltip: 'Watch Training Video',
                onPressed: _openTrainingVideo,
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: EdgeInsets.only(left: 56, bottom: 16, right: 56),
              title: Text(
                _hasExistingApplication ? 'Edit Application' : 'Driver Application',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1E40AF), Color(0xFF3B82F6)],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(right: -30, top: -30, child: Container(width: 120, height: 120, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)))),
                    Positioned(left: -20, bottom: -20, child: Container(width: 80, height: 80, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.06)))),
                  ],
                ),
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  SizedBox(height: 16),
                  
                  // Status Banner
                  if (_hasExistingApplication) ...[
                    Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: _buildStatusBanner()),
                    SizedBox(height: 16),
                  ],

                  // Training Video Card (always visible for reference)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: _buildTrainingVideoCard(),
                  ),
                  SizedBox(height: 16),

                  // Step Indicators
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: _buildStepIndicator(),
                  ),
                  SizedBox(height: 20),

                  // Step Content
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: AnimatedSwitcher(
                      duration: Duration(milliseconds: 300),
                      child: _buildCurrentStep(),
                    ),
                  ),

                  // Navigation Buttons
                  Padding(
                    padding: EdgeInsets.fromLTRB(20, 24, 20, 40),
                    child: _buildNavigationButtons(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrainingVideoCard() {
    return GestureDetector(
      onTap: _openTrainingVideo,
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF1E3A5F), Color(0xFF1E40AF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Color(0xFF1E40AF).withValues(alpha: 0.2), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.play_circle_filled_rounded, color: Colors.white, size: 32),
            ),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Driver Training Video', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                  SizedBox(height: 4),
                  Text('Watch the required training before submitting', style: TextStyle(color: Colors.white70, fontSize: 13)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, color: Colors.white54, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildTrainingVideoScreen() {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent('Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36')
      ..loadRequest(Uri.parse('https://www.youtube.com/shorts/$_trainingVideoId'));

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Driver Training', style: TextStyle(fontWeight: FontWeight.w700)),
        leading: IconButton(
          icon: Icon(Icons.close_rounded),
          onPressed: () => setState(() { _showTrainingVideo = false; }),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: WebViewWidget(controller: controller),
          ),
          // Bottom bar
          Container(
            padding: EdgeInsets.fromLTRB(24, 16, 24, 40),
            color: Colors.black,
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => setState(() { _showTrainingVideo = false; }),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Color(0xFF1E40AF),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: Text('Continue to Application', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepIndicator() {
    final steps = ['Personal Info', 'Vehicle', 'Documents'];
    return Row(
      children: List.generate(steps.length, (index) {
        final isActive = index == _currentStep;
        final isCompleted = index < _currentStep;
        return Expanded(
          child: GestureDetector(
            onTap: () => setState(() { _currentStep = index; }),
            child: Row(
              children: [
                if (index > 0) Expanded(
                  child: Container(
                    height: 2,
                    color: isCompleted || isActive ? Color(0xFF1E40AF) : Color(0xFFE2E8F0),
                  ),
                ),
                Container(
                  width: 32, height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isActive ? Color(0xFF1E40AF) : isCompleted ? Color(0xFF10B981) : Color(0xFFE2E8F0),
                  ),
                  child: Center(
                    child: isCompleted
                        ? Icon(Icons.check_rounded, color: Colors.white, size: 18)
                        : Text('${index + 1}', style: TextStyle(
                            color: isActive ? Colors.white : Colors.grey[500],
                            fontWeight: FontWeight.w700, fontSize: 14,
                          )),
                  ),
                ),
                if (index < steps.length - 1) Expanded(
                  child: Container(
                    height: 2,
                    color: isCompleted ? Color(0xFF1E40AF) : Color(0xFFE2E8F0),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildCurrentStep() {
    switch (_currentStep) {
      case 0: return _buildPersonalInfoStep();
      case 1: return _buildVehicleInfoStep();
      case 2: return _buildDocumentsStep();
      default: return SizedBox.shrink();
    }
  }

  Widget _buildNavigationButtons() {
    return Row(
      children: [
        if (_currentStep > 0)
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() { _currentStep--; _scrollController.animateTo(0, duration: Duration(milliseconds: 300), curve: Curves.easeOut); }),
              style: OutlinedButton.styleFrom(
                foregroundColor: Color(0xFF1E40AF),
                side: BorderSide(color: Color(0xFF1E40AF)),
                padding: EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Text('Back', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        if (_currentStep > 0) SizedBox(width: 12),
        Expanded(
          flex: _currentStep > 0 ? 2 : 1,
          child: _currentStep < 2
              ? ElevatedButton(
                  onPressed: () => setState(() { _currentStep++; _scrollController.animateTo(0, duration: Duration(milliseconds: 300), curve: Curves.easeOut); }),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Next', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward_rounded, size: 20),
                    ],
                  ),
                )
              : ElevatedButton(
                  onPressed: _isSubmitting ? null : _submitApplication,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Color(0xFF1E40AF),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Color(0xFF1E40AF).withValues(alpha: 0.5),
                    padding: EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: _isSubmitting
                      ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                          SizedBox(width: 12),
                          Text(_hasExistingApplication ? 'Updating...' : 'Submitting...', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        ])
                      : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.cloud_upload_rounded, size: 22),
                          SizedBox(width: 8),
                          Text(_hasExistingApplication ? 'Update Application' : 'Submit Application', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        ]),
                ),
        ),
      ],
    );
  }

  // ==================== STEP 1: Personal Info ====================
  Widget _buildPersonalInfoStep() {
    return Column(
      key: ValueKey('step_0'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('Personal Information', Icons.person_rounded),
        SizedBox(height: 16),
        _modernTextField(
          controller: _fullNameController,
          label: 'Full Name',
          icon: Icons.badge_rounded,
          required: true,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter your full name' : null,
        ),
        SizedBox(height: 14),
        _modernTextField(
          controller: _licenseNumberController,
          label: 'Driver License Number',
          icon: Icons.credit_card_rounded,
          required: true,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter your license number' : null,
        ),
        SizedBox(height: 14),
        _modernTextField(
          controller: _ltfrbCaseNumberController,
          label: 'LTFRB Case Number',
          icon: Icons.assignment_rounded,
          hint: 'Optional',
        ),
        SizedBox(height: 14),
        _modernTextField(
          controller: _addressController,
          label: 'Complete Address',
          icon: Icons.home_rounded,
          required: true,
          maxLines: 2,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter your address' : null,
        ),
        SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _modernTextField(
                controller: _cityController,
                label: 'City',
                icon: Icons.location_city_rounded,
                required: true,
                validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: _modernDropdown(
                label: 'Province',
                value: _selectedProvince,
                items: _provinces,
                required: true,
                onChanged: (v) => setState(() { _selectedProvince = v; }),
                validator: (v) => v == null ? 'Required' : null,
              ),
            ),
          ],
        ),
        SizedBox(height: 14),
        _modernTextField(
          controller: _zipController,
          label: 'Zip Code',
          icon: Icons.markunread_mailbox_rounded,
          required: true,
          keyboardType: TextInputType.number,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter zip code' : null,
        ),
      ],
    );
  }

  // ==================== STEP 2: Vehicle Info ====================
  Widget _buildVehicleInfoStep() {
    return Column(
      key: ValueKey('step_1'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('Vehicle Information', Icons.directions_car_rounded),
        SizedBox(height: 16),
        _modernDropdown(
          label: 'Vehicle Type',
          value: _selectedVehicleType,
          items: _vehicleTypes,
          required: true,
          onChanged: (v) => setState(() {
            _selectedVehicleType = v;
            if (v != 'Others') _otherVehicleTypeController.clear();
          }),
          validator: (v) => v == null ? 'Select a vehicle type' : null,
        ),
        if (_selectedVehicleType == 'Others') ...[
          SizedBox(height: 14),
          _modernTextField(
            controller: _otherVehicleTypeController,
            label: 'Specify Vehicle Type',
            icon: Icons.directions_car_rounded,
            hint: 'e.g., Hilux, Innova, Ertiga',
            required: true,
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Please specify your vehicle type'
                : null,
          ),
        ],
        SizedBox(height: 14),
        _modernTextField(
          controller: _licensePlateController,
          label: 'License Plate Number',
          icon: Icons.confirmation_number_rounded,
          required: true,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter license plate' : null,
        ),
        SizedBox(height: 14),
        _modernTextField(
          controller: _vehicleColorController,
          label: 'Vehicle Color',
          icon: Icons.palette_rounded,
          hint: 'e.g., White, Black, Silver',
          required: true,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter vehicle color' : null,
        ),
        SizedBox(height: 14),
        _modernTextField(
          controller: _bodyNumberController,
          label: 'Body Number',
          icon: Icons.pin_rounded,
          required: true,
          validator: (v) => v == null || v.trim().isEmpty ? 'Enter body number' : null,
        ),
        SizedBox(height: 14),
        _modernDatePicker(),
      ],
    );
  }

  // ==================== STEP 3: Documents ====================
  Widget _buildDocumentsStep() {
    return Column(
      key: ValueKey('step_2'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('Required Documents', Icons.folder_rounded),
        SizedBox(height: 8),
        Text(
          'Upload clear photos of each document. Tap to add or change.',
          style: TextStyle(color: Colors.grey[500], fontSize: 13),
        ),
        SizedBox(height: 16),
        _modernImagePicker('Profile Picture', 'profile', _profileImage, Icons.person_rounded),
        SizedBox(height: 12),
        _modernImagePicker('Driver License', 'license', _licenseImage, Icons.credit_card_rounded),
        SizedBox(height: 12),
        _modernImagePicker('License Plate Photo', 'licensePlate', _licensePlateImage, Icons.confirmation_number_rounded),
        SizedBox(height: 12),
        _modernImagePicker('Vehicle Photo', 'vehicle', _vehicleImage, Icons.directions_car_rounded),
        SizedBox(height: 12),
        _modernImagePicker('LTFRB Franchise Photo', 'ltfrbFranchise', _ltfrbFranchiseImage, Icons.assignment_rounded),
        SizedBox(height: 12),
        _modernImagePicker('OR/CR (Official Receipt / Certificate of Registration)', 'orCr', _orCrImage, Icons.description_rounded),
      ],
    );
  }

  // ==================== Re-usable widgets ====================
  Widget _sectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Color(0xFF1E40AF).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Color(0xFF1E40AF), size: 22),
        ),
        SizedBox(width: 12),
        Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF111827))),
      ],
    );
  }

  Widget _modernTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool required = false,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        hintText: hint,
        prefixIcon: Padding(
          padding: EdgeInsets.only(bottom: maxLines > 1 ? 24 : 0),
          child: Icon(icon, color: Color(0xFF6B7280), size: 22),
        ),
        prefixIconConstraints: maxLines > 1 ? BoxConstraints(minWidth: 48, minHeight: 48) : null,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Color(0xFFE5E7EB)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Color(0xFFE5E7EB)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Color(0xFFEF4444)),
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        labelStyle: TextStyle(color: Color(0xFF6B7280)),
      ),
      validator: validator,
    );
  }

  Widget _modernDropdown({
    required String label,
    required String? value,
    required List<String> items,
    bool required = false,
    required ValueChanged<String?> onChanged,
    String? Function(String?)? validator,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        prefixIcon: Icon(
          label == 'Vehicle Type' ? Icons.directions_car_rounded : Icons.map_rounded,
          color: Color(0xFF6B7280), size: 22,
        ),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Color(0xFFE5E7EB))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Color(0xFFE5E7EB))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2)),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        labelStyle: TextStyle(color: Color(0xFF6B7280)),
      ),
      items: items.map((item) => DropdownMenuItem(
        value: item,
        child: Text(item, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14)),
      )).toList(),
      onChanged: onChanged,
      validator: validator,
    );
  }

  Widget _modernDatePicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () async {
            // 🔥 OUT-OF-RANGE FIX: clamp initialDate inside [firstDate, lastDate].
            // Without this, if a previously-saved registration date is older
            // than 2000 (data migration / typo) or in the future (corrupted
            // expiry-derived value), showDatePicker throws an assertion and
            // crashes with "Out of range" before the picker can render.
            final firstDate = DateTime(2000);
            final lastDate = DateTime.now();
            DateTime initial = _vehicleRegistrationDate ?? lastDate;
            if (initial.isBefore(firstDate)) initial = firstDate;
            if (initial.isAfter(lastDate)) initial = lastDate;

            final picked = await showDatePicker(
              context: context,
              initialDate: initial,
              firstDate: firstDate,
              lastDate: lastDate,
              builder: (context, child) => Theme(
                data: Theme.of(context).copyWith(colorScheme: ColorScheme.light(primary: Color(0xFF1E40AF))),
                child: child!,
              ),
            );
            if (picked != null) setState(() { _vehicleRegistrationDate = picked; });
          },
          child: AbsorbPointer(
            child: TextFormField(
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              decoration: InputDecoration(
                labelText: 'Vehicle Registration Date *',
                hintText: 'Tap to select registration date',
                prefixIcon: Icon(Icons.calendar_today_rounded, color: Color(0xFF6B7280), size: 22),
                suffixIcon: Icon(Icons.arrow_drop_down_rounded, color: Color(0xFF6B7280)),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Color(0xFFE5E7EB))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Color(0xFFE5E7EB))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2)),
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                labelStyle: TextStyle(color: Color(0xFF6B7280)),
              ),
              controller: TextEditingController(
                text: _vehicleRegistrationDate != null
                    ? '${_vehicleRegistrationDate!.month.toString().padLeft(2, '0')}/${_vehicleRegistrationDate!.day.toString().padLeft(2, '0')}/${_vehicleRegistrationDate!.year}'
                    : '',
              ),
              validator: (value) => _vehicleRegistrationDate == null ? 'Select registration date' : null,
            ),
          ),
        ),
        if (_vehicleRegistrationDate != null) ...[
          SizedBox(height: 8),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _isVehicleRegistrationExpired ? Color(0xFFFEE2E2) : Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _isVehicleRegistrationExpired ? Color(0xFFFCA5A5) : Color(0xFFBBF7D0)),
            ),
            child: Row(
              children: [
                Icon(
                  _isVehicleRegistrationExpired ? Icons.warning_rounded : Icons.check_circle_rounded,
                  color: _isVehicleRegistrationExpired ? Color(0xFFDC2626) : Color(0xFF16A34A),
                  size: 20,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Expires: ${_vehicleExpirationDate!.month.toString().padLeft(2, '0')}/${_vehicleExpirationDate!.day.toString().padLeft(2, '0')}/${_vehicleExpirationDate!.year}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _isVehicleRegistrationExpired ? Color(0xFFDC2626) : Color(0xFF16A34A),
                        ),
                      ),
                      Text(
                        _isVehicleRegistrationExpired
                            ? 'Vehicle registration has expired. Please renew.'
                            : 'Registration valid for 7 years from date.',
                        style: TextStyle(
                          fontSize: 11,
                          color: _isVehicleRegistrationExpired ? Color(0xFFEF4444) : Color(0xFF22C55E),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _modernImagePicker(String label, String type, File? imageFile, IconData icon) {
    final hasImage = imageFile != null;
    return GestureDetector(
      onTap: () => _showImageSourceSheet(type, label),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: hasImage ? Color(0xFF10B981) : Color(0xFFE5E7EB), width: hasImage ? 2 : 1),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: hasImage
            ? Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: SizedBox(
                      height: 160,
                      width: double.infinity,
                      child: Image.file(imageFile, fit: BoxFit.cover),
                    ),
                  ),
                  Positioned(
                    top: 8, right: 8,
                    child: Container(
                      padding: EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
                      ),
                      child: Icon(Icons.check_rounded, color: Colors.white, size: 16),
                    ),
                  ),
                  Positioned(
                    bottom: 0, left: 0, right: 0,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.vertical(bottom: Radius.circular(15)),
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black54, Colors.transparent],
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(icon, color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Expanded(child: Text(label, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14), overflow: TextOverflow.ellipsis)),
                          SizedBox(width: 8),
                          Text('Tap to change', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                child: Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Color(0xFFF0F4FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: Color(0xFF1E40AF), size: 24),
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: Color(0xFF111827))),
                          SizedBox(height: 2),
                          Text('Tap to upload photo', style: TextStyle(color: Colors.grey[400], fontSize: 13)),
                        ],
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Color(0xFFF0F4FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.add_a_photo_rounded, color: Color(0xFF1E40AF), size: 20),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildStatusBanner() {
    IconData icon;
    Color bgColor;
    Color borderColor;
    Color iconColor;
    String title;
    String subtitle;

    if (_driverStatus == 'approved' && _applicationStatus != 'updated') {
      icon = Icons.check_circle;
      bgColor = Color(0xFFECFDF5);
      borderColor = Color(0xFF10B981);
      iconColor = Color(0xFF059669);
      title = 'Application Approved';
      subtitle = 'Your documents have been verified. You can go online and accept rides.';
    } else if (_driverStatus == 'rejected') {
      icon = Icons.cancel;
      bgColor = Color(0xFFFEF2F2);
      borderColor = Color(0xFFEF4444);
      iconColor = Color(0xFFDC2626);
      title = 'Application Rejected';
      subtitle = _rejectionReason != null && _rejectionReason!.isNotEmpty
          ? 'Reason: $_rejectionReason\nPlease update your information and resubmit.'
          : 'Your application was not approved. Please review and resubmit.';
    } else if (_driverStatus == 'suspended') {
      icon = Icons.block;
      bgColor = Color(0xFFFFF7ED);
      borderColor = Color(0xFFF97316);
      iconColor = Color(0xFFEA580C);
      title = 'Account Suspended';
      subtitle = 'Your account is currently suspended. Please contact support.';
    } else if (_driverStatus == 'pending_reapproval' || _applicationStatus == 'updated') {
      icon = Icons.update;
      bgColor = Color(0xFFFDF4FF);
      borderColor = Color(0xFFA855F7);
      iconColor = Color(0xFF9333EA);
      title = 'Pending Re-approval';
      subtitle = 'Your updated documents are under review. Please wait for admin approval.';
    } else if (_driverStatus == 'pending_approval' || _applicationStatus == 'submitted') {
      icon = Icons.hourglass_top;
      bgColor = Color(0xFFFFFBEB);
      borderColor = Color(0xFFF59E0B);
      iconColor = Color(0xFFD97706);
      title = 'Pending Approval';
      subtitle = 'Your application is being reviewed. This may take 24–48 hours.';
    } else {
      return SizedBox.shrink();
    }

    return Container(
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor.withValues(alpha: 0.4), width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(color: borderColor.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: iconColor)),
                SizedBox(height: 4),
                Text(subtitle, style: TextStyle(fontSize: 13, color: Colors.grey[700], height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _licenseNumberController.dispose();
    _ltfrbCaseNumberController.dispose();
    _licensePlateController.dispose();
    _vehicleColorController.dispose();
    _bodyNumberController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _zipController.dispose();
    _otherVehicleTypeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}