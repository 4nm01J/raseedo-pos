// =============================================================================
// APP SETTINGS SCREEN (`screens/app_settings_screen.dart`)
// Kya karta hai: Appearance (Dark Mode, AMOLED Dark Mode, Dynamic Color), POS & Catalog toggles, Deletion of Older Paid Bills, aur Data & Cloud Backup settings manage karta hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/billing_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../providers/theme_provider.dart';
import 'backup_restore_screen.dart';

class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<ShopSettingsProvider>();
    final themeProvider = context.watch<ThemeProvider>();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('App Settings'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // 1. Appearance (Dark Mode, AMOLED Dark Mode, Dynamic Color)
            _sectionHeader('APPEARANCE & THEME', scheme),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      themeProvider.isDarkMode
                          ? Icons.dark_mode_rounded
                          : Icons.light_mode_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Dark Mode',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      themeProvider.isDarkMode
                          ? 'Dark theme is active'
                          : 'Switch to dark theme',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Switch(
                      value: themeProvider.isDarkMode,
                      onChanged: (v) => themeProvider.setDarkMode(v),
                    ),
                    onTap: () => themeProvider.toggleTheme(),
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.contrast_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'AMOLED Dark Mode',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      themeProvider.isAmoledDark
                          ? 'Pure #000000 true black surfaces enabled'
                          : 'Use pure black background to save OLED battery',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Switch(
                      value: themeProvider.isAmoledDark,
                      onChanged: (v) => themeProvider.setAmoledDark(v),
                    ),
                    onTap: () =>
                        themeProvider.setAmoledDark(!themeProvider.isAmoledDark),
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.palette_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Dynamic Color',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      themeProvider.useDynamicColor
                          ? 'Matching device wallpaper accent colors (Material You)'
                          : 'Adapt app colors to your device wallpaper on Android 12+',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Switch(
                      value: themeProvider.useDynamicColor,
                      onChanged: (v) => themeProvider.setDynamicColor(v),
                    ),
                    onTap: () => themeProvider
                        .setDynamicColor(!themeProvider.useDynamicColor),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 2. POS Layout & Catalog Behavior
            _sectionHeader('LAYOUT & INVENTORY', scheme),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.view_sidebar_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Split View UI on Mobile',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      settings.splitViewOnMobile
                          ? 'Side-by-side catalog & live bill enabled'
                          : 'Standard mobile layout active',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Switch(
                      value: settings.splitViewOnMobile,
                      onChanged: (v) => settings.setSplitViewOnMobile(v),
                    ),
                    onTap: () => settings
                        .setSplitViewOnMobile(!settings.splitViewOnMobile),
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.inventory_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Inventory Management',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      settings.inventoryManagementEnabled
                          ? 'Stock quantity tracked & 0-stock items blocked'
                          : 'Disabled — no stock fields on Products page',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Switch(
                      value: settings.inventoryManagementEnabled,
                      onChanged: (v) =>
                          settings.setInventoryManagementEnabled(v),
                    ),
                    onTap: () => settings.setInventoryManagementEnabled(
                      !settings.inventoryManagementEnabled,
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.image_search_rounded,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Auto Web Image Search',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      settings.autoWebImageSearch
                          ? 'Automatically fetch product images from web on add'
                          : 'Disabled — add custom image or keep icon only',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Switch(
                      value: settings.autoWebImageSearch,
                      onChanged: (v) => settings.setAutoWebImageSearch(v),
                    ),
                    onTap: () => settings
                        .setAutoWebImageSearch(!settings.autoWebImageSearch),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 3. Deletion of Older Paid Bills
            _sectionHeader('DELETION OF OLDER BILLS', scheme),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.auto_delete_outlined,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Auto-Delete Older Paid Bills',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Automatically delete bills whose payment is received after the selected period. Pending bills are never deleted.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final opt in const [
                          (days: 0, label: 'Off'),
                          (days: 15, label: '15 Days'),
                          (days: 30, label: '1 Month'),
                          (days: 60, label: '2 Months'),
                          (days: 90, label: '3 Months'),
                        ])
                          ChoiceChip(
                            label: Text(opt.label),
                            selected:
                                settings.autoDeletePaidBillsDays == opt.days,
                            showCheckmark: false,
                            selectedColor: scheme.primary,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: settings.autoDeletePaidBillsDays ==
                                      opt.days
                                  ? scheme.onPrimary
                                  : scheme.onSurface,
                            ),
                            onSelected: (_) async {
                              final billing = context.read<BillingProvider>();
                              await settings
                                  .setAutoDeletePaidBillsDays(opt.days);
                              if (!mounted) return;
                              if (opt.days > 0) {
                                final removed =
                                    await billing.purgeExpiredPaidBills(
                                  overrideDays: opt.days,
                                );
                                if (!mounted) return;
                                _showSnack(
                                  removed > 0
                                      ? 'Auto-delete set to ${opt.label}. Removed $removed older paid bill(s).'
                                      : 'Auto-delete older paid bills set to ${opt.label}.',
                                );
                              } else {
                                _showSnack(
                                  'Auto-deletion of older bills turned Off.',
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // 4. Data & Selective Cloud Backup
            _sectionHeader('DATA & CLOUD BACKUP', scheme),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.cloud_sync_outlined,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Cloud Backup Mode (Google Drive)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Backup Only Pending Bills'),
                              selected: !settings.backupAllBillsMode,
                              showCheckmark: false,
                              selectedColor: scheme.primary,
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: !settings.backupAllBillsMode
                                    ? scheme.onPrimary
                                    : scheme.onSurface,
                              ),
                              onSelected: (_) async {
                                await settings
                                    .setCloudBackupMode('pending_only');
                                _showSnack(
                                  'Cloud backup set to Pending Bills only.',
                                );
                              },
                            ),
                            ChoiceChip(
                              label: const Text('Backup All Bills'),
                              selected: settings.backupAllBillsMode,
                              showCheckmark: false,
                              selectedColor: scheme.primary,
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: settings.backupAllBillsMode
                                    ? scheme.onPrimary
                                    : scheme.onSurface,
                              ),
                              onSelected: (_) async {
                                await settings.setCloudBackupMode('all_bills');
                                _showSnack('Cloud backup set to All Bills.');
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.backup_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Database Backup & Restore',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Local .db import/export & Google Drive cloud backup',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const BackupRestoreScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, ColorScheme scheme) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.1,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
