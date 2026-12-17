// =============================================================================
// CUSTOMER PROFILE SCREEN (`screens/customer_profile_screen.dart`)
// Kya karta hai: Kisi bhi customer par tap karne par uski complete profile dikhata hai — contact details, Paid vs Pending summary, WhatsApp Reminder + PDF (ek saath direct customer number par), aur saare Paid + Pending bills full date & time ke saath.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/bill.dart';
import '../providers/billing_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/contact_picker_helper.dart';
import '../services/whatsapp_reminder_service.dart';
import 'invoice_screen.dart';

class CustomerProfileScreen extends StatefulWidget {
  final String customerName;
  final String? initialPhone;

  const CustomerProfileScreen({
    super.key,
    required this.customerName,
    this.initialPhone,
  });

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  static final NumberFormat _moneyFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );
  static final DateFormat _dateTimeFmt = DateFormat('dd MMM yyyy • hh:mm a');

  String _statusFilter = 'All'; // 'All' | 'Pending' | 'Paid'
  WhatsAppSendMode? _sendingMode;
  String? _activePhone;

  @override
  void initState() {
    super.initState();
    _activePhone = widget.initialPhone;
  }

  bool _matchesCustomer(Bill bill, String targetNameLower, String targetDigits) {
    final billDigits =
        WhatsAppReminderService.normalizePhoneForWhatsApp(bill.customerPhone);
    // If both records carry a phone number, phone identity takes precedence
    // so two different customers sharing a common name never get merged.
    if (targetDigits.isNotEmpty && billDigits.isNotEmpty) {
      return billDigits == targetDigits;
    }
    final billName = (bill.customerName ?? '').trim().toLowerCase();
    return targetNameLower.isNotEmpty &&
        targetNameLower != 'walk-in customer' &&
        billName == targetNameLower;
  }

  String? _resolveLatestPhone(List<Bill> bills) {
    for (final b in bills) {
      if (b.customerPhone != null && b.customerPhone!.trim().isNotEmpty) {
        return b.customerPhone!.trim();
      }
    }
    final fallback = _activePhone?.trim();
    return (fallback != null && fallback.isNotEmpty) ? fallback : null;
  }

  Future<void> _editPhone(List<Bill> allCustomerBills, String? currentPhone) async {
    final controller = TextEditingController(text: currentPhone ?? '');
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${widget.customerName} — Phone'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Phone Number (for WhatsApp)',
                hintText: 'e.g. +91 9876543210',
                prefixIcon: const Icon(Icons.phone_rounded),
                suffixIcon: ContactPickerHelper.isSupported
                    ? IconButton(
                        tooltip: 'Select from Contacts',
                        icon: const Icon(Icons.contacts_rounded),
                        onPressed: () async {
                          try {
                            final picked =
                                await ContactPickerHelper.pickContact();
                            if (picked != null) {
                              controller.text = picked.phone;
                            }
                          } catch (e) {
                            if (!ctx.mounted) return;
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  e.toString().replaceFirst('Exception: ', ''),
                                ),
                              ),
                            );
                          }
                        },
                      )
                    : null,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (updated == null || !mounted) return;
    final billing = context.read<BillingProvider>();
    for (final b in allCustomerBills) {
      b.customerPhone = updated.isEmpty ? null : updated;
      billing.saveSingleBillDebounced(b);
    }
    setState(() {
      _activePhone = updated.isEmpty ? null : updated;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updated.isEmpty
              ? 'Removed phone number for ${widget.customerName}'
              : 'Saved phone number for ${widget.customerName}',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _sendReminder(
    List<Bill> pendingBills,
    String? phone,
    WhatsAppSendMode mode,
  ) async {
    if (pendingBills.isEmpty || _sendingMode != null) return;
    setState(() => _sendingMode = mode);
    try {
      final shop = context.read<ShopSettingsProvider>();
      final msg = await WhatsAppReminderService.sendReminder(
        customerName: widget.customerName,
        customerPhone: phone,
        pendingBills: pendingBills,
        shopName: shop.shopName,
        ownerPhone: shop.ownerPhone,
        upiId: shop.upiId,
        mode: mode,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not send reminder: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _sendingMode = null);
      }
    }
  }

  Future<void> _markBillAsPaid(Bill bill) async {
    await context.read<BillingProvider>().updateBillStatus(bill, 'Paid');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Bill #${bill.id} marked as Paid!'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _markAllPendingPaid(List<Bill> pendingBills) async {
    if (pendingBills.isEmpty) return;
    final total = pendingBills.fold<double>(0.0, (s, b) => s + b.total);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark All Pending as Paid?'),
        content: Text(
          'Mark ${pendingBills.length} pending bill${pendingBills.length == 1 ? '' : 's'} for ${widget.customerName} (${_moneyFmt.format(total)}) as Paid?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark as Paid'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final billing = context.read<BillingProvider>();
    for (final b in pendingBills) {
      await billing.updateBillStatus(b, 'Paid');
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${widget.customerName} — all pending bills marked as Paid!'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final targetNameLower = widget.customerName.trim().toLowerCase();
    final initialDigits =
        WhatsAppReminderService.normalizePhoneForWhatsApp(_activePhone);

    final allCustomerBills = billing.billHistory
        .where((b) => _matchesCustomer(b, targetNameLower, initialDigits))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final pendingBills = allCustomerBills
        .where((b) => b.paymentStatus.toLowerCase() == 'pending')
        .toList();
    final paidBills = allCustomerBills
        .where((b) => b.paymentStatus.toLowerCase() == 'paid')
        .toList();

    final totalPending = pendingBills.fold<double>(0.0, (s, b) => s + b.total);
    final totalPaid = paidBills.fold<double>(0.0, (s, b) => s + b.total);
    final phone = _resolveLatestPhone(allCustomerBills);

    final visibleBills = switch (_statusFilter) {
      'Pending' => pendingBills,
      'Paid' => paidBills,
      _ => allCustomerBills,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Customer Profile'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            // Customer Header Card
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: pendingBills.isNotEmpty
                              ? Colors.orange.withValues(alpha: 0.16)
                              : Colors.green.withValues(alpha: 0.16),
                          child: Text(
                            widget.customerName.isNotEmpty
                                ? widget.customerName[0].toUpperCase()
                                : 'C',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: pendingBills.isNotEmpty
                                  ? Colors.orange.shade700
                                  : Colors.green.shade600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.customerName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _editPhone(allCustomerBills, phone),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.phone_outlined,
                                      size: 14,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      phone ?? 'Add phone number',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.edit_outlined,
                                      size: 13,
                                      color: scheme.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (pendingBills.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _sendingMode != null
                                ? null
                                : () => _sendReminder(
                                      pendingBills,
                                      phone,
                                      WhatsAppSendMode.imageAndMessage,
                                    ),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            icon: _sendingMode ==
                                    WhatsAppSendMode.imageAndMessage
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.chat_rounded, size: 16),
                            label: const Text(
                              'Bill + Auto Msg',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _sendingMode != null
                                ? null
                                : () => _sendReminder(
                                      pendingBills,
                                      phone,
                                      WhatsAppSendMode.pdfAndMessage,
                                    ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                            ),
                            icon: _sendingMode == WhatsAppSendMode.pdfAndMessage
                                ? const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.attach_file_rounded,
                                    size: 15,
                                  ),
                            label: const Text(
                              'PDF + Msg',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _sendingMode != null
                                ? null
                                : () => _sendReminder(
                                      pendingBills,
                                      phone,
                                      WhatsAppSendMode.pdfOnly,
                                    ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                            ),
                            icon: _sendingMode == WhatsAppSendMode.pdfOnly
                                ? const SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 15,
                                  ),
                            label: const Text(
                              'PDF Only',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _sendingMode != null
                                ? null
                                : () => _sendReminder(
                                      pendingBills,
                                      phone,
                                      WhatsAppSendMode.messageOnly,
                                    ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                            ),
                            icon: const Icon(
                              Icons.message_outlined,
                              size: 15,
                            ),
                            label: const Text(
                              'Message Only',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => _markAllPendingPaid(pendingBills),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            icon: const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 16,
                            ),
                            label: Text(
                              pendingBills.length > 1
                                  ? 'Mark All Paid'
                                  : 'Mark as Paid',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Paid / Pending / Total Bills KPI Row
            Row(
              children: [
                Expanded(
                  child: _buildKpiTile(
                    label: 'Paid',
                    value: _moneyFmt.format(totalPaid),
                    sub: '${paidBills.length} bill${paidBills.length == 1 ? '' : 's'}',
                    color: Colors.green.shade600,
                    scheme: scheme,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildKpiTile(
                    label: 'Pending',
                    value: _moneyFmt.format(totalPending),
                    sub:
                        '${pendingBills.length} bill${pendingBills.length == 1 ? '' : 's'}',
                    color: Colors.orange.shade700,
                    scheme: scheme,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildKpiTile(
                    label: 'Total Bills',
                    value: '${allCustomerBills.length}',
                    sub: _moneyFmt.format(totalPaid + totalPending),
                    color: scheme.primary,
                    scheme: scheme,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Filter Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('All', allCustomerBills.length),
                  const SizedBox(width: 8),
                  _buildFilterChip('Pending', pendingBills.length),
                  const SizedBox(width: 8),
                  _buildFilterChip('Paid', paidBills.length),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Bills History List (Paid + Pending with full Date & Time)
            if (visibleBills.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Text(
                    'No $_statusFilter bills for ${widget.customerName}.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              for (final bill in visibleBills)
                _buildBillCard(bill, scheme, isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiTile({
    required String label,
    required String value,
    required String sub,
    required Color color,
    required ColorScheme scheme,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, int count) {
    final selected = _statusFilter == label;
    return ChoiceChip(
      label: Text('$label ($count)'),
      selected: selected,
      onSelected: (_) => setState(() => _statusFilter = label),
    );
  }

  Widget _buildBillCard(Bill bill, ColorScheme scheme, bool isDark) {
    final isPending = bill.paymentStatus.toLowerCase() == 'pending';
    final statusColor = isPending ? Colors.orange.shade700 : Colors.green.shade600;
    final itemsPreview = bill.items.isEmpty
        ? 'No items'
        : bill.items
            .take(3)
            .map((it) => '${it.product.name} ×${it.quantity}')
            .join(', ');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => InvoiceScreen(bill: bill)),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF101C33)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Bill #${bill.id}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isPending ? 'PENDING' : 'PAID',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _moneyFmt.format(bill.total),
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    size: 13.5,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${_dateTimeFmt.format(bill.date)}  •  ${bill.paymentMode}',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                itemsPreview + (bill.items.length > 3 ? ' +more' : ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
              if (isPending) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: () => _markBillAsPaid(bill),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                    ),
                    icon: const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                    ),
                    label: const Text(
                      'Mark as Paid',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
