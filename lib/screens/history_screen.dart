// =============================================================================
// BILL HISTORY SCREEN (`screens/history_screen.dart`)
// Kya karta hai: Shop ke saare generated bills ki history dikhata hai, jisme Search, Date Filters (All/Today/Week/Month), Status Filters (All/Paid/Pending), Sorting (Newest/Oldest/Highest/Lowest), Paid/Pending summary totals, swipe-to-delete, 1-tap Mark Paid, aur Google Drive sync hota hai.
// Kaise kaam karta hai:
// 1. High-Volume Optimization (10,000+ Bills Support):
//    - Memoized Filtering & Sorting: Filtered list aur Paid/Pending summary totals ko `(historyVersion, searchQuery, dateFilter, statusFilter, sortOption)` par cache karta hai taaki scroll karte waqt 10,000 bills dobara filter/sort na hon.
//    - O(1) Search Index: `bill.matchesSearchQuery(_searchQuery)` use karta hai jo pre-built lowercase index me instant match karta hai.
//    - Lazy Infinite Scroll Pagination: `ScrollController` ke saath ek baar me 50 bills render karta hai aur niche scroll karne par automatically agle 50 bills load karta jata hai (jabki upar ka Paid/Pending summary strip saare matching bills ka exact total dikhata hai!).
//    - Static `NumberFormat` aur `DateFormat` reuse karta hai taaki har bill card par naya formatter object na bane.
// Core Logic: Chahe user 10,000 ya 50,000 bills bana le, `HistoryScreen` khulne, search karne, aur scroll karne par 100% smooth (60fps/120fps) chalta hai bina kisi lag ya memory spike ke.
// =============================================================================

import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/bill.dart';
import '../providers/billing_provider.dart';
import '../providers/shop_settings_provider.dart';
import 'home_screen.dart';
import 'invoice_screen.dart';
import 'pending_customers_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  // Static currency aur date/time formatters taaki har card aur item par naye objects allocate na hon.
  static final NumberFormat _currencyFormatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );
  static final DateFormat _dateFormatter = DateFormat('dd MMM yyyy');
  static final DateFormat _timeFormatter = DateFormat('hh:mm a');

  // Lazy pagination batch size (50 bills per scroll chunk).
  static const int _pageSize = 50;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  String _searchQuery = '';
  String _dateFilter = 'All';
  String _statusFilter = 'All'; // 'All', 'Paid', 'Pending'
  String _sortOption = 'Newest';
  int _visibleCount = _pageSize;

  // Memoization cache fields taaki unchanged state par 10,000 bills dobara filter/sort na hon.
  int? _cachedHistoryVersion;
  String? _cachedSearchQuery;
  String? _cachedDateFilter;
  String? _cachedStatusFilter;
  String? _cachedSortOption;
  int? _cachedDayStamp;
  List<Bill> _cachedFilteredBills = const [];
  double _cachedPaidTotal = 0.0;
  double _cachedPendingTotal = 0.0;
  int _cachedPendingCount = 0;

  // ---------------------------------------------------------------------------
  // INIT STATE & DISPOSE
  // Kya karta hai: Search listener, infinite scroll pagination listener, aur walk-in bill cleanup initialize karta hai.
  // Kaise kaam karta hai: Jab user scroll karte hue bottom ke 350px kareeb pahunchta hai, toh `_visibleCount += _pageSize` karke agle 50 bills smoothly dikha deta hai.
  // Core Logic: Memory me ek saath hazaaron complex widgets build hone se rokta hai.
  // ---------------------------------------------------------------------------
  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<BillingProvider>().purgeExpiredWalkInPaidBills();
      }
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 350) {
      if (_visibleCount < _cachedFilteredBills.length) {
        setState(() {
          _visibleCount = math.min(
            _visibleCount + _pageSize,
            _cachedFilteredBills.length,
          );
        });
      }
    }
  }

  void _onSearchChanged() {
    if (!mounted) return;
    final nextQuery = _searchController.text.trim().toLowerCase();
    if (nextQuery == _searchQuery) return;
    setState(() {
      _searchQuery = nextQuery;
      _visibleCount = _pageSize;
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _scrollController.removeListener(_onScroll);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _goHome() {
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => const HomeScreen(),
      ),
      (route) => false,
    );
  }

  // ---------------------------------------------------------------------------
  // MEMOIZED FILTERING, SORTING & SUMMARY CALCULATION (`_ensureFilteredAndSummarized`)
  // Kya karta hai: `BillingProvider.billHistory` ko active filters ke hisaab se filter, sort aur summarize karta hai.
  // Kaise kaam karta hai:
  // 1. Pehle check karta hai ki kya `historyVersion` ya कोई filter badla hai — agar nahi badla toh 0ms me cached list return kar deta hai!
  // 2. Date filter boundaries (`todayStart`, `startOfWeek`, `endOfWeek`) loop ke bahar sirf ek baar calculate karta hai.
  // 3. Single pass me filtering + Paid/Pending totals calculate kar leta hai, aur `bill.total` (jo O(1) cached hai) se fast sort karta hai.
  // Core Logic: 10,000+ bills hone par bhi filtering aur sorting chand milliseconds me poori ho jati hai.
  // ---------------------------------------------------------------------------
  List<Bill> _ensureFilteredAndSummarized(
    List<Bill> allBills,
    int historyVersion,
  ) {
    final now = DateTime.now();
    final int dayStamp = now.year * 10000 + now.month * 100 + now.day;

    if (_cachedHistoryVersion == historyVersion &&
        _cachedSearchQuery == _searchQuery &&
        _cachedDateFilter == _dateFilter &&
        _cachedStatusFilter == _statusFilter &&
        _cachedSortOption == _sortOption &&
        _cachedDayStamp == dayStamp) {
      return _cachedFilteredBills;
    }

    final DateTime todayStart = DateTime(now.year, now.month, now.day);
    final DateTime startOfWeek =
        todayStart.subtract(Duration(days: now.weekday - 1));
    final DateTime endOfWeek = startOfWeek.add(const Duration(days: 7));
    final bool filterStatusAll = _statusFilter == 'All';
    final bool wantPaid = _statusFilter == 'Paid';

    final List<Bill> filtered = [];
    double paidSum = 0.0;
    double pendingSum = 0.0;
    int pendingCnt = 0;

    for (int i = 0; i < allBills.length; i++) {
      final bill = allBills[i];

      // 1. Fast Status Filter Check
      if (!filterStatusAll) {
        if (wantPaid && !bill.isPaid) continue;
        if (!wantPaid && !bill.isPending) continue;
      }

      // 2. Fast Date Filter Check (pre-computed bounds ke saath)
      final date = bill.date;
      if (_dateFilter == 'Today') {
        if (date.year != now.year ||
            date.month != now.month ||
            date.day != now.day) {
          continue;
        }
      } else if (_dateFilter == 'Week') {
        if (date.isBefore(startOfWeek) || !date.isBefore(endOfWeek)) {
          continue;
        }
      } else if (_dateFilter == 'Month') {
        if (date.year != now.year || date.month != now.month) {
          continue;
        }
      }

      // 3. O(1) Cached Search Index Check
      if (_searchQuery.isNotEmpty && !bill.matchesSearchQuery(_searchQuery)) {
        continue;
      }

      filtered.add(bill);

      // Summary strip totals usi single pass me accumulate kar leta hai
      if (bill.isPaid) {
        paidSum += bill.total;
      } else {
        pendingSum += bill.total;
        pendingCnt++;
      }
    }

    // 4. Sorting (Note: `_billHistory` pehle se `Newest` order me rehta hai)
    switch (_sortOption) {
      case 'Oldest':
        filtered.sort((a, b) => a.date.compareTo(b.date));
        break;
      case 'Highest':
        filtered.sort((a, b) => b.total.compareTo(a.total));
        break;
      case 'Lowest':
        filtered.sort((a, b) => a.total.compareTo(b.total));
        break;
      case 'Newest':
      default:
        // `_billHistory` already newest-first sorted hota hai, par safety ke liye check kar lete hain
        filtered.sort((a, b) => b.date.compareTo(a.date));
    }

    _cachedHistoryVersion = historyVersion;
    _cachedSearchQuery = _searchQuery;
    _cachedDateFilter = _dateFilter;
    _cachedStatusFilter = _statusFilter;
    _cachedSortOption = _sortOption;
    _cachedDayStamp = dayStamp;
    _cachedFilteredBills = filtered;
    _cachedPaidTotal = paidSum;
    _cachedPendingTotal = pendingSum;
    _cachedPendingCount = pendingCnt;

    return filtered;
  }

  // Fast formatting helpers jo static formatters reuse karte hain
  String _currency(double value) => _currencyFormatter.format(value);

  String _date(DateTime date) => _dateFormatter.format(date);

  String _time(DateTime date) => _timeFormatter.format(date);

  Color _statusColor(String status) {
    final normalized = Bill.normalizePaymentStatus(status).toLowerCase();
    return normalized == 'paid' ? Colors.green : Colors.orange;
  }

  // ---------------------------------------------------------------------------
  // GOOGLE DRIVE SYNC & DELETE ACTIONS
  // Kya karta hai: Batch Drive sync, single bill Drive sync, single bill delete, aur clear all history actions execute karta hai.
  // ---------------------------------------------------------------------------
  void _syncPendingBillsToDrive() {
    final provider = context.read<BillingProvider>();
    final messenger = ScaffoldMessenger.of(context);

    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Syncing bills with Google Drive in background (skipping already uploaded)...',
        ),
        duration: Duration(seconds: 2),
      ),
    );

    provider.backupToDrive(interactive: true).then((ok) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            provider.lastDriveMessage ??
                (ok
                    ? 'Google Drive sync completed!'
                    : 'Google Drive sync failed.'),
          ),
        ),
      );
    });
  }

  void _uploadSingleBill(Bill bill) {
    final provider = context.read<BillingProvider>();
    final messenger = ScaffoldMessenger.of(context);

    if (!bill.hasCustomerName) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Only bills with a customer name can be synced to Google Drive.',
          ),
        ),
      );
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text('Syncing Invoice #${bill.id} with Google Drive...'),
        duration: const Duration(seconds: 1),
      ),
    );

    provider
        .uploadSingleBillToDrive(
          bill,
          interactive: true,
          allowPaidUpdate: true,
          skipIfUnchanged: true,
        )
        .then((ok) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            provider.lastDriveMessage ??
                (ok
                    ? 'Invoice #${bill.id} synced with Google Drive!'
                    : 'Failed to sync Invoice #${bill.id}.'),
          ),
        ),
      );
    });
  }

  Future<void> _deleteBill(Bill bill) async {
    final provider = context.read<BillingProvider>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Bill?'),
          content: Text('Delete invoice #${bill.id} from history?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) return;

    await provider.deleteBill(bill.id);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bill deleted')),
    );
  }

  Future<void> _clearAll() async {
    final provider = context.read<BillingProvider>();
    if (provider.billHistory.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Clear All History?'),
          content: const Text('This will remove all saved bills from history.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Clear All'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) return;

    await provider.clearHistory();

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bill history cleared')),
    );
  }

  void _openBill(Bill bill) {
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InvoiceScreen(bill: bill),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // FILTER CHIPS & SUMMARY STRIP BUILDERS
  // Kya karta hai: Date filter chips, Status filter chips, aur Paid/Pending summary strip render karta hai.
  // ---------------------------------------------------------------------------
  Widget _buildDateChip(String label, bool isDark) {
    final selected = _dateFilter == label;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        if (!mounted || _dateFilter == label) return;
        setState(() {
          _dateFilter = label;
          _visibleCount = _pageSize;
        });
      },
      selectedColor: const Color(0xFF0F2942),
      backgroundColor: isDark ? const Color(0xFF0C1526) : Colors.white,
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected
            ? Colors.white
            : (isDark ? Colors.grey.shade300 : Colors.black87),
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      side: BorderSide(
        color: selected
            ? const Color(0xFF0F2942)
            : (isDark ? const Color(0xFF1B2B48) : Colors.grey.shade300),
      ),
    );
  }

  Widget _buildStatusChip(String label, bool isDark) {
    final selected = _statusFilter == label;
    final Color activeColor = label == 'Paid'
        ? Colors.green.shade700
        : (label == 'Pending'
            ? Colors.orange.shade800
            : const Color(0xFF0F2942));

    return ChoiceChip(
      label: Text(label == 'All' ? 'All Status' : label),
      selected: selected,
      onSelected: (_) {
        if (!mounted || _statusFilter == label) return;
        setState(() {
          _statusFilter = label;
          _visibleCount = _pageSize;
        });
      },
      selectedColor: activeColor,
      backgroundColor: isDark ? const Color(0xFF0C1526) : Colors.white,
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected
            ? Colors.white
            : (isDark ? Colors.grey.shade300 : Colors.black87),
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      side: BorderSide(
        color: selected
            ? activeColor
            : (isDark ? const Color(0xFF1B2B48) : Colors.grey.shade300),
      ),
    );
  }

  Widget _paymentChip({
    required String text,
    required IconData icon,
    required Color color,
    required bool isDark,
  }) {
    final effectiveColor = isDark && color == const Color(0xFF0F2942)
        ? const Color(0xFF60A5FA)
        : color;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: effectiveColor.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: effectiveColor),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: effectiveColor,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// Memoized `_cachedPaidTotal`, `_cachedPendingTotal`, aur `_cachedPendingCount` se Paid/Pending summary strip dikhata hai (Zero extra loop).
  Widget _buildSummaryStrip(bool isDark) {
    final cardBg = isDark ? const Color(0xFF0C1526) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: Colors.green.shade600,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'REVENUE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.green.shade700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _currency(_cachedPaidTotal),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Material(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PendingCustomersScreen(),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: Colors.orange.shade700,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'PENDING ($_cachedPendingCount)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.orange.shade800,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: Colors.orange.shade700,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _currency(_cachedPendingTotal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // BUILD SINGLE BILL CARD (`_buildBillCard`)
  // Kya karta hai: Ek invoice card render karta hai jisme Shop Header, Drive Sync icon, Invoice No, Billing Date, Customer Name, Top 5 Items preview, Grand Total aur Mark Paid button hota hai.
  // Kaise kaam karta hai: `RepaintBoundary` ke andar `Dismissible` card banata hai taaki smooth scrolling mile.
  // ---------------------------------------------------------------------------
  Widget _buildBillCard(Bill bill, bool isDark) {
    final normalizedStatus = Bill.normalizePaymentStatus(bill.paymentStatus);
    final statusColor = _statusColor(normalizedStatus);
    final isAlreadySyncedForCurrentStatus = bill.serverId != null &&
        bill.driveSyncedStatus?.toLowerCase() == normalizedStatus.toLowerCase();

    final cardBg = isDark ? const Color(0xFF0C1526) : Colors.white;
    final cardBorder =
        isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0);
    final headerBg =
        isDark ? const Color(0xFF101C33) : const Color(0xFFF4F7FE);
    final headerTitleColor = isDark ? Colors.white : const Color(0xFF071124);
    final headerSubtitleColor =
        isDark ? Colors.grey.shade400 : const Color(0xFF64748B);
    final itemsHeaderBg =
        isDark ? const Color(0xFF060A13) : const Color(0xFFF8FAFC);
    final grandTotalColor =
        isDark ? const Color(0xFF60A5FA) : const Color(0xFF071124);
    final labelColor = isDark ? Colors.grey.shade400 : const Color(0xFF64748B);
    final textColor = isDark ? Colors.white : Colors.black87;

    final int previewItemCount = math.min(bill.items.length, 5);

    return RepaintBoundary(
      child: Dismissible(
        key: ValueKey(bill.id),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) async {
          await _deleteBill(bill);
          return false;
        },
        background: Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: Colors.redAccent,
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 25),
          child: const Icon(
            Icons.delete_outline,
            color: Colors.white,
            size: 30,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _openBill(bill),
            child: Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.04),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  // 1. Card Top Header (Shop Name + Drive Sync Button)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: headerBg,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(18),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF2563EB)
                                : const Color(0xFF071124),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.receipt_long_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.watch<ShopSettingsProvider>().shopName,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: headerTitleColor,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                context.watch<ShopSettingsProvider>().shopAddress,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: headerSubtitleColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (bill.hasCustomerName &&
                            (bill.isPending || bill.serverId != null))
                          IconButton(
                            tooltip: isAlreadySyncedForCurrentStatus
                                ? 'Already on Google Drive as $normalizedStatus (tap to verify)'
                                : 'Sync with Google Drive',
                            onPressed: () => _uploadSingleBill(bill),
                            icon: Icon(
                              isAlreadySyncedForCurrentStatus
                                  ? Icons.cloud_done_rounded
                                  : Icons.cloud_upload_outlined,
                              color: isAlreadySyncedForCurrentStatus
                                  ? Colors.green
                                  : (isDark
                                      ? const Color(0xFF60A5FA)
                                      : const Color(0xFF0F2942)),
                            ),
                          )
                        else
                          Icon(
                            Icons.picture_as_pdf_outlined,
                            color: isDark
                                ? const Color(0xFF60A5FA)
                                : const Color(0xFF0F2942),
                          ),
                      ],
                    ),
                  ),

                  // 2. Card Body (Invoice No, Date, Customer, Items Preview, Total, Status Chips)
                  Padding(
                    padding: const EdgeInsets.all(15),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'INVOICE NO',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      color: labelColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '#${bill.id}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: textColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'BILLING DATE',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    color: labelColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${_date(bill.date)} • ${_time(bill.date)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (bill.hasCustomerName) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CUSTOMER',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    color: labelColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  bill.customerName!,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: textColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: itemsHeaderBg,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'ITEM DESCRIPTION',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: labelColor,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 35,
                                child: Text(
                                  'QTY',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: labelColor,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 75,
                                child: Text(
                                  'TOTAL',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    color: labelColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (int idx = 0; idx < previewItemCount; idx++)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    bill.items[idx].product.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: textColor,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 35,
                                  child: Text(
                                    '${bill.items[idx].quantity}',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: textColor,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 75,
                                  child: Text(
                                    _currency(bill.items[idx].subtotal),
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: textColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (bill.items.length > 5)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '+ ${bill.items.length - 5} more items',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: labelColor,
                              ),
                            ),
                          ),
                        Divider(
                          color: isDark ? const Color(0xFF1B2B48) : null,
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Grand Total',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: textColor,
                                ),
                              ),
                            ),
                            Text(
                              _currency(bill.total),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: grandTotalColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _paymentChip(
                              text: bill.paymentMode,
                              icon: Icons.account_balance_wallet_outlined,
                              color: const Color(0xFF0F2942),
                              isDark: isDark,
                            ),
                            const SizedBox(width: 7),
                            _paymentChip(
                              text: normalizedStatus == 'Paid' ? 'Revenue' : normalizedStatus,
                              icon: normalizedStatus == 'Paid'
                                  ? Icons.check_circle_outline
                                  : Icons.schedule_rounded,
                              color: statusColor,
                              isDark: isDark,
                            ),
                            const Spacer(),
                            if (bill.isPending)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                onPressed: () async {
                                  final messenger =
                                      ScaffoldMessenger.of(context);
                                  await context
                                      .read<BillingProvider>()
                                      .updateBillStatus(bill, 'Paid');
                                  if (!mounted) return;
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        bill.hasCustomerName
                                            ? 'Bill #${bill.id} marked as Paid (updating Google Drive in background...)'
                                            : 'Bill #${bill.id} marked as Paid',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.check_circle_outline,
                                  size: 15,
                                  color: Colors.green,
                                ),
                                label: const Text(
                                  'Mark as Paid',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.green,
                                  ),
                                ),
                              )
                            else
                              Text(
                                '${bill.totalQuantity} items',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: labelColor,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // EMPTY STATE WIDGET (`_emptyState`)
  // Kya karta hai: Jab koi bill na ho ya filter se match na kare, toh clean empty state aur "Reset Filters" button dikhata hai.
  // ---------------------------------------------------------------------------
  Widget _emptyState(bool noHistory, bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: const Color(0xFF0F2942).withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.receipt_long_outlined,
                size: 44,
                color: Color(0xFF0F2942),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              noHistory ? 'No bills yet' : 'No bills found',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              noHistory
                  ? 'Your generated bills will appear here.'
                  : 'Try changing your search, date, or status filter.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isDark ? Colors.grey.shade400 : Colors.grey,
                fontSize: 13,
              ),
            ),
            if (!noHistory) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () {
                  if (!mounted) return;
                  setState(() {
                    _searchController.clear();
                    _dateFilter = 'All';
                    _statusFilter = 'All';
                    _visibleCount = _pageSize;
                  });
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reset Filters'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // BUILD HISTORY SCREEN SCAFFOLD
  // Kya karta hai: AppBar, Paid/Pending Summary Strip, Search Bar, Filter Chips, Sort Bar, aur Paginated `ListView.builder` render karta hai.
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer<BillingProvider>(
      builder: (context, provider, _) {
        final bills = _ensureFilteredAndSummarized(
          provider.billHistory,
          provider.historyVersion,
        );
        final unsyncedCount = provider.unsyncedDriveBillsCount;
        final int displayCount = math.min(_visibleCount, bills.length);

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'Bill History',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            leading: IconButton(
              onPressed: _goHome,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            actions: [
              IconButton(
                tooltip:
                    'Sync Bills with Google Drive (skips already uploaded)',
                onPressed: provider.isSyncing ? null : _syncPendingBillsToDrive,
                icon: provider.isSyncing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Badge(
                        isLabelVisible: unsyncedCount > 0,
                        label: Text('$unsyncedCount'),
                        child: Icon(
                          unsyncedCount == 0 &&
                                  provider.pendingBillsForDrive.isNotEmpty
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_upload_outlined,
                        ),
                      ),
              ),
              if (provider.billHistory.isNotEmpty)
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'clear') {
                      _clearAll();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'clear',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_sweep_outlined,
                            color: Colors.redAccent,
                          ),
                          SizedBox(width: 10),
                          Text('Clear All History'),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width =
                    constraints.maxWidth > 900 ? 900.0 : constraints.maxWidth;

                return Center(
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        if (provider.billHistory.isNotEmpty)
                          _buildSummaryStrip(isDark),

                        // SEARCH BAR
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                          child: TextField(
                            controller: _searchController,
                            style: TextStyle(
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Search invoice, customer, item...',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      onPressed: () {
                                        _searchController.clear();
                                      },
                                      icon: const Icon(Icons.clear_rounded),
                                    )
                                  : null,
                            ),
                          ),
                        ),

                        // DATE & STATUS FILTERS (PAID & PENDING ONLY)
                        SizedBox(
                          height: 40,
                          child: ListView(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            children: [
                              _buildDateChip('All', isDark),
                              const SizedBox(width: 6),
                              _buildDateChip('Today', isDark),
                              const SizedBox(width: 6),
                              _buildDateChip('Week', isDark),
                              const SizedBox(width: 6),
                              _buildDateChip('Month', isDark),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: VerticalDivider(width: 1),
                              ),
                              _buildStatusChip('All', isDark),
                              const SizedBox(width: 6),
                              _buildStatusChip('Paid', isDark),
                              const SizedBox(width: 6),
                              _buildStatusChip('Pending', isDark),
                            ],
                          ),
                        ),

                        // SORT BAR
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                          child: Row(
                            children: [
                              Text(
                                '${bills.length} bill${bills.length == 1 ? '' : 's'}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? Colors.grey.shade400
                                      : Colors.grey.shade700,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.sort_rounded,
                                size: 18,
                                color: isDark
                                    ? Colors.grey.shade400
                                    : Colors.grey.shade700,
                              ),
                              const SizedBox(width: 5),
                              DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _sortOption,
                                  isDense: true,
                                  dropdownColor: isDark
                                      ? const Color(0xFF0C1526)
                                      : Colors.white,
                                  style: TextStyle(
                                    color:
                                        isDark ? Colors.white : Colors.black87,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'Newest',
                                      child: Text('Newest'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Oldest',
                                      child: Text('Oldest'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Highest',
                                      child: Text('Highest Amount'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Lowest',
                                      child: Text('Lowest Amount'),
                                    ),
                                  ],
                                  onChanged: (value) {
                                    if (value == null || !mounted) return;
                                    setState(() {
                                      _sortOption = value;
                                      _visibleCount = _pageSize;
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),

                        // PAGINATED BILLS LISTVIEW
                        Expanded(
                          child: bills.isEmpty
                              ? _emptyState(
                                  provider.billHistory.isEmpty,
                                  isDark,
                                )
                              : ListView.builder(
                                  controller: _scrollController,
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    4,
                                    16,
                                    24,
                                  ),
                                  itemCount: displayCount,
                                  itemBuilder: (context, index) {
                                    return _buildBillCard(bills[index], isDark);
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
