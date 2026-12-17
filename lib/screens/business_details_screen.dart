// =============================================================================
// BUSINESS DETAILS SCREEN (`screens/business_details_screen.dart`)
// Kya karta hai: Shop Logo upload/edit, Shop Name, Shop Address, Owner Phone Number, aur UPI ID customize karne ka dedicated form page hai. First-time launch par mandatory setup mode me khulta hai.
// =============================================================================

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../providers/shop_settings_provider.dart';
import '../services/db_helper.dart';

class BusinessDetailsScreen extends StatefulWidget {
  final bool isFirstTimeSetup;

  const BusinessDetailsScreen({
    super.key,
    this.isFirstTimeSetup = false,
  });

  @override
  State<BusinessDetailsScreen> createState() => _BusinessDetailsScreenState();
}

class _BusinessDetailsScreenState extends State<BusinessDetailsScreen> {
  final _formKey = GlobalKey<FormState>();
  final ImagePicker _picker = ImagePicker();

  late final TextEditingController _nameController;
  late final TextEditingController _addressController;
  late final TextEditingController _phoneController;
  late final TextEditingController _upiController;

  bool _isSaving = false;
  bool _isPickingLogo = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<ShopSettingsProvider>();
    _nameController = TextEditingController(
      text: widget.isFirstTimeSetup ? '' : settings.shopName,
    );
    _addressController = TextEditingController(
      text: widget.isFirstTimeSetup ? '' : settings.shopAddress,
    );
    _phoneController = TextEditingController(
      text: widget.isFirstTimeSetup ? '' : settings.ownerPhone,
    );
    _upiController = TextEditingController(
      text: widget.isFirstTimeSetup ? '' : settings.upiId,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _upiController.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    if (kIsWeb) {
      _showSnack('Logo upload is supported on mobile and desktop apps.');
      return;
    }

    setState(() => _isPickingLogo = true);
    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;

      final ok = await context
          .read<ShopSettingsProvider>()
          .updateLogoFromFile(picked.path);

      if (!mounted) return;
      _showSnack(
        ok ? 'Shop logo updated!' : 'Could not save the selected logo.',
      );
    } catch (e) {
      if (mounted) {
        _showSnack('Failed to pick image: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingLogo = false);
      }
    }
  }

  Future<void> _removeLogo() async {
    await context.read<ShopSettingsProvider>().resetLogo();
    if (!mounted) return;
    _showSnack('Shop logo removed');
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveDetails() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      await context.read<ShopSettingsProvider>().saveSettings(
            shopName: _nameController.text,
            shopAddress: _addressController.text,
            ownerPhone: _phoneController.text,
            upiId: _upiController.text,
          );
      await DBHelper.setStringSetting('business_setup_completed', '1');
      if (!mounted) return;
      _showSnack('Business details saved successfully!');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        _showSnack('Failed to save details: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<ShopSettingsProvider>();
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      canPop: !widget.isFirstTimeSetup,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.isFirstTimeSetup,
          title: Text(
            widget.isFirstTimeSetup
                ? 'Set Up Your Business'
                : 'Business Details',
          ),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                if (widget.isFirstTimeSetup) ...[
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
                    child: const Row(
                      children: [
                        Icon(
                          Icons.storefront_rounded,
                          color: Color(0xFF60A5FA),
                          size: 28,
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Welcome! Enter Your Shop Details',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'These details appear on your invoices, thermal receipts, and UPI QR codes. You can edit them anytime in Settings.',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // 1. Shop Logo Upload / Edit Section (inside Business Details)
                Text(
                  'SHOP LOGO (FOR INVOICES & PDFS)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: settings.hasCustomLogo
                                ? Colors.white
                                : scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: scheme.outline.withValues(alpha: 0.2),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: settings.hasCustomLogo
                                ? Image.file(
                                    File(settings.logoPath!),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.storefront_outlined,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  )
                                : Icon(
                                    Icons.add_photo_alternate_outlined,
                                    color: scheme.onSurfaceVariant,
                                    size: 26,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                settings.hasCustomLogo
                                    ? 'Custom Shop Logo'
                                    : 'No Shop Logo Uploaded',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                settings.hasCustomLogo
                                    ? 'Shown on generated PDF invoices'
                                    : 'Hidden on PDF bills until you upload a logo',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: _isPickingLogo ? null : _pickLogo,
                              icon: _isPickingLogo
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.photo_library_outlined,
                                      size: 17,
                                    ),
                              label: Text(
                                settings.hasCustomLogo ? 'Change' : 'Upload',
                              ),
                            ),
                            if (settings.hasCustomLogo)
                              TextButton(
                                onPressed: _removeLogo,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: Colors.redAccent,
                                ),
                                child: const Text(
                                  'Remove',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // 2. Business Details Form
                Text(
                  'SHOP INFORMATION',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Shop name is required';
                            }
                            return null;
                          },
                          decoration: const InputDecoration(
                            labelText: 'Shop Name *',
                            hintText: 'Enter your shop / business name',
                            prefixIcon: Icon(Icons.storefront_outlined),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _addressController,
                          textCapitalization: TextCapitalization.sentences,
                          maxLines: 2,
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Shop address is required';
                            }
                            return null;
                          },
                          decoration: const InputDecoration(
                            labelText: 'Shop Address *',
                            hintText: 'Enter full shop address',
                            prefixIcon: Icon(Icons.location_on_outlined),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Owner phone number is required';
                            }
                            return null;
                          },
                          decoration: const InputDecoration(
                            labelText: 'Owner Phone Number *',
                            hintText: 'e.g. +91-98765-43210',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _upiController,
                          keyboardType: TextInputType.emailAddress,
                          validator: (val) {
                            final v = val?.trim() ?? '';
                            if (v.isNotEmpty && !v.contains('@')) {
                              return 'Enter a valid UPI ID (e.g. name@upi)';
                            }
                            return null;
                          },
                          decoration: InputDecoration(
                            labelText: 'UPI ID (Optional)',
                            hintText: 'e.g. shopname@ybl or 9876543210@paytm',
                            helperText:
                                'If added, a dynamic bill-amount UPI QR prints on invoices & receipts',
                            helperMaxLines: 2,
                            helperStyle: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                            prefixIcon: const Icon(Icons.qr_code_2_rounded),
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _isSaving ? null : _saveDetails,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  widget.isFirstTimeSetup
                                      ? Icons.arrow_forward_rounded
                                      : Icons.save_rounded,
                                ),
                          label: Text(
                            _isSaving
                                ? 'Saving...'
                                : (widget.isFirstTimeSetup
                                    ? 'Save & Continue'
                                    : 'Save Business Details'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
