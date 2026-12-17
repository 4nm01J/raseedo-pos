// =============================================================================
// FIRST-LAUNCH ONBOARDING & LEGAL CONSENT (`screens/onboarding_screen.dart`)
// Kya karta hai:
// 1. Pehli baar app open hone par non-dismissible Legal Consent popup dikhata hai jisme full Terms & Conditions + Privacy Policy scroll karke neeche "I agree" checkbox tick karne par hi aage badh sakte hain.
// 2. Uske baad Welcome screen dikhata hai jisme optional User Name field, "Continue with Google" button, aur "Skip" button (cloud backup warning ke saath) hota hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/billing_provider.dart';
import '../providers/cloud_restore_provider.dart';
import '../providers/product_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/db_helper.dart';
import '../services/drive_backup_service.dart';
import 'home_screen.dart';
import 'legal_screens.dart';

class OnboardingScreen extends StatefulWidget {
  final bool requireLegalConsent;

  const OnboardingScreen({
    super.key,
    required this.requireLegalConsent,
  });

  static const String keyLegalAccepted = 'onboarding_legal_accepted';
  static const String keyOnboardingDone = 'onboarding_completed';
  static const String keyUserName = 'onboarding_user_name';

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _nameController = TextEditingController();
  bool _signingIn = false;
  bool _legalAccepted = false;

  @override
  void initState() {
    super.initState();
    _legalAccepted = !widget.requireLegalConsent;
    if (widget.requireLegalConsent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showLegalConsentPopup();
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _showLegalConsentPopup() async {
    final shopName = context.read<ShopSettingsProvider>().shopName;
    final termsSections = buildTermsAndConditionsSections(shopName);

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        bool agreed = false;
        return PopScope(
          canPop: false,
          child: StatefulBuilder(
            builder: (ctx, setDialogState) {
              final scheme = Theme.of(ctx).colorScheme;
              return Dialog(
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Popup Header
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(22),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.gavel_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Terms & Privacy Policy',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Please scroll down to read and accept to continue',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Scrollable Terms + Privacy Policy + Bottom Checkbox & Continue Button
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _legalBannerTitle(
                                'TERMS & CONDITIONS',
                                Icons.description_outlined,
                                scheme,
                              ),
                              const SizedBox(height: 10),
                              for (final sec in termsSections) ...[
                                Text(
                                  sec.heading,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  sec.body,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.45,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              const Divider(height: 24),
                              _legalBannerTitle(
                                'PRIVACY POLICY',
                                Icons.privacy_tip_outlined,
                                scheme,
                              ),
                              const SizedBox(height: 10),
                              for (final sec in kPrivacyPolicySections) ...[
                                Text(
                                  sec.heading,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  sec.body,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.45,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              const Divider(height: 20),

                              // Checkbox placed at the bottom of the scroll content
                              Container(
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest
                                      .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: agreed
                                        ? scheme.primary
                                        : scheme.outline
                                            .withValues(alpha: 0.3),
                                  ),
                                ),
                                child: CheckboxListTile(
                                  value: agreed,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  title: const Text(
                                    'I agree to the Terms & Conditions and Privacy Policy',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onChanged: (v) {
                                    setDialogState(() => agreed = v ?? false);
                                  },
                                ),
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: agreed
                                      ? () => Navigator.of(ctx).pop(true)
                                      : null,
                                  icon: const Icon(
                                    Icons.check_circle_outline_rounded,
                                    size: 20,
                                  ),
                                  label: const Text('Agree & Continue'),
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
            },
          ),
        );
      },
    );

    if (accepted == true && mounted) {
      await DBHelper.setStringSetting(OnboardingScreen.keyLegalAccepted, '1');
      if (mounted) {
        setState(() => _legalAccepted = true);
      }
    }
  }

  Widget _legalBannerTitle(String title, IconData icon, ColorScheme scheme) {
    return Row(
      children: [
        Icon(icon, size: 17, color: scheme.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            color: scheme.primary,
          ),
        ),
      ],
    );
  }

  Future<void> _saveOptionalName() async {
    final trimmed = _nameController.text.trim();
    if (trimmed.isNotEmpty) {
      await DBHelper.setStringSetting(OnboardingScreen.keyUserName, trimmed);
    }
  }

  Future<void> _finishToHome() async {
    await _saveOptionalName();
    await DBHelper.setStringSetting(OnboardingScreen.keyOnboardingDone, '1');
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Future<void> _handleGoogleSignIn() async {
    if (_signingIn) return;
    setState(() => _signingIn = true);
    final auth = context.read<AuthProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ok = await auth.signInWithGoogle();
      if (!mounted) return;
      if (ok) {
        // Check if a cloud backup exists on Google Drive for this account
        final backupInfo = await DriveBackupService().checkCloudBackupInfo(
          interactive: false,
        );
        if (!mounted) return;

        if (backupInfo.hasAnyBackup) {
          final shouldRestore = await CloudRestoreProvider.showBackupFoundDialog(
            context,
            backupInfo,
          );
          if (!mounted) return;
          if (shouldRestore) {
            // Shift restore immediately to the background and proceed to HomeScreen
            context.read<CloudRestoreProvider>().startBackgroundRestore(
                  shopSettings: context.read<ShopSettingsProvider>(),
                  productProvider: context.read<ProductProvider>(),
                  billingProvider: context.read<BillingProvider>(),
                  backupInfo: backupInfo,
                );
          }
        }
        await _finishToHome();
      } else {
        setState(() => _signingIn = false);
        final err = auth.errorMessage;
        if (err != null && err.isNotEmpty) {
          messenger.showSnackBar(
            SnackBar(content: Text(err), behavior: SnackBarBehavior.floating),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _signingIn = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text('Google Sign-In failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleSkipTap() async {
    final shouldSkip = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          icon: const Icon(
            Icons.cloud_off_rounded,
            color: Colors.amber,
            size: 40,
          ),
          title: const Text(
            'Skip Google Sign-In?',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: const Text(
            'Without signing in with Google, Cloud Backup of your bills and database will not work.\n\n'
            'If your phone is lost, damaged, or the app is uninstalled, your bill history cannot be recovered from Google Drive.',
            style: TextStyle(fontSize: 13.5, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Skip Anyway'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Sign In with Google'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (shouldSkip == true) {
      await _finishToHome();
    } else if (shouldSkip == false) {
      await _handleGoogleSignIn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Opacity(
                opacity: _legalAccepted ? 1.0 : 0.25,
                child: AbsorbPointer(
                  absorbing: !_legalAccepted,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Brand Logo
                      Center(
                        child: Container(
                          width: 92,
                          height: 92,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: 0.18),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Image.asset(
                              'assets/logo.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Welcome Heading
                      Text(
                        'Welcome to Raseedo',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: scheme.onSurface,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Fast offline POS billing, thermal printing & safe Google Drive cloud backup for your shop.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 28),

                      // Optional User Name Input
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.person_outline_rounded,
                                    size: 18,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Your Name',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    'Optional',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _nameController,
                                textCapitalization: TextCapitalization.words,
                                decoration: const InputDecoration(
                                  hintText: 'Enter your name (you can skip this)',
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Continue with Google Primary Button
                      FilledButton.icon(
                        onPressed: _signingIn ? null : _handleGoogleSignIn,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        icon: _signingIn
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.login_rounded, size: 20),
                        label: Text(
                          _signingIn
                              ? 'Signing in with Google...'
                              : 'Continue with Google',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Cloud backup benefit note
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.cloud_done_outlined,
                            size: 15,
                            color: isDark
                                ? Colors.greenAccent.shade200
                                : Colors.green.shade700,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Recommended for automatic Google Drive bill backups',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Skip Button
                      OutlinedButton(
                        onPressed: _signingIn ? null : _handleSkipTap,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        child: const Text('Skip for now'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
