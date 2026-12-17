// =============================================================================
// PENDING CUSTOMERS SCREEN (`screens/pending_customers_screen.dart`)
// Kya karta hai: Sabhi pending customers ki dedicated list dikhata hai — 1-click WhatsApp Reminder (polite message + bill PDF), phone number add/pick from contacts, aur instant "Mark as Paid" buttons ke saath.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/bill.dart';
import '../providers/billing_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/contact_picker_helper.dart';
import '../services/whatsapp_reminder_service.dart';
import 'customer_profile_screen.dart';
import 'invoice_screen.dart';

class _PendingCustomerGroup {
  final String displayName;
  String? phone;
  final List<Bill> bills;

  _PendingCustomerGroup({
    required this.displayName,
    this.phone,
    required this.bills,
  });

  double get totalDue => bills.fold<double>(0.0, (s, b) => s + b.total);
}

class PendingCustomersScreen extends StatefulWidget {
  const PendingCustomersScreen({super.key});

  @override
  State<PendingCustomersScreen> createState() => _PendingCustomersScreenState();
}

class _PendingCustomersScreenState extends State<PendingCustomersScreen> {
  static final NumberFormat _moneyFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );
  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy • hh:mm a');

  String _searchQuery = '';
  String? _sendingKey;

  List<_PendingCustomerGroup> _buildGroups(List<Bill> history) {
    final map = <String, _PendingCustomerGroup>{};
    for (final bill in history) {
      if (!bill.isPending) continue;
      final name = bill.hasCustomerName
          ? bill.customerName!.trim()
          : 'Walk-in Customer';
      final key = name.toLowerCase();
      final existing = map[key];
      if (existing == null) {
        map[key] = _PendingCustomerGroup(
          displayName: name,
          phone: bill.customerPhone,
          bills: [bill],
        );
      } else {
        existing.bills.add(bill);
        if ((existing.phone == null || existing.phone!.isEmpty) &&
            bill.hasCustomerPhone) {
          existing.phone = bill.customerPhone;
        }
      }
    }

    final groups = map.values.toList()
      ..sort((a, b) => b.totalDue.compareTo(a.totalDue));

    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return groups;
    return groups
        .where(
          (g) =>
              g.displayName.toLowerCase().contains(q) ||
              (g.phone?.toLowerCase().contains(q) ?? false),
        )
        .toList();
  }

  Future<void> _sendWhatsAppReminder(
    _PendingCustomerGroup group, {
    WhatsAppSendMode mode = WhatsAppSendMode.imageAndMessage,
  }) async {
    final shop = context.read<ShopSettingsProvider>();
    final key = '${group.displayName}_${mode.name}';
    setState(() => _sendingKey = key);
    try {
      final msg = await WhatsAppReminderService.sendReminder(
        customerName: group.displayName,
        customerPhone: group.phone,
        pendingBills: group.bills,
        shopName: shop.shopName,
        ownerPhone: shop.ownerPhone,
        upiId: shop.upiId,
        mode: mode,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not send WhatsApp reminder: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingKey = null);
    }
  }

  Future<void> _editCustomerPhone(_PendingCustomerGroup group) async {
    final ctrl = TextEditingController(text: group.phone ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Phone Number for ${group.displayName}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Phone Number',
            hintText: 'Enter customer phone number',
            prefixIcon: const Icon(Icons.phone_outlined),
            suffixIcon: IconButton(
              tooltip: 'Select from Contacts',
              icon: const Icon(Icons.contacts_outlined),
              onPressed: () async {
                if (!ContactPickerHelper.isSupported) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Contacts picker is available on Android and iOS devices.',
                      ),
                    ),
                  );
                  return;
                }
                try {
                  final picked = await ContactPickerHelper.pickContact();
                  if (picked != null) {
                    ctrl.text = picked.phone;
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(e.toString())),
                    );
                  }
                }
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (saved == null || !mounted) return;
    final billing = context.read<BillingProvider>();
    for (final bill in group.bills) {
      bill.customerPhone = saved;
      billing.saveSingleBillDebounced(bill);
    }
    setState(() {});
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

  Future<void> _markAllCustomerBillsPaid(_PendingCustomerGroup group) async {
    final billing = context.read<BillingProvider>();
    for (final bill in List<Bill>.from(group.bills)) {
      await billing.updateBillStatus(bill, 'Paid');
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('All pending bills for ${group.displayName} marked as Paid!'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final groups = _buildGroups(billing.billHistory);
    final totalPending = groups.fold<double>(0.0, (s, g) => s + g.totalDue);
    final totalBills = groups.fold<int>(0, (s, g) => s + g.bills.length);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pending Customers',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            Text(
              '${groups.length} customers • $totalBills bills • ${_moneyFmt.format(totalPending)}',
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white70,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: const InputDecoration(
                  hintText: 'Search pending customer by name or phone...',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
            Expanded(
              child: groups.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 56,
                              color: Colors.green.shade500,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No Pending Dues!',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'All customer bills are settled.',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      itemCount: groups.length,
                      itemBuilder: (context, index) {
                        final group = groups[index];
                        final isSendingImage = _sendingKey ==
                            '${group.displayName}_${WhatsAppSendMode.imageAndMessage.name}';
                        final isSendingPdfOnly = _sendingKey ==
                            '${group.displayName}_${WhatsAppSendMode.pdfOnly.name}';
                        final isSendingMsgOnly = _sendingKey ==
                            '${group.displayName}_${WhatsAppSendMode.messageOnly.name}';
                        final isAnySendingForGroup = isSendingImage ||
                            isSendingPdfOnly ||
                            isSendingMsgOnly;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Customer Header (tap to open full Customer Profile with Paid + Pending bills)
                                InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => CustomerProfileScreen(
                                          customerName: group.displayName,
                                          initialPhone: group.phone,
                                        ),
                                      ),
                                    );
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 21,
                                      backgroundColor: Colors.orange
                                          .withValues(alpha: 0.16),
                                      child: Text(
                                        group.displayName.isNotEmpty
                                            ? group.displayName[0].toUpperCase()
                                            : 'C',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: Colors.orange.shade700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            group.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          InkWell(
                                            onTap: () =>
                                                _editCustomerPhone(group),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.phone_outlined,
                                                  size: 13,
                                                  color: scheme.primary,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  (group.phone != null &&
                                                          group.phone!
                                                              .isNotEmpty)
                                                      ? group.phone!
                                                      : 'Add phone number',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: scheme.primary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          _moneyFmt.format(group.totalDue),
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.orange.shade700,
                                          ),
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${group.bills.length} bill${group.bills.length == 1 ? '' : 's'} • Profile',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: scheme.primary,
                                              ),
                                            ),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 15,
                                              color: scheme.primary,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Action Buttons: Bill + Auto Msg, PDF Only, Message Only & Mark as Paid
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: isAnySendingForGroup
                                          ? null
                                          : () => _sendWhatsAppReminder(
                                                group,
                                                mode: WhatsAppSendMode
                                                    .imageAndMessage,
                                              ),
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF16A34A),
                                        foregroundColor: Colors.white,
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                      ),
                                      icon: isSendingImage
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.chat_rounded,
                                              size: 16,
                                            ),
                                      label: const Text(
                                        'Bill + Auto Msg',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: isAnySendingForGroup
                                          ? null
                                          : () => _sendWhatsAppReminder(
                                                group,
                                                mode: WhatsAppSendMode.pdfOnly,
                                              ),
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 10,
                                        ),
                                      ),
                                      icon: isSendingPdfOnly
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
                                      onPressed: isAnySendingForGroup
                                          ? null
                                          : () => _sendWhatsAppReminder(
                                                group,
                                                mode:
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
                                      onPressed: () =>
                                          _markAllCustomerBillsPaid(group),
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
                                        group.bills.length > 1
                                            ? 'Mark All Paid'
                                            : 'Mark as Paid',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Divider(
                                  height: 1,
                                  color: scheme.outline.withValues(alpha: 0.15),
                                ),
                                const SizedBox(height: 6),

                                // Individual Pending Bills for this Customer
                                for (final bill in group.bills)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              InvoiceScreen(bill: bill),
                                        ),
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                        horizontal: 4,
                                      ),
                                      child: Row(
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
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '#${bill.id}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                                color: scheme.primary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              _dateFmt.format(bill.date),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            _moneyFmt.format(bill.total),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if (group.bills.length > 1) ...[
                                            const SizedBox(width: 6),
                                            TextButton(
                                              onPressed: () =>
                                                  _markBillAsPaid(bill),
                                              style: TextButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                ),
                                              ),
                                              child: const Text(
                                                'Mark as Paid',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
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
            ),
          ],
        ),
      ),
    );
  }
}
