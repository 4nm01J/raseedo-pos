// =============================================================================
// SETTINGS HUB SCREEN (`screens/settings_screen.dart`)
// Kya karta hai: Clean 4-section Settings Hub (Business Details, App Settings, Printer Settings, Help & Legal) dikhata hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';

import 'app_settings_screen.dart';
import 'business_details_screen.dart';
import 'help_legal_screen.dart';
import 'printer_settings_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _SettingsSectionCard(
              sectionLabel: 'BUSINESS DETAILS',
              title: 'Business Details',
              subtitle: 'Manage shop name, logo, address, phone & UPI ID',
              icon: Icons.storefront_outlined,
              scheme: scheme,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const BusinessDetailsScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            _SettingsSectionCard(
              sectionLabel: 'APP SETTINGS',
              title: 'App Settings',
              subtitle:
                  'Theme, AMOLED dark mode, dynamic color, layout, inventory & backup',
              icon: Icons.tune_rounded,
              scheme: scheme,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const AppSettingsScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            _SettingsSectionCard(
              sectionLabel: 'PRINTER SETTINGS',
              title: 'Printer Settings',
              subtitle: 'Configure Bluetooth thermal printer, paper size & system print',
              icon: Icons.print_outlined,
              scheme: scheme,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const PrinterSettingsScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            _SettingsSectionCard(
              sectionLabel: 'HELP & LEGAL',
              title: 'Help & Legal',
              subtitle: 'App guide, live walkthrough, terms & privacy policy',
              icon: Icons.help_outline_rounded,
              scheme: scheme,
              onTap: () async {
                final result = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const HelpLegalScreen(),
                  ),
                );
                if (result == 'start_live_tour' && context.mounted) {
                  Navigator.pop(context, 'start_live_tour');
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSectionCard extends StatelessWidget {
  final String sectionLabel;
  final String title;
  final String subtitle;
  final IconData icon;
  final ColorScheme scheme;
  final VoidCallback onTap;

  const _SettingsSectionCard({
    required this.sectionLabel,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.scheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          sectionLabel,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
