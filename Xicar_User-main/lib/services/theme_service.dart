import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Enum for available app themes
enum XicarTheme { blue, rainbow, bluePinkGreen }

/// A centralized theme service that provides color values based on the selected theme.
/// Uses a ValueNotifier to notify listeners (like the MaterialApp) when theme changes.
class ThemeService {
  ThemeService._();
  static final ThemeService _instance = ThemeService._();
  static ThemeService get instance => _instance;

  /// The current theme notifier — listen to this to rebuild on theme change
  final ValueNotifier<XicarTheme> themeNotifier = ValueNotifier(XicarTheme.rainbow);

  /// The currently active theme
  XicarTheme get currentTheme => themeNotifier.value;

  /// Initialize — load saved theme from SharedPreferences
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('app_theme') ?? 'rainbow';
    switch (saved) {
      case 'rainbow':
        themeNotifier.value = XicarTheme.rainbow;
        break;
      case 'bluePinkGreen':
        themeNotifier.value = XicarTheme.bluePinkGreen;
        break;
      default:
        themeNotifier.value = XicarTheme.blue;
    }
  }

  /// Change theme and persist
  Future<void> setTheme(XicarTheme theme) async {
    themeNotifier.value = theme;
    final prefs = await SharedPreferences.getInstance();
    String themeKey;
    switch (theme) {
      case XicarTheme.rainbow:
        themeKey = 'rainbow';
        break;
      case XicarTheme.bluePinkGreen:
        themeKey = 'bluePinkGreen';
        break;
      default:
        themeKey = 'blue';
    }
    await prefs.setString('app_theme', themeKey);
  }

  // ───────── Color palette getters ─────────
  // These map the blue shade numbers to the active theme's equivalent colors.

  /// Rainbow theme logo colors
  static const Color _rainbowTeal = Color(0xFF2DB5A3);
  static const Color _rainbowBlue = Color(0xFF5B8FD6);
  static const Color _rainbowPurple = Color(0xFF9B7FC7);
  static const Color _rainbowPink = Color(0xFFE85B9A);

  /// Blue-Pink-Green theme accent colors
  static const Color _bpgPink = Color(0xFFE91E63);       // Pink accent for fonts
  static const Color _bpgGreen = Color(0xFF4CAF50);       // Green accent for fonts

  // ── Blue palette (Flutter's Colors.blue material shades) ──
  static const Map<int, Color> _bluePalette = {
    50: Color(0xFFE3F2FD),
    100: Color(0xFFBBDEFB),
    200: Color(0xFF90CAF9),
    300: Color(0xFF64B5F6),
    400: Color(0xFF42A5F5),
    500: Color(0xFF2196F3),
    600: Color(0xFF1E88E5),
    700: Color(0xFF1976D2),
    800: Color(0xFF1565C0),
    900: Color(0xFF0D47A1),
  };
  static const Color _blueBase = Color(0xFF2196F3);

  // ── Rainbow palette — uses ALL 4 logo colors across the shade spectrum ──
  // Light shades → pink/magenta, mid shades → purple, dark shades → blue & teal
  static const Map<int, Color> _rainbowPalette = {
    50: Color(0xFFFCE4F0),   // very light pink wash
    100: Color(0xFFF3B8D4),  // light pink
    200: Color(0xFFE08ABB),  // soft pink (from logo pink)
    300: Color(0xFFCB7CC4),  // pink-purple blend
    400: Color(0xFFB07CCB),  // purple with pink tint
    500: Color(0xFF9B7FC7),  // LOGO PURPLE ★
    600: Color(0xFF7B85D0),  // blue-purple blend
    700: Color(0xFF5B8FD6),  // LOGO BLUE ★
    800: Color(0xFF3DA2BC),  // teal-blue blend
    900: Color(0xFF2DB5A3),  // LOGO TEAL ★
  };
  static const Color _rainbowBase = Color(0xFF9B7FC7); // Purple as primary

  // ── Blue-Pink-Green palette ──
  // Pink is the PRIMARY (buttons, icons, highlights), with blue backgrounds
  // (light shades) and green accent deeps. This gives a distinctive look
  // that is clearly different from the default Blue theme.
  static const Map<int, Color> _bluePinkGreenPalette = {
    50: Color(0xFFFCE4EC),   // very light pink wash (backgrounds)
    100: Color(0xFFF8BBD0),  // light pink
    200: Color(0xFFF48FB1),  // soft pink
    300: Color(0xFFF06292),  // medium pink
    400: Color(0xFFEC407A),  // vivid pink
    500: Color(0xFFE91E63),  // PINK PRIMARY ★
    600: Color(0xFFD81B60),  // deeper pink (buttons / app bar)
    700: Color(0xFFC2185B),  // dark pink
    800: Color(0xFF66BB6A),  // GREEN accent (deep)
    900: Color(0xFF2E7D32),  // GREEN accent (deepest)
  };
  static const Color _bluePinkGreenBase = Color(0xFFE91E63); // Pink as primary

  // ───────── Static accessors (check current theme) ─────────

  static bool get _isRainbow => _instance.currentTheme == XicarTheme.rainbow;
  static bool get _isBluePinkGreen => _instance.currentTheme == XicarTheme.bluePinkGreen;

  /// Get the active palette
  static Map<int, Color> get _activePalette {
    if (_isRainbow) return _rainbowPalette;
    if (_isBluePinkGreen) return _bluePinkGreenPalette;
    return _bluePalette;
  }

  /// Base color (unshaded) — replaces `Colors.blue`
  static Color get primary {
    if (_isRainbow) return _rainbowBase;
    if (_isBluePinkGreen) return _bluePinkGreenBase;
    return _blueBase;
  }

  /// The MaterialColor swatch for ThemeData.primarySwatch
  static MaterialColor get swatch {
    if (_isRainbow) return _rainbowSwatch;
    if (_isBluePinkGreen) return _bluePinkGreenSwatch;
    return Colors.blue;
  }

  /// Seed color for ColorScheme.fromSeed
  static Color get seedColor => primary;

  /// Shade accessors — replace `Colors.blue[50]`, `Colors.blue[100]`, etc.
  static Color get c50 => _activePalette[50]!;
  static Color get c100 => _activePalette[100]!;
  static Color get c200 => _activePalette[200]!;
  static Color get c300 => _activePalette[300]!;
  static Color get c400 => _activePalette[400]!;
  static Color get c500 => _activePalette[500]!;
  static Color get c600 => _activePalette[600]!;
  static Color get c700 => _activePalette[700]!;
  static Color get c800 => _activePalette[800]!;
  static Color get c900 => _activePalette[900]!;

  /// Gradient colors for buttons & decorations
  /// Blue theme: [blue700, blue500]  |  Rainbow theme: full logo gradient
  /// BluePinkGreen: pink → green gradient
  static List<Color> get gradientColors {
    if (_isRainbow) return [_rainbowTeal, _rainbowBlue, _rainbowPurple, _rainbowPink];
    if (_isBluePinkGreen) return [_bpgPink, _bluePinkGreenBase, _bpgGreen];
    return [_bluePalette[700]!, _bluePalette[500]!];
  }

  /// Short 2-color gradient (for smaller elements like buttons)
  static List<Color> get buttonGradient {
    if (_isRainbow) return [_rainbowBlue, _rainbowPink];
    if (_isBluePinkGreen) return [_bpgPink, _bpgGreen];
    return [_bluePalette[600]!, _bluePalette[400]!];
  }

  /// Font/text color — for BluePinkGreen theme uses pink, otherwise defaults
  static Color get fontPrimary {
    if (_isBluePinkGreen) return _bpgPink;
    return Colors.grey[900]!;
  }

  /// Secondary font color — for BluePinkGreen theme uses green
  static Color get fontSecondary {
    if (_isBluePinkGreen) return _bpgGreen;
    return Colors.grey[600]!;
  }

  /// Accent pink color (available for BluePinkGreen theme)
  static Color get accentPink => _bpgPink;

  /// Accent green color (available for BluePinkGreen theme)
  static Color get accentGreen => _bpgGreen;

  /// Build a ThemeData for the current theme
  static ThemeData buildThemeData() {
    final baseTheme = ThemeData(
      primarySwatch: swatch,
      primaryColor: c600,
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: Brightness.light,
      ),
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: c200,
        cursorColor: c600,
        selectionHandleColor: c600,
      ),
    );

    // Apply pink/green text styling for the BluePinkGreen theme
    if (_isBluePinkGreen) {
      return baseTheme.copyWith(
        textTheme: baseTheme.textTheme.apply(
          bodyColor: _bpgPink,
          displayColor: _bpgGreen,
        ),
        appBarTheme: baseTheme.appBarTheme.copyWith(
          foregroundColor: Colors.white,
          backgroundColor: c600,
          titleTextStyle: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return baseTheme;
  }

  // ── Rainbow MaterialColor swatch ──
  static final MaterialColor _rainbowSwatch = MaterialColor(
    _rainbowBase.value,
    <int, Color>{
      50: _rainbowPalette[50]!,
      100: _rainbowPalette[100]!,
      200: _rainbowPalette[200]!,
      300: _rainbowPalette[300]!,
      400: _rainbowPalette[400]!,
      500: _rainbowPalette[500]!,
      600: _rainbowPalette[600]!,
      700: _rainbowPalette[700]!,
      800: _rainbowPalette[800]!,
      900: _rainbowPalette[900]!,
    },
  );

  // ── Blue-Pink-Green MaterialColor swatch ──
  static final MaterialColor _bluePinkGreenSwatch = MaterialColor(
    _bluePinkGreenBase.value,
    <int, Color>{
      50: _bluePinkGreenPalette[50]!,
      100: _bluePinkGreenPalette[100]!,
      200: _bluePinkGreenPalette[200]!,
      300: _bluePinkGreenPalette[300]!,
      400: _bluePinkGreenPalette[400]!,
      500: _bluePinkGreenPalette[500]!,
      600: _bluePinkGreenPalette[600]!,
      700: _bluePinkGreenPalette[700]!,
      800: _bluePinkGreenPalette[800]!,
      900: _bluePinkGreenPalette[900]!,
    },
  );
}
