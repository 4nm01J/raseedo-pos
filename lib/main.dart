// =============================================================================
// MAIN ENTRY POINT & APP CONFIGURATION (`main.dart`)
// Kya karta hai: App ka starting point (`main()`) hai aur global providers + Light, Dark, AMOLED Pure-Black Dark, aur Dynamic Color themes setup karta hai.
// =============================================================================

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'providers/auth_provider.dart';
import 'providers/cloud_restore_provider.dart';
import 'providers/billing_provider.dart';
import 'providers/product_provider.dart';
import 'providers/shop_settings_provider.dart';
import 'providers/theme_provider.dart';

import 'services/google_sign_in_service.dart';
import 'services/printer_service.dart';

import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  try {
    await GoogleSignInService.initialize();
  } catch (e) {
    debugPrint('Google Sign-In initialization failed: $e');
  }

  try {
    await PrinterService.instance.load();
  } catch (e) {
    debugPrint('Printer settings load failed: $e');
  }

  runApp(const BillingApp());
}

class BillingApp extends StatelessWidget {
  const BillingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: const _AppWithTheme(),
    );
  }
}

class _AppWithTheme extends StatelessWidget {
  const _AppWithTheme();

  // Default Light Mode ColorScheme
  static final ColorScheme _defaultLightScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F2942),
    brightness: Brightness.light,
  ).copyWith(
    primary: const Color(0xFF0F2942),
    secondary: const Color(0xFF1D4ED8),
    tertiary: const Color(0xFF059669),
    surface: Colors.white,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: const Color(0xFFF8FAFC),
    surfaceContainer: const Color(0xFFF1F5F9),
    surfaceContainerHigh: const Color(0xFFE2E8F0),
    surfaceContainerHighest: const Color(0xFFE2E8F0),
  );

  // Default Dark Mode ColorScheme (Deep Black & Dark Blue)
  static final ColorScheme _defaultDarkScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF2563EB),
    brightness: Brightness.dark,
  ).copyWith(
    primary: const Color(0xFF2563EB),
    secondary: const Color(0xFF3B82F6),
    tertiary: const Color(0xFF10B981),
    surface: const Color(0xFF0C1526),
    surfaceContainerLowest: const Color(0xFF060A13),
    surfaceContainerLow: const Color(0xFF0A111F),
    surfaceContainer: const Color(0xFF101C33),
    surfaceContainerHigh: const Color(0xFF162440),
    surfaceContainerHighest: const Color(0xFF1C2D4F),
    outline: const Color(0xFF273B5E),
  );

  static ThemeData _buildLightTheme(ColorScheme? dynamicScheme) {
    final scheme = dynamicScheme != null
        ? dynamicScheme.harmonized()
        : _defaultLightScheme;
    final useDynamic = dynamicScheme != null;
    final appBarBg = useDynamic ? scheme.primary : const Color(0xFF071124);
    final appBarFg = useDynamic ? scheme.onPrimary : Colors.white;

    return ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      scaffoldBackgroundColor:
          useDynamic ? scheme.surfaceContainerLowest : const Color(0xFFF3F6FB),
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor: appBarFg,
        elevation: 0,
        scrolledUnderElevation: 2,
        centerTitle: false,
        iconTheme: IconThemeData(color: appBarFg),
        actionsIconTheme: IconThemeData(color: appBarFg),
        titleTextStyle: TextStyle(
          color: appBarFg,
          fontWeight: FontWeight.w800,
          fontSize: 18,
          letterSpacing: -0.2,
        ),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: scheme.outline.withValues(alpha: 0.45)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 4,
      ),
    );
  }

  static ThemeData _buildDarkTheme(
    ColorScheme? dynamicScheme, {
    required bool amoled,
  }) {
    ColorScheme scheme = dynamicScheme != null
        ? dynamicScheme.harmonized()
        : _defaultDarkScheme;

    if (amoled) {
      scheme = scheme.copyWith(
        surface: const Color(0xFF0A0A0A),
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF080808),
        surfaceContainer: const Color(0xFF101010),
        surfaceContainerHigh: const Color(0xFF161616),
        surfaceContainerHighest: const Color(0xFF1E1E1E),
        outline: const Color(0xFF2B2B2B),
      );
    }

    final scaffoldBg = amoled
        ? Colors.black
        : (dynamicScheme != null
            ? scheme.surfaceContainerLowest
            : const Color(0xFF060A13));
    final appBarBg = amoled
        ? Colors.black
        : (dynamicScheme != null
            ? scheme.surfaceContainerLow
            : const Color(0xFF091224));
    final cardBorder = amoled
        ? const Color(0xFF1F1F1F)
        : (dynamicScheme != null
            ? scheme.outlineVariant.withValues(alpha: 0.5)
            : const Color(0xFF1B2B48));

    return ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: scaffoldBg,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 2,
        centerTitle: false,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 18,
          letterSpacing: -0.2,
        ),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      cardTheme: CardThemeData(
        color: amoled ? const Color(0xFF0A0A0A) : scheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: cardBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: amoled ? const Color(0xFF0A0A0A) : scheme.surface,
        hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: cardBorder),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 4,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();

    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => ShopSettingsProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => ProductProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => CloudRestoreProvider(),
        ),
        ChangeNotifierProxyProvider<AuthProvider, BillingProvider>(
          create: (_) => BillingProvider(),
          update: (_, auth, billing) {
            billing ??= BillingProvider();
            billing.onAuthChanged(
              isLoggedIn: auth.isLoggedIn,
              email: auth.email,
            );
            return billing;
          },
        ),
      ],
      child: DynamicColorBuilder(
        builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
          final lightTheme = _buildLightTheme(
            themeProvider.useDynamicColor ? lightDynamic : null,
          );
          final darkTheme = _buildDarkTheme(
            themeProvider.useDynamicColor ? darkDynamic : null,
            amoled: themeProvider.isAmoledDark,
          );

          return MaterialApp(
            title: 'Raseedo: Cash Memo & POS Print',
            debugShowCheckedModeBanner: false,
            themeMode: themeProvider.themeMode,
            theme: lightTheme,
            darkTheme: darkTheme,
            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}
