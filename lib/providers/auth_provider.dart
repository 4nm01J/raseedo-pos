// =============================================================================
// AUTH PROVIDER (`providers/auth_provider.dart`)
// Kya karta hai: User ke Google Sign-In login state, email, shop owner name, aur persistent session ko manage karta hai.
// Kaise kaam karta hai:
// 1. App start hote hi SQLite ke `user_session` table se cached profile restore karta hai bina koi annoying Google Account Picker popup dikhaye.
// 2. `GoogleSignInService.instance.authenticationEvents` stream ko sunta hai taaki sign-in ya manual sign-out hone par UI turant update ho.
// Core Logic: Session ko SQLite me cache rakhne se user ko baar-baar login nahi karna padta, aur sirf manual logout button dabane par hi session clear hota hai.
// =============================================================================

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/db_helper.dart';
import '../services/google_sign_in_service.dart';
import '../services/drive_backup_service.dart';

class AuthProvider extends ChangeNotifier {
  // Authentication state variables jo UI drawer aur app bar me observe kiye jate hain.
  bool isLoading = true;
  bool isLoggedIn = false;

  String? email;
  String? shopName;
  String? errorMessage;

  // Track karta hai ki logout user ne khud button daba kar kiya hai ya background token event hai.
  bool _manualLogoutInProgress = false;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _authSubscription;

  // ---------------------------------------------------------------------------
  // CONSTRUCTOR
  // Kya karta hai: Auth listener start karta hai aur SQLite se saved login session restore karta hai.
  // Kaise kaam karta hai: `_initAuthListener()` aur `_restoreSession()` ko call karta hai.
  // Core Logic: Non-blocking startup ensure karta hai taaki SplashScreen aur HomeScreen bina ruke کھل sakein.
  // ---------------------------------------------------------------------------
  AuthProvider() {
    _initAuthListener();
    _restoreSession();
  }

  // ---------------------------------------------------------------------------
  // AUTH EVENT STREAM LISTENER (`_initAuthListener`)
  // Kya karta hai: Google Sign-In ke sign-in aur sign-out events ko real-time me handle karta hai.
  // Kaise kaam karta hai: `SignIn` event aane par `DriveBackupService` me account set karta hai, SQLite me profile save karta hai aur `notifyListeners()` call karta hai.
  // Core Logic: `SignOut` event par sirf tab logout karta hai jab `_manualLogoutInProgress == true` ho, taaki temporary offline hone par user accidentally logout na ho jaye.
  // ---------------------------------------------------------------------------
  void _initAuthListener() {
    try {
      _authSubscription =
          GoogleSignInService.instance.authenticationEvents.listen(
        (GoogleSignInAuthenticationEvent event) async {
          switch (event) {
            case GoogleSignInAuthenticationEventSignIn():
              final account = event.user;
              DriveBackupService().setGoogleAccount(account);
              isLoggedIn = true;
              email = account.email;
              shopName = account.displayName ?? shopName ?? account.email;
              errorMessage = null;
              await _saveCachedProfile();
              notifyListeners();
              break;
            case GoogleSignInAuthenticationEventSignOut():
              // Sirf tab sign out karega jab user ne manually Logout button dabaya ho.
              if (_manualLogoutInProgress) {
                await DriveBackupService().signOut();
                await _clearCachedProfile();
                isLoggedIn = false;
                email = null;
                shopName = null;
                notifyListeners();
              }
              break;
          }
        },
        onError: (Object error) {
          debugPrint('AUTH EVENT STREAM ERROR: $error');
        },
      );
    } catch (e) {
      debugPrint('AUTH LISTENER INIT ERROR: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // DISPOSE
  // Kya karta hai: Provider destroy hone par auth stream subscription cancel karta hai.
  // Kaise kaam karta hai: `_authSubscription?.cancel()` call karta hai.
  // Core Logic: Memory leaks ko prevent karta hai.
  // ---------------------------------------------------------------------------
  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------
  // CACHED PROFILE HELPERS (SQLite `user_session` Table)
  // Kya karta hai: User ka email aur display name SQLite se load, save aur clear karta hai.
  // Kaise kaam karta hai: `DBHelper.getSession()`, `DBHelper.saveSession()`, aur `DBHelper.clearSession()` call karta hai.
  // Core Logic: Offline hone par bhi app ko pata rehta hai ki kaunsa shop owner signed-in hai.
  // ------------------------------------------------------------

  Future<bool> _loadCachedProfile() async {
    try {
      final sessionRow = await DBHelper.getSession();
      if (sessionRow != null) {
        final dbEmail = sessionRow['email']?.toString().trim();
        final dbName = sessionRow['display_name']?.toString().trim();
        if (dbEmail != null && dbEmail.isNotEmpty) {
          email = dbEmail;
          shopName = (dbName != null && dbName.isNotEmpty) ? dbName : dbEmail;
          return true;
        }
      }
    } catch (e) {
      debugPrint('SQLITE SESSION LOAD ERROR: $e');
    }
    return false;
  }

  Future<void> _saveCachedProfile() async {
    if (isLoggedIn && email != null && email!.trim().isNotEmpty) {
      try {
        await DBHelper.saveSession(
          email: email!.trim(),
          displayName: shopName?.trim(),
        );
      } catch (e) {
        debugPrint('SQLITE SESSION SAVE ERROR: $e');
      }
    }
  }

  Future<void> _clearCachedProfile() async {
    try {
      await DBHelper.clearSession();
    } catch (e) {
      debugPrint('SQLITE SESSION CLEAR ERROR: $e');
    }
  }

  // ------------------------------------------------------------
  // RESTORE LOGIN SESSION (NO ACCOUNT PICKER POPUP ON STARTUP)
  // Kya karta hai: App khulte hi saved session check karke `isLoggedIn = true` set karta hai.
  // Kaise kaam karta hai: Pehle `_loadCachedProfile()` check karta hai; agar SQLite me session mil jaye toh bina Android Credential Manager popup trigger kiye login state restore kar leta hai.
  // Core Logic: Har app restart par annoying Google Account Picker bottom sheet aane se rokta hai.
  // ------------------------------------------------------------

  Future<void> _restoreSession() async {
    try {
      final hadSavedSession = await _loadCachedProfile();

      if (hadSavedSession && email != null && email!.isNotEmpty) {
        isLoggedIn = true;
      } else {
        final driveAccount = DriveBackupService().currentAccount;
        if (driveAccount != null) {
          isLoggedIn = true;
          email = driveAccount.email;
          shopName = driveAccount.displayName ?? driveAccount.email;
          await _saveCachedProfile();
        } else {
          isLoggedIn = false;
        }
      }
    } catch (e) {
      debugPrint('RESTORE SESSION ERROR: $e');
      isLoggedIn = email != null && email!.isNotEmpty;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------
  // GOOGLE LOGIN (WITH DRIVE AUTHORIZATION)
  // Kya karta hai: User ke "Sign In with Google" tap karne par interactive login aur Drive permission flow chalata hai.
  // Kaise kaam karta hai: `DriveBackupService().connect(authorizeDriveScopes: true)` call karta hai aur success hone par SQLite me session save karta hai.
  // Core Logic: Agar koi error aaye toh `GoogleSignInService.formatAuthError` se clear error message set karta hai.
  // ------------------------------------------------------------

  Future<bool> signInWithGoogle() async {
    errorMessage = null;
    isLoading = true;
    notifyListeners();

    try {
      final connected = await DriveBackupService().connect(
        authorizeDriveScopes: true,
      );
      final account = DriveBackupService().currentAccount;

      if (!connected || account == null) {
        errorMessage =
            DriveBackupService().lastError ?? 'Google Sign-In failed.';
        return false;
      }

      isLoggedIn = true;
      email = account.email;
      shopName = account.displayName ?? account.email;
      await _saveCachedProfile();

      if (!DriveBackupService().isDriveAuthorized &&
          DriveBackupService().lastError != null) {
        errorMessage = DriveBackupService().lastError;
      }

      return true;
    } catch (e, stacktrace) {
      debugPrint('GOOGLE SIGN IN ERROR: $e\n$stacktrace');
      errorMessage = GoogleSignInService.formatAuthError(e);
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------
  // LOGOUT (MANUAL ONLY)
  // Kya karta hai: User ke "Sign Out" button dabane par Google account aur local SQLite session dono se logout karta hai.
  // Kaise kaam karta hai: `_manualLogoutInProgress = true` set karke SQLite session clear karta hai, GoogleSignIn aur DriveBackupService sign-out karta hai, aur UI notify karta hai.
  // Core Logic: `finally` block me `_manualLogoutInProgress = false` reset karta hai taaki state hamesha consistent rahe.
  // ------------------------------------------------------------

  Future<void> logout() async {
    errorMessage = null;
    _manualLogoutInProgress = true;

    try {
      await _clearCachedProfile();

      try {
        await GoogleSignInService.instance.signOut();
      } catch (e) {
        debugPrint('GOOGLE LOGOUT ERROR: $e');
      }

      try {
        await DriveBackupService().signOut();
      } catch (e) {
        debugPrint('DRIVE LOGOUT ERROR: $e');
      }

      isLoggedIn = false;
      email = null;
      shopName = null;

      notifyListeners();
    } finally {
      _manualLogoutInProgress = false;
    }
  }
}
