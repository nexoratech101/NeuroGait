import 'package:flutter/material.dart';

/// Trillium Bionics colours, theme and logo, matching the company website.
abstract final class Brand {
  static const String name = 'Trillium Bionics';

  static const Color navy = Color(0xFF13335C);
  static const Color teal = Color(0xFF1A9C90);
  static const Color tealInk = Color(0xFF0B7068);
  static const Color sky = Color(0xFF3A96C8);
  static const Color ink = Color(0xFF0E1B2E);
  static const Color slate = Color(0xFF556377);
  static const Color mist = Color(0xFFF4F7F9);
  static const Color line = Color(0xFFE0E6ED);
  static const Color paper = Color(0xFFFFFFFF);
  static const Color alert = Color(0xFFC62828);

  /// One colour per sensor unit: the three petals of the logo first.
  static const List<Color> unitColors = [teal, sky, navy, slate];

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(seedColor: navy).copyWith(
      primary: navy,
      onPrimary: paper,
      secondary: tealInk,
      onSecondary: paper,
      tertiary: sky,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: slate,
      error: alert,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: mist,
      dividerColor: line,
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        foregroundColor: navy,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(
        color: paper,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}

/// Petal mark and wordmark for the main app bar.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: Brand.name,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('assets/brand/mark.png', height: 32),
          const SizedBox(width: 8),
          Flexible(
            child: Image.asset(
              'assets/brand/wordmark.png',
              height: 28,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
            ),
          ),
        ],
      ),
    );
  }
}
