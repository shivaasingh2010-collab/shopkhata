import 'package:material_ui/material_ui.dart';

class LedgerPalette {
  final Color gaveRed;
  final Color gaveContainer;
  final Color onGaveContainer;
  final Color gotGreen;
  final Color gotContainer;
  final Color onGotContainer;
  final Color warningAmber;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color borderSubtle;

  const LedgerPalette({
    required this.gaveRed,
    required this.gaveContainer,
    required this.onGaveContainer,
    required this.gotGreen,
    required this.gotContainer,
    required this.onGotContainer,
    required this.warningAmber,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.borderSubtle,
  });

  static const light = LedgerPalette(
    gaveRed: Color(0xFFB91C1C),
    gaveContainer: Color(0xFFFEE2E2),
    onGaveContainer: Color(0xFF7F1D1D),
    gotGreen: Color(0xFF15803D),
    gotContainer: Color(0xFFDCFCE7),
    onGotContainer: Color(0xFF14532D),
    warningAmber: Color(0xFFB45309),
    warningContainer: Color(0xFFFEF3C7),
    onWarningContainer: Color(0xFF78350F),
    borderSubtle: Color(0xFFE2E8F0),
  );

  static const dark = LedgerPalette(
    gaveRed: Color(0xFFF87171),
    gaveContainer: Color(0xFF451A1A),
    onGaveContainer: Color(0xFFFECACA),
    gotGreen: Color(0xFF4ADE80),
    gotContainer: Color(0xFF123821),
    onGotContainer: Color(0xFFBBF7D0),
    warningAmber: Color(0xFFFBBF24),
    warningContainer: Color(0xFF422C08),
    onWarningContainer: Color(0xFFFDE68A),
    borderSubtle: Color(0xFF334155),
  );

  static LedgerPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

class AppTheme {
  AppTheme._();

  static const Color _brandPrimaryLight = Color(0xFF1E3A8A);
  static const Color _brandPrimaryDark = Color(0xFF93C5FD);

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _brandPrimaryLight,
      brightness: Brightness.light,
      surface: const Color(0xFFF8FAFC),
    );
    return _baseTheme(colorScheme, LedgerPalette.light);
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _brandPrimaryDark,
      brightness: Brightness.dark,
      surface: const Color(0xFF0F172A),
    );
    return _baseTheme(colorScheme, LedgerPalette.dark);
  }

  static ThemeData _baseTheme(
    ColorScheme colorScheme,
    LedgerPalette palette,
  ) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.borderSubtle),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.borderSubtle),
        ),
      ),
    );
  }
}
