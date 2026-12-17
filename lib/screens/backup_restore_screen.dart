// =============================================================================
// DATABASE BACKUP & RESTORE SCREEN (`screens/backup_restore_screen.dart`)
// Kya karta hai: Poore SQLite `.db` file (products, web image links, bill history, aur shop settings) ka Local Storage Backup, Share/Export, Import/Restore, aur Google Drive Cloud Backup/Restore provide karta hai.
// =============================================================================

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/billing_provider.dart';
import '../providers/cloud_restore_provider.dart';
import '../providers/product_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/database_backup_service.dart';

class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  bool _busy = false;
  int _dbSizeBytes = 0;
  String? _lastLocalBackup;
  String? _lastCloudBackup;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final size = await DatabaseBackupService.getDatabaseSizeBytes();
    final localStamp = await DatabaseBackupService.getLastLocalBackupTime();
    final cloudStamp = await DatabaseBackupService.getLastCloudBackupTime();
    if (!mounted) return;
    setState(() {
      _dbSizeBytes = size;
      _lastLocalBackup = localStamp;
      _lastCloudBackup = cloudStamp;
    });
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }

  Future<void> _reloadAllProviders() async {
    if (!mounted) return;
    final productProv = context.read<ProductProvider>();
    final billingProv = context.read<BillingProvider>();
    final shopProv = context.read<ShopSettingsProvider>();
    await Future.wait([
      productProv.loadProducts(),
      billingProv.refreshHistory(),
      shopProv.loadSettings(),
    ]);
    await _loadStats();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.redAccent : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<bool> _confirmRestore(String sourceLabel) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Restore Database?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text(
          'This will replace your current products, web image links, bill history, and shop settings with the backup from $sourceLabel.\n\nContinue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore Now'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _runLocalBackup() async {
    setState(() => _busy = true);
    final res = await DatabaseBackupService.backupToLocalStorage();
    await _loadStats();
    if (!mounted) return;
    setState(() => _busy = false);
    _showSnack(res.message, isError: !res.success);
  }

  Future<void> _runExportShare() async {
    setState(() => _busy = true);
    final res = await DatabaseBackupService.exportAndShareDatabase();
    await _loadStats();
    if (!mounted) return;
    setState(() => _busy = false);
    _showSnack(res.message, isError: !res.success);
  }

  Future<void> _runLocalImport() async {
    try {
      await DatabaseBackupService.requestLocalStoragePermission();
      final picked = await FilePicker.pickFiles(
        type: FileType.any,
      );
      if (picked.isEmpty) return;
      final path = picked.first.path;
      if (path == null || path.isEmpty) {
        _showSnack('Could not read selected file path.', isError: true);
        return;
      }

      if (!mounted) return;
      final ok = await _confirmRestore('Local File');
      if (!ok || !mounted) return;

      setState(() => _busy = true);
      final res = await DatabaseBackupService.importDatabaseFromFile(path);
      if (res.success) {
        await _reloadAllProviders();
      }
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack(res.message, isError: !res.success);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _showSnack('Import error: $e', isError: true);
      }
    }
  }

  Future<void> _runCloudBackup() async {
    setState(() => _busy = true);
    final res = await DatabaseBackupService.backupToGoogleDrive();
    await _loadStats();
    if (!mounted) return;
    setState(() => _busy = false);
    _showSnack(res.message, isError: !res.success);
  }

  Future<void> _runCloudRestore() async {
    final ok = await _confirmRestore('Google Drive');
    if (!ok || !mounted) return;

    context.read<CloudRestoreProvider>().startBackgroundRestore(
          shopSettings: context.read<ShopSettingsProvider>(),
          productProvider: context.read<ProductProvider>(),
          billingProvider: context.read<BillingProvider>(),
        );
    _showSnack(
      'Restoring backup (business details, logo, products & bills) in background...',
    );
  }

  @override
  Widget build(BuildContext context) {
    final productsCount = context.watch<ProductProvider>().products.length;
    final billsCount = context.watch<BillingProvider>().billHistory.length;
    final cloudRestore = context.watch<CloudRestoreProvider>();
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Database Backup & Restore'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // 1. Database Summary Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0A1428)
                    : const Color(0xFF071124),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF1E3A5F)
                      : const Color(0xFF0F2942),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.storage_rounded,
                        color: Color(0xFF60A5FA),
                        size: 22,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Complete SQLite Database (.db)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Includes business details (shop name, address, phone & logo), products, web image links, complete bill history, and UPI ID.',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _statPill('Products', '$productsCount'),
                      const SizedBox(width: 8),
                      _statPill('Bills', '$billsCount'),
                      const SizedBox(width: 8),
                      _statPill('DB Size', _formatBytes(_dbSizeBytes)),
                    ],
                  ),
                ],
              ),
            ),
            if (_busy || cloudRestore.isRestoring) ...[
              const SizedBox(height: 12),
              if (cloudRestore.isRestoring &&
                  cloudRestore.statusMessage.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    cloudRestore.statusMessage,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 20),

            // 2. Local Storage Backup & Import/Export
            Text(
              'LOCAL STORAGE (.db IMPORT / EXPORT)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.save_alt_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Backup to Local Storage',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _lastLocalBackup != null
                          ? 'Last local backup: $_lastLocalBackup'
                          : 'Requests storage permission & saves .db to Downloads/Raseedo_Backups',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_busy,
                    onTap: _runLocalBackup,
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.share_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Export / Share .db File',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Send your .db backup via WhatsApp, Email, or Files',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_busy,
                    onTap: _runExportShare,
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.upload_file_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Import / Restore .db File',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Pick a saved .db backup file from your phone to restore',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_busy,
                    onTap: _runLocalImport,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 3. Google Drive Cloud Backup
            Text(
              'CLOUD BACKUP (GOOGLE DRIVE)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.cloud_upload_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Backup Database to Google Drive',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _lastCloudBackup != null
                          ? 'Last cloud backup: $_lastCloudBackup'
                          : 'Upload full .db file to your Google Drive account',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_busy,
                    onTap: _runCloudBackup,
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.cloud_download_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Restore Database from Google Drive',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Download & restore your latest cloud .db backup',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    enabled: !_busy,
                    onTap: _runCloudRestore,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statPill(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF101C33),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF1E3A5F)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
