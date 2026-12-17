// =============================================================================
// HELP & LEGAL SCREEN (`screens/help_legal_screen.dart`)
// Kya karta hai: App Guide & Walkthrough, Terms & Conditions, aur Privacy Policy ko ek dedicated section me present karta hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';

import 'app_guide_screen.dart';
import 'legal_screens.dart';

class HelpLegalScreen extends StatelessWidget {
  const HelpLegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Help & Legal'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(
              'GUIDES & SUPPORT',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: Icon(
                  Icons.play_circle_outline_rounded,
                  color: scheme.primary,
                ),
                title: const Text(
                  'App Guide & Walkthrough',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Replay animated guide & live button-by-button tour',
                  style: TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  final result = await Navigator.push<AppGuideResult>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AppGuideScreen(),
                    ),
                  );
                  if (result == AppGuideResult.startLiveTour &&
                      context.mounted) {
                    Navigator.pop(context, 'start_live_tour');
                  }
                },
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'LEGAL DOCUMENTS',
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
                      Icons.description_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Terms & Conditions',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'App usage rules, data transparency & responsibility',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const TermsAndConditionsScreen(),
                        ),
                      );
                    },
                  ),
                  Divider(
                    height: 1,
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.privacy_tip_outlined,
                      color: scheme.primary,
                    ),
                    title: const Text(
                      'Privacy Policy',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'How your local data, Drive backup & permissions work',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const PrivacyPolicyScreen(),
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
}
