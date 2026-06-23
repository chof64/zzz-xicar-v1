import 'package:flutter/material.dart';
import '../../services/theme_service.dart';

class ThemeScreen extends StatefulWidget {
  const ThemeScreen({super.key});

  @override
  State<ThemeScreen> createState() => _ThemeScreenState();
}

class _ThemeScreenState extends State<ThemeScreen> {
  late XicarTheme _selected;

  @override
  void initState() {
    super.initState();
    _selected = ThemeService.instance.currentTheme;
  }

  Future<void> _selectTheme(XicarTheme theme) async {
    setState(() => _selected = theme);
    await ThemeService.instance.setTheme(theme);
    if (!mounted) return;

    // Show confirmation
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: const [
            Icon(Icons.palette_rounded, color: Colors.white, size: 20),
            SizedBox(width: 10),
            Text('Theme applied', style: TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
        backgroundColor: ThemeService.c600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(milliseconds: 900),
      ),
    );

    // Force every screen below us to rebuild with the new palette by
    // resetting the nav stack back to Home. (Existing routes don't rebuild
    // from ThemeService static getters, so only a fresh build picks them up.)
    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Theme'),
        foregroundColor: Colors.white,
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: ThemeService.gradientColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Choose your theme',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.grey[800],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Personalize the look and feel of your app',
              style: TextStyle(fontSize: 14, color: Colors.grey[500]),
            ),
            const SizedBox(height: 24),

            // ── Default / Blue theme card ──
            _ThemeCard(
              title: 'Default',
              subtitle: 'Classic blue theme',
              isSelected: _selected == XicarTheme.blue,
              onTap: () => _selectTheme(XicarTheme.blue),
              preview: _BluePreview(),
            ),

            const SizedBox(height: 16),

            // ── Rainbow theme card ──
            _ThemeCard(
              title: 'Rainbow',
              subtitle: 'Inspired by the new Xicar logo',
              isSelected: _selected == XicarTheme.rainbow,
              onTap: () => _selectTheme(XicarTheme.rainbow),
              preview: _RainbowPreview(),
            ),

            const SizedBox(height: 16),

            // ── Blue Pink Green theme card ──
            _ThemeCard(
              title: 'Blue Pink Green',
              subtitle: 'Blue background with pink & green style',
              isSelected: _selected == XicarTheme.bluePinkGreen,
              onTap: () => _selectTheme(XicarTheme.bluePinkGreen),
              preview: _BluePinkGreenPreview(),
            ),
          ],
        ),
      ),
    );
  }
}

// ────────────────── Theme Card ──────────────────

class _ThemeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget preview;

  const _ThemeCard({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
    required this.preview,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? ThemeService.c600 : Colors.grey[300]!,
            width: isSelected ? 2.5 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: ThemeService.c200.withOpacity(0.5),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Preview area
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              child: SizedBox(
                height: 140,
                width: double.infinity,
                child: preview,
              ),
            ),

            // Info row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[900],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                        ),
                      ],
                    ),
                  ),
                  // Checkbox indicator
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? ThemeService.c600 : Colors.white,
                      border: Border.all(
                        color: isSelected ? ThemeService.c600 : Colors.grey[400]!,
                        width: 2,
                      ),
                    ),
                    child: isSelected
                        ? const Icon(Icons.check, color: Colors.white, size: 18)
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ────────────────── Blue Preview ──────────────────

class _BluePreview extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFE3F2FD),
      child: Column(
        children: [
          // Fake app bar
          Container(
            height: 44,
            decoration: const BoxDecoration(
              color: Color(0xFF1E88E5),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                const SizedBox(width: 12),
                const Text(
                  'Xicar',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          // Color swatches
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _swatch(const Color(0xFF1976D2)),
                const SizedBox(width: 8),
                _swatch(const Color(0xFF1E88E5)),
                const SizedBox(width: 8),
                _swatch(const Color(0xFF2196F3)),
                const SizedBox(width: 8),
                _swatch(const Color(0xFF42A5F5)),
                const SizedBox(width: 8),
                _swatch(const Color(0xFF90CAF9)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Fake button
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E88E5), Color(0xFF42A5F5)],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text(
                'Confirm Ride',
                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _swatch(Color c) {
    return Expanded(
      child: Container(
        height: 28,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

// ────────────────── Rainbow Preview ──────────────────

class _RainbowPreview extends StatelessWidget {
  static const _teal = Color(0xFF2DB5A3);
  static const _blue = Color(0xFF5B8FD6);
  static const _purple = Color(0xFF9B7FC7);
  static const _pink = Color(0xFFE85B9A);

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFFCE4F0), // light pink wash background
      child: Column(
        children: [
          // Fake app bar with full rainbow gradient
          Container(
            height: 44,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [_teal, _blue, _purple, _pink],
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                const SizedBox(width: 12),
                const Text(
                  'Xicar',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          // Color swatches
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _swatch(_teal),
                const SizedBox(width: 8),
                _swatch(_blue),
                const SizedBox(width: 8),
                _swatch(_purple),
                const SizedBox(width: 8),
                _swatch(_pink),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Fake button with full rainbow gradient
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_blue, _pink],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text(
                'Confirm Ride',
                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _swatch(Color c) {
    return Expanded(
      child: Container(
        height: 28,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

// ────────────────── Blue Pink Green Preview ──────────────────

class _BluePinkGreenPreview extends StatelessWidget {
  static const _pink = Color(0xFFE91E63);
  static const _green = Color(0xFF4CAF50);
  static const _blue600 = Color(0xFF1E88E5);
  static const _blue400 = Color(0xFF42A5F5);

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFE3F2FD), // light blue background
      child: Column(
        children: [
          // Fake app bar with blue background
          Container(
            height: 40,
            decoration: const BoxDecoration(
              color: _blue600,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                const SizedBox(width: 12),
                const Text(
                  'Xicar',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          // Color swatches showing blue + pink + green
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _swatch(_blue600),
                const SizedBox(width: 8),
                _swatch(_blue400),
                const SizedBox(width: 8),
                _swatch(_pink),
                const SizedBox(width: 8),
                _swatch(_green),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Sample text with pink & green font colors
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text(
                  'Pink',
                  style: TextStyle(color: _pink, fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  'Green',
                  style: TextStyle(color: _green, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          // Fake button with pink → green gradient
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_pink, _green],
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text(
                'Confirm Ride',
                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _swatch(Color c) {
    return Expanded(
      child: Container(
        height: 28,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}