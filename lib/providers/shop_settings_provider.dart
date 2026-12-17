// =============================================================================
// SHOP SETTINGS PROVIDER (`providers/shop_settings_provider.dart`)
// Kya karta hai: Customizable Shop Name, Shop Address, Owner Phone Number, UPI ID, Custom Shop Logo, aur Auto Web Image Search setting ko SQLite (`app_settings`) me save aur load karta hai.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants.dart' as app_constants;
import '../services/db_helper.dart';
import '../services/drive_backup_service.dart';

class ShopSettingsProvider extends ChangeNotifier {
  static const String _keyShopName = 'shop_name';
  static const String _keyShopAddress = 'shop_address';
  static const String _keyOwnerPhone = 'owner_phone';
  static const String _keyUpiId = 'shop_upi_id';
  static const String _keyLogoPath = 'shop_logo_path';
  static const String _keyLogoBase64 = 'shop_logo_base64';
  static const String _keyLogoExt = 'shop_logo_ext';
  static const String _keyAutoWebImageSearch = 'auto_web_image_search';
  static const String _keyAutoDeletePaidBillsDays = 'auto_delete_paid_bills_days';
  static const String _keySplitViewOnMobile = 'split_view_on_mobile';
  static const String _keyInventoryManagement = 'inventory_management_enabled';
  static const String _keyCloudBackupMode = 'cloud_backup_mode';

  String _shopName = app_constants.kShopName;
  String _shopAddress = app_constants.kShopAddress;
  String _ownerPhone = app_constants.kShopMobile;
  String _upiId = '';
  String? _logoPath;
  bool _autoWebImageSearch = true;
  int _autoDeletePaidBillsDays = 0; // 0 = Off, 15, 30, 60, 90
  bool _splitViewOnMobile = false;
  bool _inventoryManagementEnabled = false;
  String _cloudBackupMode = 'pending_only'; // 'pending_only' | 'all_bills'
  bool _isLoading = true;

  String get shopName => _shopName;
  String get shopAddress => _shopAddress;
  String get ownerPhone => _ownerPhone;
  String get upiId => _upiId;
  bool get hasUpiId => _upiId.trim().isNotEmpty;
  String? get logoPath => _logoPath;
  bool get autoWebImageSearch => _autoWebImageSearch;
  int get autoDeletePaidBillsDays => _autoDeletePaidBillsDays;
  bool get splitViewOnMobile => _splitViewOnMobile;
  bool get inventoryManagementEnabled => _inventoryManagementEnabled;
  String get cloudBackupMode => _cloudBackupMode;
  bool get backupAllBillsMode => _cloudBackupMode == 'all_bills';
  String get autoDeletePaidBillsLabel {
    switch (_autoDeletePaidBillsDays) {
      case 15:
        return '15 Days';
      case 30:
        return '1 Month';
      case 60:
        return '2 Months';
      case 90:
        return '3 Months';
      default:
        return 'Off';
    }
  }
  bool get isLoading => _isLoading;

  bool get hasCustomLogo {
    if (kIsWeb || _logoPath == null || _logoPath!.trim().isEmpty) return false;
    return File(_logoPath!).existsSync();
  }

  ShopSettingsProvider() {
    loadSettings();
  }

  Future<void> loadSettings() async {
    try {
      final savedName = await DBHelper.getStringSetting(_keyShopName);
      final savedAddress = await DBHelper.getStringSetting(_keyShopAddress);
      final savedPhone = await DBHelper.getStringSetting(_keyOwnerPhone);
      final savedUpi = await DBHelper.getStringSetting(_keyUpiId);
      final savedLogo = await DBHelper.getStringSetting(_keyLogoPath);
      final savedAutoImage =
          await DBHelper.getStringSetting(_keyAutoWebImageSearch);
      final savedAutoDeleteDays =
          await DBHelper.getStringSetting(_keyAutoDeletePaidBillsDays);
      final savedSplitView =
          await DBHelper.getStringSetting(_keySplitViewOnMobile);
      final savedInventory =
          await DBHelper.getStringSetting(_keyInventoryManagement);
      final savedCloudMode =
          await DBHelper.getStringSetting(_keyCloudBackupMode);

      if (savedName != null && savedName.trim().isNotEmpty) {
        _shopName = savedName.trim();
      }
      if (savedAddress != null && savedAddress.trim().isNotEmpty) {
        _shopAddress = savedAddress.trim();
      }
      if (savedPhone != null && savedPhone.trim().isNotEmpty) {
        _ownerPhone = savedPhone.trim();
      }
      if (savedUpi != null) {
        _upiId = savedUpi.trim();
      }
      if (savedAutoImage != null) {
        _autoWebImageSearch = savedAutoImage != '0';
      }
      if (savedAutoDeleteDays != null) {
        final parsed = int.tryParse(savedAutoDeleteDays.trim()) ?? 0;
        _autoDeletePaidBillsDays =
            const [0, 15, 30, 60, 90].contains(parsed) ? parsed : 0;
      }
      if (savedSplitView != null) {
        _splitViewOnMobile = savedSplitView == '1';
      }
      if (savedInventory != null) {
        _inventoryManagementEnabled = savedInventory == '1';
      }
      if (savedCloudMode == 'all_bills' || savedCloudMode == 'pending_only') {
        _cloudBackupMode = savedCloudMode!;
      }
      _logoPath = null;
      if (!kIsWeb) {
        if (savedLogo != null &&
            savedLogo.trim().isNotEmpty &&
            File(savedLogo).existsSync()) {
          _logoPath = savedLogo;
        } else {
          // App reinstall / DB restore ke baad agar local logo file missing ho toh SQLite me saved base64 se logo recreate karta hai.
          final savedLogoB64 = await DBHelper.getStringSetting(_keyLogoBase64);
          final savedLogoExt =
              (await DBHelper.getStringSetting(_keyLogoExt))?.trim();
          if (savedLogoB64 != null && savedLogoB64.trim().isNotEmpty) {
            try {
              final restoredBytes = base64Decode(savedLogoB64.trim());
              if (restoredBytes.isNotEmpty) {
                final docsDir = await getApplicationDocumentsDirectory();
                final safeExt = (savedLogoExt != null &&
                        savedLogoExt.startsWith('.') &&
                        savedLogoExt.length <= 6)
                    ? savedLogoExt
                    : '.png';
                final restoredPath = p.join(
                  docsDir.path,
                  'shop_logo_restored$safeExt',
                );
                await File(restoredPath)
                    .writeAsBytes(restoredBytes, flush: true);
                _logoPath = restoredPath;
                await DBHelper.setStringSetting(_keyLogoPath, restoredPath);
              }
            } catch (e) {
              debugPrint('Error materializing shop logo from DB: $e');
            }
          }
        }
      }
    } catch (e) {
      debugPrint('ShopSettingsProvider load error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> saveSettings({
    required String shopName,
    required String shopAddress,
    required String ownerPhone,
    String? upiId,
  }) async {
    final cleanName = shopName.trim().isEmpty
        ? app_constants.kShopName
        : shopName.trim();
    final cleanAddress = shopAddress.trim().isEmpty
        ? app_constants.kShopAddress
        : shopAddress.trim();
    final cleanPhone = ownerPhone.trim().isEmpty
        ? app_constants.kShopMobile
        : ownerPhone.trim();
    final cleanUpi = (upiId ?? _upiId).trim();

    _shopName = cleanName;
    _shopAddress = cleanAddress;
    _ownerPhone = cleanPhone;
    _upiId = cleanUpi;
    notifyListeners();

    await DBHelper.setStringSetting(_keyShopName, cleanName);
    await DBHelper.setStringSetting(_keyShopAddress, cleanAddress);
    await DBHelper.setStringSetting(_keyOwnerPhone, cleanPhone);
    if (cleanUpi.isEmpty) {
      await DBHelper.removeStringSetting(_keyUpiId);
    } else {
      await DBHelper.setStringSetting(_keyUpiId, cleanUpi);
    }

    await DBHelper.setStringSetting('business_setup_completed', '1');

    // Signed-in Google account ke Drive folder me business details + logo silently backup karta hai.
    unawaited(syncBusinessProfileToCloud(interactive: false));
  }

  Future<void> setAutoWebImageSearch(bool enabled) async {
    _autoWebImageSearch = enabled;
    notifyListeners();
    await DBHelper.setStringSetting(
      _keyAutoWebImageSearch,
      enabled ? '1' : '0',
    );
  }

  Future<void> setAutoDeletePaidBillsDays(int days) async {
    final safeDays = const [0, 15, 30, 60, 90].contains(days) ? days : 0;
    _autoDeletePaidBillsDays = safeDays;
    notifyListeners();
    await DBHelper.setStringSetting(
      _keyAutoDeletePaidBillsDays,
      safeDays.toString(),
    );
  }

  Future<void> setSplitViewOnMobile(bool enabled) async {
    _splitViewOnMobile = enabled;
    notifyListeners();
    await DBHelper.setStringSetting(_keySplitViewOnMobile, enabled ? '1' : '0');
  }

  Future<void> setInventoryManagementEnabled(bool enabled) async {
    _inventoryManagementEnabled = enabled;
    notifyListeners();
    await DBHelper.setStringSetting(
      _keyInventoryManagement,
      enabled ? '1' : '0',
    );
  }

  Future<void> setCloudBackupMode(String mode) async {
    final safe = mode == 'all_bills' ? 'all_bills' : 'pending_only';
    _cloudBackupMode = safe;
    notifyListeners();
    await DBHelper.setStringSetting(_keyCloudBackupMode, safe);
  }

  Future<bool> updateLogoFromFile(String sourcePath) async {
    if (kIsWeb) return false;
    try {
      final sourceFile = File(sourcePath);
      if (!sourceFile.existsSync()) return false;

      final docsDir = await getApplicationDocumentsDirectory();
      final ext = p.extension(sourcePath).isNotEmpty
          ? p.extension(sourcePath)
          : '.png';
      final destPath = p.join(
        docsDir.path,
        'shop_logo_${DateTime.now().millisecondsSinceEpoch}$ext',
      );

      if (_logoPath != null && _logoPath!.isNotEmpty) {
        final oldFile = File(_logoPath!);
        if (oldFile.existsSync()) {
          await oldFile.delete();
        }
      }

      await sourceFile.copy(destPath);
      final logoBytes = await File(destPath).readAsBytes();
      final logoB64 = base64Encode(logoBytes);
      _logoPath = destPath;
      await DBHelper.setStringSetting(_keyLogoPath, destPath);
      await DBHelper.setStringSetting(_keyLogoBase64, logoB64);
      await DBHelper.setStringSetting(_keyLogoExt, ext);
      notifyListeners();
      unawaited(syncBusinessProfileToCloud(interactive: false));
      return true;
    } catch (e) {
      debugPrint('Error saving custom logo: $e');
      return false;
    }
  }

  Future<void> resetLogo() async {
    if (!kIsWeb && _logoPath != null && _logoPath!.isNotEmpty) {
      try {
        final file = File(_logoPath!);
        if (file.existsSync()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint('Error deleting custom logo: $e');
      }
    }
    _logoPath = null;
    await DBHelper.removeStringSetting(_keyLogoPath);
    await DBHelper.removeStringSetting(_keyLogoBase64);
    await DBHelper.removeStringSetting(_keyLogoExt);
    notifyListeners();
    unawaited(syncBusinessProfileToCloud(interactive: false));
  }

  /// Current business details (Shop Name, Address, Owner Phone, UPI ID) aur Shop Logo (base64) ka cloud backup payload banata hai.
  Future<Map<String, dynamic>> buildBusinessProfilePayload() async {
    String? logoB64;
    String logoExt = '.png';

    if (!kIsWeb && _logoPath != null && _logoPath!.trim().isNotEmpty) {
      final f = File(_logoPath!);
      if (f.existsSync()) {
        try {
          final bytes = await f.readAsBytes();
          if (bytes.isNotEmpty) {
            logoB64 = base64Encode(bytes);
            final ext = p.extension(_logoPath!);
            if (ext.isNotEmpty && ext.length <= 6) {
              logoExt = ext;
            }
          }
        } catch (e) {
          debugPrint('Read logo bytes for cloud backup error: $e');
        }
      }
    }

    if (logoB64 == null) {
      final dbB64 = await DBHelper.getStringSetting(_keyLogoBase64);
      if (dbB64 != null && dbB64.trim().isNotEmpty) {
        logoB64 = dbB64.trim();
        final dbExt = await DBHelper.getStringSetting(_keyLogoExt);
        if (dbExt != null && dbExt.trim().startsWith('.')) {
          logoExt = dbExt.trim();
        }
      }
    }

    return <String, dynamic>{
      'shopName': _shopName,
      'shopAddress': _shopAddress,
      'ownerPhone': _ownerPhone,
      'upiId': _upiId,
      'logoBase64': logoB64,
      'logoExt': logoExt,
    };
  }

  /// Business details + logo ko signed-in Google account ke Drive backup me upload karta hai.
  Future<bool> syncBusinessProfileToCloud({bool interactive = false}) async {
    try {
      final setupDone =
          await DBHelper.getStringSetting('business_setup_completed');
      if (setupDone != '1' && !interactive) {
        // First-time default placeholder values upload na hon jab tak user khud business details save na kare.
        return false;
      }
      final payload = await buildBusinessProfilePayload();
      return await DriveBackupService().uploadBusinessProfile(
        payload,
        interactive: interactive,
      );
    } catch (e) {
      debugPrint('SYNC BUSINESS PROFILE TO CLOUD ERROR: $e');
      return false;
    }
  }

  /// Google Drive se downloaded business profile (shop name, address, phone, UPI ID + logo) ko local SQLite aur file storage me restore karta hai.
  Future<bool> applyRestoredBusinessProfile(
    Map<String, dynamic> profile,
  ) async {
    try {
      final restoredName = profile['shopName']?.toString().trim() ?? '';
      final restoredAddress = profile['shopAddress']?.toString().trim() ?? '';
      final restoredPhone = profile['ownerPhone']?.toString().trim() ?? '';
      final restoredUpi = profile['upiId']?.toString().trim() ?? '';
      final restoredLogoB64 = profile['logoBase64']?.toString().trim();
      final restoredLogoExtRaw = profile['logoExt']?.toString().trim() ?? '.png';
      final safeExt = (restoredLogoExtRaw.startsWith('.') &&
              restoredLogoExtRaw.length <= 6)
          ? restoredLogoExtRaw
          : '.png';

      if (restoredName.isNotEmpty) {
        _shopName = restoredName;
        await DBHelper.setStringSetting(_keyShopName, restoredName);
      }
      if (restoredAddress.isNotEmpty) {
        _shopAddress = restoredAddress;
        await DBHelper.setStringSetting(_keyShopAddress, restoredAddress);
      }
      if (restoredPhone.isNotEmpty) {
        _ownerPhone = restoredPhone;
        await DBHelper.setStringSetting(_keyOwnerPhone, restoredPhone);
      }
      _upiId = restoredUpi;
      if (restoredUpi.isEmpty) {
        await DBHelper.removeStringSetting(_keyUpiId);
      } else {
        await DBHelper.setStringSetting(_keyUpiId, restoredUpi);
      }

      if (restoredLogoB64 != null && restoredLogoB64.isNotEmpty) {
        await DBHelper.setStringSetting(_keyLogoBase64, restoredLogoB64);
        await DBHelper.setStringSetting(_keyLogoExt, safeExt);

        if (!kIsWeb) {
          try {
            final bytes = base64Decode(restoredLogoB64);
            if (bytes.isNotEmpty) {
              final docsDir = await getApplicationDocumentsDirectory();
              final destPath = p.join(
                docsDir.path,
                'shop_logo_cloud_${DateTime.now().millisecondsSinceEpoch}$safeExt',
              );
              if (_logoPath != null && _logoPath!.isNotEmpty) {
                final oldFile = File(_logoPath!);
                if (oldFile.existsSync()) {
                  try {
                    await oldFile.delete();
                  } catch (_) {}
                }
              }
              await File(destPath).writeAsBytes(bytes, flush: true);
              _logoPath = destPath;
              await DBHelper.setStringSetting(_keyLogoPath, destPath);
            }
          } catch (e) {
            debugPrint('Error writing restored cloud logo: $e');
          }
        }
      }

      if (restoredName.isNotEmpty) {
        await DBHelper.setStringSetting('business_setup_completed', '1');
      }

      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('APPLY RESTORED BUSINESS PROFILE ERROR: $e');
      return false;
    }
  }
}
