// =============================================================================
// CLOUD RESTORE PROVIDER (`providers/cloud_restore_provider.dart`)
// Kya karta hai: Google Drive se backup restore (database, business details, shop logo, aur bills) ko background me non-blocking tarike se chalata hai aur login ke baad "Cloud Backup Found" popup dikhata hai.
// =============================================================================

import 'dart:async';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/database_backup_service.dart';
import '../services/drive_backup_service.dart';
import 'billing_provider.dart';
import 'product_provider.dart';
import 'shop_settings_provider.dart';

class CloudRestoreProvider extends ChangeNotifier {
  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy, hh:mm a');

  bool _isRestoring = false;
  String _statusMessage = '';
  bool? _lastRestoreSuccess;
  String? _lastRestoreMessage;
  int _completionNonce = 0;

  bool get isRestoring => _isRestoring;
  String get statusMessage => _statusMessage;
  bool? get lastRestoreSuccess => _lastRestoreSuccess;
  String? get lastRestoreMessage => _lastRestoreMessage;
  int get completionNonce => _completionNonce;

  /// Login ke baad agar Google Drive par backup mile toh user ko Restore popup dikhata hai.
  /// Returns `true` agar user ne "Restore" dabaya, `false` ya `null` agar skip kiya.
  static Future<bool> showBackupFoundDialog(
    BuildContext context,
    CloudBackupInfo info,
  ) async {
    final scheme = Theme.of(context).colorScheme;
    final items = <String>[];
    if (info.hasBusinessProfile || info.hasDatabaseBackup) {
      items.add('Business Details (Shop Name, Address, Phone & Logo)');
    }
    if (info.hasDatabaseBackup) {
      items.add('Products, Web Images & Full Bill History');
    } else if (info.hasBillsJsonBackup) {
      items.add('Saved Bill History');
    }

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        icon: Icon(
          Icons.cloud_download_rounded,
          color: scheme.primary,
          size: 40,
        ),
        title: const Text(
          'Cloud Backup Found',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              info.accountEmail != null && info.accountEmail!.isNotEmpty
                  ? 'A Google Drive backup linked to ${info.accountEmail} is available.'
                  : 'A Google Drive backup linked to your account is available.',
              style: const TextStyle(fontSize: 13.5, height: 1.4),
            ),
            if (info.lastModified != null) ...[
              const SizedBox(height: 8),
              Text(
                'Last backup: ${_dateFmt.format(info.lastModified!)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ],
            if (items.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item,
                          style: const TextStyle(fontSize: 12.5, height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Text(
              'Restore runs in the background so you can continue using the app immediately.',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not Now'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.restore_rounded, size: 18),
            label: const Text('Restore'),
          ),
        ],
      ),
    );

    return result == true;
  }

  /// Turant non-blocking background restore start karta hai (popup band hote hi background me shift ho jata hai).
  void startBackgroundRestore({
    required ShopSettingsProvider shopSettings,
    required ProductProvider productProvider,
    required BillingProvider billingProvider,
    CloudBackupInfo? backupInfo,
  }) {
    if (_isRestoring) return;

    _isRestoring = true;
    _statusMessage = 'Restoring backup in background...';
    _lastRestoreSuccess = null;
    _lastRestoreMessage = null;
    notifyListeners();

    unawaited(
      _performBackgroundRestore(
        shopSettings: shopSettings,
        productProvider: productProvider,
        billingProvider: billingProvider,
        initialInfo: backupInfo,
      ),
    );
  }

  Future<void> _performBackgroundRestore({
    required ShopSettingsProvider shopSettings,
    required ProductProvider productProvider,
    required BillingProvider billingProvider,
    CloudBackupInfo? initialInfo,
  }) async {
    bool restoredAnything = false;
    final restoredParts = <String>[];
    String? errorMessage;

    try {
      final driveService = DriveBackupService();
      final info = initialInfo ??
          await driveService.checkCloudBackupInfo(interactive: false);

      if (!info.hasAnyBackup) {
        _finish(
          success: false,
          message: 'No cloud backup found on Google Drive for this account.',
        );
        return;
      }

      // 1. Restore full SQLite database backup if available
      if (info.hasDatabaseBackup) {
        _statusMessage = 'Downloading database from Google Drive...';
        notifyListeners();

        final dbRes = await DatabaseBackupService.restoreFromGoogleDrive(
          interactive: false,
        );
        if (dbRes.success) {
          restoredAnything = true;
          restoredParts.add('database & bills');
        } else {
          errorMessage = dbRes.message;
        }
      } else if (info.hasBillsJsonBackup) {
        // Fallback: restore bills from JSON backup
        _statusMessage = 'Restoring bills from Google Drive...';
        notifyListeners();

        final billsOk =
            await billingProvider.restoreFromDrive(interactive: false);
        if (billsOk) {
          restoredAnything = true;
          restoredParts.add('bill history');
        }
      }

      // 2. Restore latest business details + shop logo from cloud profile JSON
      if (info.hasBusinessProfile) {
        _statusMessage = 'Restoring business details & shop logo...';
        notifyListeners();

        final profile =
            await driveService.downloadBusinessProfile(interactive: false);
        if (profile != null) {
          final profileOk =
              await shopSettings.applyRestoredBusinessProfile(profile);
          if (profileOk) {
            restoredAnything = true;
            restoredParts.add('business details & logo');
          }
        }
      }

      // 3. Reload all providers so Home, Products, History & Settings update live
      _statusMessage = 'Refreshing app data...';
      notifyListeners();

      await Future.wait([
        shopSettings.loadSettings(),
        productProvider.loadProducts(),
        billingProvider.refreshHistory(),
      ]);

      if (restoredAnything) {
        _finish(
          success: true,
          message:
              'Cloud backup restored (${restoredParts.join(' + ')})!',
        );
      } else {
        _finish(
          success: false,
          message: errorMessage ?? 'Could not restore backup from Google Drive.',
        );
      }
    } catch (e) {
      debugPrint('BACKGROUND CLOUD RESTORE ERROR: $e');
      _finish(
        success: false,
        message: 'Background restore failed: $e',
      );
    }
  }

  void _finish({required bool success, required String message}) {
    _isRestoring = false;
    _statusMessage = '';
    _lastRestoreSuccess = success;
    _lastRestoreMessage = message;
    _completionNonce++;
    notifyListeners();
  }
}
