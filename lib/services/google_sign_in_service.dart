// =============================================================================
// GOOGLE SIGN-IN SERVICE (`services/google_sign_in_service.dart`)
// Kya karta hai: Google Sign-In SDK ko initialize karta hai, Drive API scopes define karta hai, aur authentication errors ko easy-to-understand messages me convert karta hai.
// Kaise kaam karta hai: Singleton `GoogleSignIn.instance` ko `kGoogleWebClientId` ke saath ek hi baar initialize karta hai aur concurrent calls ko `_initialization` future se lock karta hai.
// Core Logic: Agar ek saath multiple places se `initialize()` call ho, toh duplicate initialization race condition nahi hoti aur OAuth errors (jaise SHA-1 mismatch ya test user restriction) user ko clear guidance ke saath dikhte hain.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;

import '../constants.dart';

class GoogleSignInService {
  // Private constructor taaki is class ka koi फालतू object na banaya ja sake (static utility class).
  GoogleSignInService._();

  // GoogleSignIn ka global singleton instance.
  static final GoogleSignIn instance = GoogleSignIn.instance;

  // Concurrent initialization calls ko synchronize karne ke liye cached Future aur flag.
  static Future<void>? _initialization;
  static bool _isInitialized = false;

  /// Google Drive par invoice PDFs aur JSON backup upload karne ke liye required OAuth scope (`drive.file`).
  static const List<String> driveScopes = <String>[
    drive.DriveApi.driveFileScope,
  ];

  // ---------------------------------------------------------------------------
  // INITIALIZE GOOGLE SIGN-IN
  // Kya karta hai: `GoogleSignIn.instance` ko `constants.dart` ke `kGoogleWebClientId` se initialize karta hai.
  // Kaise kaam karta hai: Agar pehle se initialize ho chuka hai (`_isInitialized == true`) toh turant return kar jata hai; agar initialization chal raha hai toh usi `_initialization` future ka wait karta hai.
  // Core Logic: Web par `clientId` aur Android/iOS par `serverClientId` pass karta hai taaki OAuth token बिना किसी configuration error ke mil sake.
  // ---------------------------------------------------------------------------
  static Future<void> initialize() async {
    if (_isInitialized) return;

    final existing = _initialization;
    if (existing != null) {
      try {
        await existing;
        return;
      } catch (_) {
        _initialization = null;
      }
    }

    final trimmedClientId = kGoogleWebClientId.trim();
    final future = instance.initialize(
      clientId: kIsWeb && trimmedClientId.isNotEmpty ? trimmedClientId : null,
      serverClientId:
          !kIsWeb && trimmedClientId.isNotEmpty ? trimmedClientId : null,
    );

    _initialization = future;

    try {
      await future;
      _isInitialized = true;
    } catch (e) {
      _initialization = null;
      _isInitialized = false;
      rethrow;
    }
  }

  /// Check karta hai ki current platform interactive authentication support karta hai ya nahi.
  static bool get supportsAuthenticate => instance.supportsAuthenticate();

  // ---------------------------------------------------------------------------
  // FORMAT AUTH ERROR
  // Kya karta hai: Technical `GoogleSignInException` ya Google Cloud API errors ko readable message me badalta hai.
  // Kaise kaam karta hai: Error code (`canceled`, `clientConfigurationError`, `DEVELOPER_ERROR`, `accessNotConfigured`) check karke exact troubleshooting steps return karta hai.
  // Core Logic: User ya developer ko cryptic error codes ke bajay clear reason batata hai (jaise SHA-1 check karna ya Google Drive API enable karna).
  // ---------------------------------------------------------------------------
  static String formatAuthError(Object error) {
    if (error is GoogleSignInException) {
      final code = error.code;
      final desc = error.description ?? '';

      if (code == GoogleSignInExceptionCode.canceled) {
        return 'Google Sign-In was cancelled. If the account picker closed immediately, ensure: (1) your email is added under Google Auth Platform -> Audience -> Test users, and (2) your APK is signed with SHA-1 your configured SHA-1 fingerprint.';
      }
      if (code == GoogleSignInExceptionCode.clientConfigurationError ||
          code == GoogleSignInExceptionCode.providerConfigurationError) {
        return 'Google Sign-In configuration error (${code.name}): $desc. Verify kGoogleWebClientId in lib/constants.dart.';
      }
      if (code == GoogleSignInExceptionCode.interrupted) {
        return 'Google Sign-In was interrupted. Please try again.';
      }
      if (code == GoogleSignInExceptionCode.uiUnavailable) {
        return 'Google Sign-In UI is currently unavailable on this device.';
      }
      if (desc.isNotEmpty) {
        return 'Google Sign-In failed (${code.name}): $desc';
      }
      return 'Google Sign-In failed (${code.name}).';
    }

    final raw = error.toString();

    if (raw.contains('28444') ||
        raw.contains('OAuth consent screen') ||
        raw.contains('test users') ||
        raw.contains('access_denied') ||
        raw.contains('restricted to')) {
      return 'Google OAuth consent screen restriction: Go to Google Cloud Console -> Google Auth Platform -> Audience -> Test users, and add your Gmail address.';
    }

    if (raw.contains('DEVELOPER_ERROR') ||
        raw.contains('ApiException: 10') ||
        raw.contains('statusCode=DEVELOPER_ERROR')) {
      return 'DEVELOPER_ERROR (ApiException 10): Ensure package name is com.example.billing_app and SHA-1 matches your configured SHA-1 fingerprint.';
    }

    if (raw.contains('Drive API has not been used') ||
        raw.contains('accessNotConfigured') ||
        raw.contains('drive.googleapis.com')) {
      return 'Google Drive API v3 is not enabled in your Google Cloud project. Go to Google Cloud Console -> APIs & Services -> Library -> enable "Google Drive API".';
    }

    return raw;
  }
}
