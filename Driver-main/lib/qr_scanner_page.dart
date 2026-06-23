import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  final MobileScannerController _controller = MobileScannerController();
  final ImagePicker _picker = ImagePicker(); // elliecode
  bool _scanned = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_scanned) return;
    final barcode = capture.barcodes.firstOrNull;
    final value = barcode?.rawValue;
    if (value == null || value.isEmpty) return;
    _handleScannedValue(value);
  }

  // elliecode — let the driver pick a QR image from the gallery and decode it
  // (so a screenshot / saved QR can be used instead of pointing the camera).
  Future<void> _pickQrFromGallery() async {
    if (_scanned) return;
    try {
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      final BarcodeCapture? result = await _controller.analyzeImage(image.path);
      final value = result?.barcodes.firstOrNull?.rawValue;
      if (value == null || value.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No QR code found in the selected image'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      _handleScannedValue(value);
    } catch (e) {
      if (mounted) {
        final isSim = e.toString().toLowerCase().contains('simulator');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isSim
                ? 'Reading a QR from an image is not supported on the iOS Simulator. Use a real device.'
                : 'Could not read image: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // elliecode — manual entry fallback (also lets you test on the iOS Simulator,
  // which has no camera and can't analyze images).
  Future<void> _enterCodeManually() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Enter Booking Code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Type the 6-character code the attendant gave you.',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 4),
              decoration: const InputDecoration(
                hintText: 'e.g. K7P2QX',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Accept'),
          ),
        ],
      ),
    );
    if (value != null && value.isNotEmpty) _handleScannedValue(value);
  }

  Future<void> _handleScannedValue(String value) async {
    if (_scanned) return;
    setState(() => _scanned = true);
    // elliecode — Dont touch this shit. Stop the camera, then return the scanned
    // value STRAIGHT to the caller (home_page), which fetches the booking and
    // shows a proper booking-details sheet. No more confusing raw-JSON dialog.
    await _controller.stop();
    if (!mounted) return;
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('QR Scanner', style: TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: const Color(0xFF1E40AF),
        foregroundColor: Colors.white,
        actions: [
          // elliecode — pick a QR from the gallery
          IconButton(
            tooltip: 'Upload QR from gallery',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: _pickQrFromGallery,
          ),
          IconButton(
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: () {
              _controller.toggleTorch();
              setState(() => _torchOn = !_torchOn);
            },
          ),
          IconButton(
            icon: const Icon(Icons.flip_camera_ios_outlined),
            onPressed: _controller.switchCamera,
          ),
        ],
      ),
      body: Stack(
        children: [
          // elliecode — only keep the live camera in the tree while actively
          // scanning. Once a code is captured we swap it for a static layer so
          // the camera texture stops dirtying the iOS semantics tree.
          if (!_scanned)
            RepaintBoundary(
              child: MobileScanner(
                controller: _controller,
                onDetect: _onDetect,
              ),
            )
          else
            const ColoredBox(color: Colors.black, child: SizedBox.expand()),
          // Dark overlay with cutout
          CustomPaint(
            painter: _ScanOverlayPainter(),
            size: Size.infinite,
          ),
          // Scan frame
          Center(
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFF1E40AF), width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Stack(
                children: [
                  // Corner decorations
                  Positioned(top: -1, left: -1, child: _corner()),
                  Positioned(top: -1, right: -1, child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(3.14159),
                    child: _corner(),
                  )),
                  Positioned(bottom: -1, left: -1, child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationX(3.14159),
                    child: _corner(),
                  )),
                  Positioned(bottom: -1, right: -1, child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationZ(3.14159),
                    child: _corner(),
                  )),
                ],
              ),
            ),
          ),
          // Instruction text + gallery upload button
          Positioned(
            bottom: 60,
            left: 0,
            right: 0,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: const Text(
                    'Point camera at a QR code to scan',
                    style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(height: 16),
                // elliecode — gallery upload shortcut
                ElevatedButton.icon(
                  onPressed: _pickQrFromGallery,
                  icon: const Icon(Icons.photo_library_outlined, size: 20),
                  label: const Text('Upload QR from gallery'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF1E40AF),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                  ),
                ),
                const SizedBox(height: 8),
                // elliecode — manual entry fallback
                TextButton(
                  onPressed: _enterCodeManually,
                  child: const Text(
                    'Enter code manually',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _corner() {
    return Container(
      width: 24,
      height: 24,
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: Color(0xFF60A5FA), width: 4),
          left: BorderSide(color: Color(0xFF60A5FA), width: 4),
        ),
        borderRadius: BorderRadius.only(topLeft: Radius.circular(4)),
      ),
    );
  }
}

class _ScanOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.55);
    const cutoutSize = 260.0;
    final cutoutLeft = (size.width - cutoutSize) / 2;
    final cutoutTop = (size.height - cutoutSize) / 2;
    final cutoutRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(cutoutLeft, cutoutTop, cutoutSize, cutoutSize),
      const Radius.circular(16),
    );
    final fullRect = Rect.fromLTWH(0, 0, size.width, size.height);
    final path = Path()
      ..addRect(fullRect)
      ..addRRect(cutoutRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
