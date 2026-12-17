// =============================================================================
// DATABASE BACKUP & RESTORE SERVICE (`services/database_backup_service.dart`)
// Kya karta hai: Poore SQLite `.db` file (products + web image URLs + bill history + shop settings) ka Local Storage backup, Export/Share, Import/Restore, aur Google Drive Cloud backup/restore manage karta hai.
// =============================================================================

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import 'db_helper.dart';
import 'drive_backup_service.dart';

class DbBackupResult {
  final bool success;
  final String message;
  final String? filePath;

  const DbBackupResult({
    required this.success,
    required this.message,
    this.filePath,
  });
}

class DatabaseBackupService {
  static const String _keyLastLocalBackup = 'last_local_db_backup';
  static const String _keyLastCloudBackup = 'last_cloud_db_backup';
  static final DateFormat _stampFmt = DateFormat('yyyyMMdd_HHmmss');
  static final DateFormat _displayFmt = DateFormat('dd MMM yyyy, hh:mm a');

  /// SQLite file magic header ("SQLite format 3\0") verify karta hai taaki galat ya corrupt file restore na ho.
  static bool _isValidSqliteBytes(List<int> bytes) {
    const header = [
      0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66,
      0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00,
    ];
    if (bytes.length < header.length) return false;
    for (int i = 0; i < header.length; i++) {
      if (bytes[i] != header[i]) return false;
    }
    return true;
  }

  /// Local storage backup ke liye Android storage permission request karta hai.
  static Future<bool> requestLocalStoragePermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;

    try {
      // Android 11+ (API 30+) ke liye MANAGE_EXTERNAL_STORAGE check/request
      final manageStatus = await Permission.manageExternalStorage.status;
      if (manageStatus.isGranted) return true;

      final storageStatus = await Permission.storage.status;
      if (storageStatus.isGranted) return true;

      final reqStorage = await Permission.storage.request();
      if (reqStorage.isGranted) return true;

      final reqManage = await Permission.manageExternalStorage.request();
      return reqManage.isGranted;
    } catch (e) {
      debugPrint('Storage permission request error: $e');
      return false;
    }
  }

  /// Current `.db` file ka size bytes me return karta hai.
  static Future<int> getDatabaseSizeBytes() async {
    if (kIsWeb) return 0;
    try {
      final path = await DBHelper.getDatabaseFilePath();
      final file = File(path);
      if (!file.existsSync()) return 0;
      return await file.length();
    } catch (_) {
      return 0;
    }
  }

  static Future<String?> getLastLocalBackupTime() =>
      DBHelper.getStringSetting(_keyLastLocalBackup);

  static Future<String?> getLastCloudBackupTime() =>
      DBHelper.getStringSetting(_keyLastCloudBackup);

  /// Local storage (`/storage/emulated/0/Download/Raseedo_Backups/` ya app storage fallback) me `.db` backup save karta hai.
  static Future<DbBackupResult> backupToLocalStorage() async {
    if (kIsWeb) {
      return const DbBackupResult(
        success: false,
        message: 'Local .db backup is supported on mobile and desktop apps.',
      );
    }

    try {
      final hasPermission = await requestLocalStoragePermission();
      final dbPath = await DBHelper.getDatabaseFilePath();
      final dbFile = File(dbPath);
      if (!dbFile.existsSync()) {
        return const DbBackupResult(
          success: false,
          message: 'Database file not found yet. Add a product or bill first.',
        );
      }

      final fileName = 'raseedo_backup_${_stampFmt.format(DateTime.now())}.db';
      Directory? targetDir;

      if (Platform.isAndroid && hasPermission) {
        final publicDownloads = Directory('/storage/emulated/0/Download/Raseedo_Backups');
        try {
          if (!publicDownloads.existsSync()) {
            await publicDownloads.create(recursive: true);
          }
          targetDir = publicDownloads;
        } catch (_) {
          targetDir = null;
        }
      }

      if (targetDir == null) {
        final baseDir = Platform.isAndroid
            ? (await getExternalStorageDirectory() ??
                await getApplicationDocumentsDirectory())
            : await getApplicationDocumentsDirectory();
        targetDir = Directory(p.join(baseDir.path, 'Raseedo_Backups'));
        if (!targetDir.existsSync()) {
          await targetDir.create(recursive: true);
        }
      }

      // Close SQLite cleanly before copying file so WAL/journal is flushed.
      await DBHelper.closeDatabase();
      final destPath = p.join(targetDir.path, fileName);
      await dbFile.copy(destPath);

      // Re-open & save last backup timestamp
      final stamp = _displayFmt.format(DateTime.now());
      await DBHelper.setStringSetting(_keyLastLocalBackup, stamp);

      return DbBackupResult(
        success: true,
        filePath: destPath,
        message: hasPermission
            ? 'Backup saved to ${targetDir.path}/$fileName'
            : 'Storage permission not granted for public Downloads; saved safely to app folder: $fileName',
      );
    } catch (e) {
      return DbBackupResult(
        success: false,
        message: 'Local backup failed: $e',
      );
    }
  }

  /// `.db` backup file create karke system Share sheet se export karta hai.
  static Future<DbBackupResult> exportAndShareDatabase() async {
    if (kIsWeb) {
      return const DbBackupResult(
        success: false,
        message: 'Export is supported on mobile and desktop apps.',
      );
    }

    try {
      final dbPath = await DBHelper.getDatabaseFilePath();
      final dbFile = File(dbPath);
      if (!dbFile.existsSync()) {
        return const DbBackupResult(
          success: false,
          message: 'Database file not found yet.',
        );
      }

      final tempDir = await getTemporaryDirectory();
      final fileName = 'raseedo_backup_${_stampFmt.format(DateTime.now())}.db';
      final exportPath = p.join(tempDir.path, fileName);

      await DBHelper.closeDatabase();
      await dbFile.copy(exportPath);

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(exportPath)],
          subject: 'Raseedo Database Backup ($fileName)',
          text:
              'Complete Raseedo SQLite database backup (products, web image links, bill history & shop settings).',
        ),
      );

      final stamp = _displayFmt.format(DateTime.now());
      await DBHelper.setStringSetting(_keyLastLocalBackup, stamp);

      return DbBackupResult(
        success: true,
        filePath: exportPath,
        message: 'Database exported: $fileName',
      );
    } catch (e) {
      return DbBackupResult(
        success: false,
        message: 'Export failed: $e',
      );
    }
  }

  /// Kisi bhi picked `.db` file ko validate karke current database se safely replace karta hai (auto rollback ke saath).
  static Future<DbBackupResult> importDatabaseFromFile(String sourcePath) async {
    if (kIsWeb) {
      return const DbBackupResult(
        success: false,
        message: 'Import is supported on mobile and desktop apps.',
      );
    }

    try {
      final sourceFile = File(sourcePath);
      if (!sourceFile.existsSync()) {
        return const DbBackupResult(
          success: false,
          message: 'Selected backup file does not exist.',
        );
      }

      final bytes = await sourceFile.readAsBytes();
      if (!_isValidSqliteBytes(bytes)) {
        return const DbBackupResult(
          success: false,
          message:
              'Invalid file selected. Please choose a valid SQLite (.db) backup file.',
        );
      }

      return await _replaceDatabaseBytes(bytes);
    } catch (e) {
      return DbBackupResult(
        success: false,
        message: 'Import failed: $e',
      );
    }
  }

  /// Poore `.db` file ko Google Drive cloud me upload karta hai.
  static Future<DbBackupResult> backupToGoogleDrive() async {
    if (kIsWeb) {
      return const DbBackupResult(
        success: false,
        message: 'Cloud .db backup is supported on mobile and desktop apps.',
      );
    }

    try {
      final dbPath = await DBHelper.getDatabaseFilePath();
      final dbFile = File(dbPath);
      if (!dbFile.existsSync()) {
        return const DbBackupResult(
          success: false,
          message: 'Database file not found yet.',
        );
      }

      // Ensure custom shop logo bytes are stored in SQLite before uploading `.db` and also sync `raseedo_business_profile.json`.
      final shopName = await DBHelper.getStringSetting('shop_name');
      final shopAddress = await DBHelper.getStringSetting('shop_address');
      final ownerPhone = await DBHelper.getStringSetting('owner_phone');
      final upiId = await DBHelper.getStringSetting('shop_upi_id') ?? '';
      final logoPath = await DBHelper.getStringSetting('shop_logo_path');
      String? logoB64 = await DBHelper.getStringSetting('shop_logo_base64');
      String logoExt = await DBHelper.getStringSetting('shop_logo_ext') ?? '.png';

      if (logoPath != null && logoPath.trim().isNotEmpty) {
        final logoFile = File(logoPath);
        if (logoFile.existsSync()) {
          final logoBytes = await logoFile.readAsBytes();
          if (logoBytes.isNotEmpty) {
            logoB64 = base64Encode(logoBytes);
            final ext = p.extension(logoPath);
            if (ext.isNotEmpty && ext.length <= 6) {
              logoExt = ext;
            }
            await DBHelper.setStringSetting('shop_logo_base64', logoB64);
            await DBHelper.setStringSetting('shop_logo_ext', logoExt);
          }
        }
      }

      await DBHelper.closeDatabase();
      final bytes = await dbFile.readAsBytes();

      final ok = await DriveBackupService().uploadDatabaseBackupFile(bytes);
      if (!ok) {
        return DbBackupResult(
          success: false,
          message: DriveBackupService().lastError ??
              'Google Drive database backup failed.',
        );
      }

      // Also upload standalone business profile JSON (shop name, address, phone, UPI, logo) linked to this Google account.
      if (shopName != null && shopName.trim().isNotEmpty) {
        await DriveBackupService().uploadBusinessProfile(
          <String, dynamic>{
            'shopName': shopName.trim(),
            'shopAddress': (shopAddress ?? '').trim(),
            'ownerPhone': (ownerPhone ?? '').trim(),
            'upiId': upiId.trim(),
            'logoBase64': logoB64,
            'logoExt': logoExt,
          },
          interactive: false,
        );
      }

      final stamp = _displayFmt.format(DateTime.now());
      await DBHelper.setStringSetting(_keyLastCloudBackup, stamp);

      return const DbBackupResult(
        success: true,
        message:
            'Full database (business details, logo, products & bill history) backed up to Google Drive!',
      );
    } catch (e) {
      return DbBackupResult(
        success: false,
        message: 'Cloud backup failed: $e',
      );
    }
  }

  /// Google Drive se `.db` backup download karke restore karta hai (current Google login session & onboarding state preserve karte hue).
  static Future<DbBackupResult> restoreFromGoogleDrive({
    bool interactive = true,
  }) async {
    if (kIsWeb) {
      return const DbBackupResult(
        success: false,
        message: 'Cloud restore is supported on mobile and desktop apps.',
      );
    }

    try {
      // Snapshot current session & onboarding flags before replacing `.db`
      final currentSession = await DBHelper.getSession();
      final legalAccepted =
          await DBHelper.getStringSetting('onboarding_legal_accepted');
      final onboardingDone =
          await DBHelper.getStringSetting('onboarding_completed');

      final bytes = await DriveBackupService().downloadDatabaseBackupFile(
        interactive: interactive,
      );
      if (bytes == null || bytes.isEmpty) {
        return DbBackupResult(
          success: false,
          message: DriveBackupService().lastError ??
              'No database backup found on Google Drive.',
        );
      }

      if (!_isValidSqliteBytes(bytes)) {
        return const DbBackupResult(
          success: false,
          message: 'Downloaded cloud backup file is corrupted.',
        );
      }

      final res = await _replaceDatabaseBytes(bytes);
      if (res.success) {
        // Restore active Google session so user stays logged in seamlessly
        final email = currentSession?['email']?.toString().trim() ??
            DriveBackupService().signedInEmail;
        final displayName =
            currentSession?['display_name']?.toString().trim() ??
                DriveBackupService().signedInDisplayName;
        if (email != null && email.isNotEmpty) {
          await DBHelper.saveSession(email: email, displayName: displayName);
        }
        if (legalAccepted == '1') {
          await DBHelper.setStringSetting('onboarding_legal_accepted', '1');
        }
        if (onboardingDone == '1') {
          await DBHelper.setStringSetting('onboarding_completed', '1');
        }
      }
      return res;
    } catch (e) {
      return DbBackupResult(
        success: false,
        message: 'Cloud restore failed: $e',
      );
    }
  }

  static Future<DbBackupResult> _replaceDatabaseBytes(Uint8List newBytes) async {
    final dbPath = await DBHelper.getDatabaseFilePath();
    final dbFile = File(dbPath);
    final rollbackFile = File('$dbPath.rollback.bak');

    await DBHelper.closeDatabase();

    // Remove WAL/SHM sidecar files if present so SQLite reads cleanly from the restored file.
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final sidecar = File('$dbPath$suffix');
      if (sidecar.existsSync()) {
        await sidecar.delete();
      }
    }

    if (dbFile.existsSync()) {
      await dbFile.copy(rollbackFile.path);
    }

    try {
      await dbFile.writeAsBytes(newBytes, flush: true);
      // Verify database opens and tables are readable.
      await DBHelper.getProducts();
      await DBHelper.getBills();

      if (rollbackFile.existsSync()) {
        await rollbackFile.delete();
      }
      return const DbBackupResult(
        success: true,
        message:
            'Database restored successfully! Products, web image links, bill history, and settings are updated.',
      );
    } catch (e) {
      // Rollback on failure
      await DBHelper.closeDatabase();
      if (rollbackFile.existsSync()) {
        await rollbackFile.copy(dbPath);
        await rollbackFile.delete();
      }
      return DbBackupResult(
        success: false,
        message: 'Restore failed and previous data was safely kept: $e',
      );
    }
  }
}
