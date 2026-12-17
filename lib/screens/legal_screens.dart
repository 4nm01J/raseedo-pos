// =============================================================================
// LEGAL SCREENS (`screens/legal_screens.dart`)
// Kya karta hai: Settings -> Help & Legal aur first-launch consent popup ke liye Terms & Conditions aur Privacy Policy render karta hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/shop_settings_provider.dart';

class LegalSectionData {
  final String heading;
  final String body;

  const LegalSectionData({
    required this.heading,
    required this.body,
  });
}

const String kDataCollectionDetailsBody =
    'To run your shop billing smoothly, the App collects and stores only the information you enter or choose to connect:\n\n'
    '• Shop Name, Address, Owner Phone Number & Custom Logo: Collected to personalize your A4 invoice PDFs, thermal printed receipts, and business details.\n'
    '• UPI ID (Optional): Collected strictly to generate dynamic bill-amount UPI QR codes on your thermal receipts and A4 invoices so customers can scan and pay you directly.\n'
    '• Products, Prices, Categories, Units, Stock & Optional Image Links: Collected to build your POS product catalog and speed up billing. If Auto Web Image Search is turned ON, only the product name is sent to public search endpoints to fetch a product thumbnail.\n'
    '• Bill History, Items Sold, Payment Mode, Customer Names & Pending Phone Numbers: Collected to generate receipts, track Revenue vs. Pending dues, send WhatsApp payment reminders, power your Sales Dashboard analytics, and allow editing/reprinting past bills.\n'
    '• Google Account Email & Name (Optional): Collected only if you sign in with Google, used exclusively to sync your invoice PDFs and full `.db` backups to your own personal Google Drive.\n'
    '• Bluetooth Printer Name & MAC Address (Optional): Stored locally so the App can reconnect to your thermal printer automatically without pairing every time.';

List<LegalSectionData> buildTermsAndConditionsSections(String shopName) {
  return const [
    LegalSectionData(
      heading: '1. Local Storage, App Uninstallation & User Responsibility',
      body:
          'All your added products, web image links, bill history, revenue records, and business settings are stored locally inside your phone\'s private SQLite database (`products.db`).\n\n'
          'IMPORTANT: If you uninstall or delete the App, clear the App\'s storage/data, or reset/lose your phone without first creating a Local `.db` Backup or Google Drive Cloud Backup (from Settings -> App Settings -> Database Backup & Restore), your entire bill history, added products, and settings will be permanently erased. Any such data loss resulting from deleting/uninstalling the App without a backup is solely the user\'s mistake and responsibility; the developer cannot recover deleted local data.',
    ),
    LegalSectionData(
      heading: '2. Auto-Deletion of Older Paid Bills',
      body:
          'If you enable "Deletion of Older Bills" in Settings (15 Days, 1 Month, 2 Months, or 3 Months), older bills whose payment has been received are automatically removed after the chosen period to keep storage clean. You can turn this setting "Off" anytime to keep all bills indefinitely.',
    ),
    LegalSectionData(
      heading: '3. Billing & UPI Accuracy',
      body:
          'You are solely responsible for verifying product prices, quantities, customer names, and your UPI ID before printing receipts or accepting payments. Always test your UPI QR code after saving your UPI ID in Business Details.',
    ),
    LegalSectionData(
      heading: '4. Limitation of Liability',
      body:
          'The App is provided "as is" without warranties of any kind. The developers are not liable for any business loss, billing mistakes, printer hardware issues, third-party service outages, or data loss caused by app deletion or lack of backups.',
    ),
  ];
}

const List<LegalSectionData> kPrivacyPolicySections = [
  LegalSectionData(
    heading: '1. Offline-First Storage',
    body:
        'Your business data—including product catalog, web image links, bill history, customer names, shop name, address, phone number, UPI ID, and custom logo—is stored locally on your device in a private SQLite database. We do not collect, sell, or share your business data on any external developer servers.',
  ),
  LegalSectionData(
    heading: '2. What Data the App Collects, Why & Where It Is Used',
    body: kDataCollectionDetailsBody,
  ),
  LegalSectionData(
    heading: '3. Optional Google Sign-In & Drive Backup',
    body:
        'If you choose to sign in with Google, your Google account email and display name are cached locally to keep you signed in. Google Drive permissions are used exclusively to upload and restore your own invoice PDFs and `.db` database backups inside your personal Google Drive folder.',
  ),
  LegalSectionData(
    heading: '4. Device Permissions',
    body:
        '• Bluetooth (Scan & Connect): Used only to discover and print receipts on your paired thermal printer.\n'
        '• Contacts (Read): Used only when you tap "Select from Contacts" on a pending bill to auto-fill a customer\'s phone number.\n'
        '• Photos / Media Gallery: Used only when you manually select a custom shop logo or product photo.\n'
        '• Storage Permission: Used only when you export or import local `.db` database backups.\n'
        '• Internet Access: Used only for optional Google Drive backup and optional web product image search.',
  ),
  LegalSectionData(
    heading: '5. Optional Web Product Image Search',
    body:
        'When Auto Web Image Search is switched ON in Settings, only the product name you enter is sent to public image search endpoints to retrieve a product thumbnail. No customer, billing, or personal information is transmitted. You can disable this switch anytime in Settings.',
  ),
  LegalSectionData(
    heading: '6. Data Control & Deletion',
    body:
        'You have full control over your data. You can export/import backups, configure auto-deletion of older bills, clear bill history, sign out of Google, or uninstall the App to permanently remove all local data from your device.',
  ),
];

class TermsAndConditionsScreen extends StatelessWidget {
  const TermsAndConditionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final shopName = context.watch<ShopSettingsProvider>().shopName;

    return _LegalDocumentScaffold(
      title: 'Terms & Conditions',
      icon: Icons.description_outlined,
      subtitle: 'Last updated: December 2026',
      sections: buildTermsAndConditionsSections(shopName),
    );
  }
}

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _LegalDocumentScaffold(
      title: 'Privacy Policy',
      icon: Icons.privacy_tip_outlined,
      subtitle: 'Last updated: December 2026',
      sections: kPrivacyPolicySections,
    );
  }
}

class _LegalDocumentScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<LegalSectionData> sections;

  const _LegalDocumentScaffold({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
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
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: const Color(0xFF60A5FA), size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final section in sections)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.heading,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        section.body,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
