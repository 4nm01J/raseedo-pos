// =============================================================================
// SALES DASHBOARD SCREEN (`screens/dashboard_screen.dart`)
// Kya karta hai: Shop ka complete analytics dashboard dikhata hai:
// 1. Summary KPI Cards (Today's Sales, Weekly Sales, Monthly Sales, Pending Amount).
// 2. Interactive Revenue Graph (Daily 7D, Weekly 8W, Monthly 6M stacked Paid + Pending bar & trend line chart).
// 3. Most Sold Products & Price Variants (tracks which product at which price sold the most).
// 4. Pending Amounts by Customer (customer-wise pending bills + 1-tap Mark Paid).
// 5. Sales Per Day Breakdown (day-by-day revenue & item count).
// Kaise kaam karta hai:
// - High-Volume Optimization (10,000+ Bills Support):
//   - Single-Pass Aggregation & Memoization: `billing.historyVersion` par KPI totals, Pending Customer Groups, aur Daily Sales rows ko memoize (cache) karta hai.
//   - Integer Date Keys (`year * 10000 + month * 100 + day`): Pehle har bill par `DateFormat('yyyy-MM-dd').format(day)` call hota tha jo 10,000 bills par UI freeze karta tha — ab integer math se O(1) bucket grouping hoti hai!
//   - Progressive Cap on Pending Customer Groups: Agar hazaaron pending bills hon, toh ek saath 1,000 widgets build karne ke bajay initial 25 customer groups dikhata hai ("Show All" button ke saath).
// Core Logic: Chahe hazaaron bills ban jayein, Dashboard 100% smooth aur lag-free khulta hai aur har filter toggle instant respond karta hai.
// =============================================================================

import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/bill.dart';
import '../providers/billing_provider.dart';
import 'customer_profile_screen.dart';
import 'invoice_screen.dart';
import 'pending_customers_screen.dart';

// Graph aur Product table ke time filter enums
enum _GraphPeriod { daily, weekly, monthly }

enum _ProductTimeFilter { allTime, today, thisWeek, thisMonth }

// ------------------------------------------------------------
// REVENUE GRAPH DATA POINT MODEL (`_RevenuePoint`)
// Kya karta hai: Graph ke ek single bar/point ka data (`label`, `fullLabel`, `paidAmount`, `pendingAmount`, `billCount`) hold karta hai.
// ------------------------------------------------------------
class _RevenuePoint {
  final String label;
  final String fullLabel;
  final double paidAmount;
  final double pendingAmount;
  final int billCount;

  const _RevenuePoint({
    required this.label,
    required this.fullLabel,
    required this.paidAmount,
    required this.pendingAmount,
    required this.billCount,
  });

  double get totalAmount => paidAmount + pendingAmount;
}

// ------------------------------------------------------------
// PRODUCT VARIANT STAT MODEL (`_ProductVariantStat`)
// Kya karta hai: Kisi product (aur uske specific price variant) ki total sold quantity, total revenue aur bill count track karta hai.
// ------------------------------------------------------------
class _ProductVariantStat {
  final String key;
  final String productName;
  final String category;
  final String unit;
  final double unitPrice;
  final bool isPriceVariantMode;
  int totalQuantity = 0;
  double totalRevenue = 0.0;
  int billCount = 0;

  _ProductVariantStat({
    required this.key,
    required this.productName,
    required this.category,
    required this.unit,
    required this.unitPrice,
    required this.isPriceVariantMode,
  });
}

// ------------------------------------------------------------
// CUSTOMER PENDING GROUP MODEL (`_CustomerPendingGroup`)
// Kya karta hai: Ek customer ke saare pending bills aur unka total pending due amount group karta hai.
// ------------------------------------------------------------
class _CustomerPendingGroup {
  final String customerName;
  final List<Bill> bills;
  final double totalPending;

  const _CustomerPendingGroup({
    required this.customerName,
    required this.bills,
    required this.totalPending,
  });
}

// ------------------------------------------------------------
// DAILY SALES ROW MODEL (`_DailySalesRow`)
// Kya karta hai: Ek calendar din ki total sales, Paid/Pending split, bill count aur items sold hold karta hai.
// ------------------------------------------------------------
class _DailySalesRow {
  final DateTime day;
  final int billCount;
  final int totalItemsQty;
  final double paidAmount;
  final double pendingAmount;

  const _DailySalesRow({
    required this.day,
    required this.billCount,
    required this.totalItemsQty,
    required this.paidAmount,
    required this.pendingAmount,
  });

  double get totalSales => paidAmount + pendingAmount;
}

// Mutable accumulator helper single-pass daily sales grouping ke liye
class _DayAccumulator {
  final DateTime day;
  int billCount = 0;
  int totalItemsQty = 0;
  double paidAmount = 0.0;
  double pendingAmount = 0.0;

  _DayAccumulator(this.day);
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Static Date & Currency Formatters taaki loops ke andar naye formatters allocate na hon.
  static final NumberFormat _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );
  static final NumberFormat _compactCurrency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  static final DateFormat _shortDayFormat = DateFormat('dd MMM');
  static final DateFormat _fullDayFormat = DateFormat('EEE, dd MMM yyyy');
  static final DateFormat _shortMonthFormat = DateFormat('MMM yy');
  static final DateFormat _fullMonthFormat = DateFormat('MMMM yyyy');
  static final DateFormat _billStampFormat =
      DateFormat('dd MMM yyyy, hh:mm a');
  static final DateFormat _todayBadgeFormat = DateFormat('dd MMM yyyy');

  _GraphPeriod _graphPeriod = _GraphPeriod.daily;
  _ProductTimeFilter _productTimeFilter = _ProductTimeFilter.allTime;
  bool _groupProductsByPriceVariant = true;
  bool _sortProductsByQuantity = true;
  bool _showAllPendingCustomers = false;

  // ---------------------------------------------------------------------------
  // MEMOIZATION CACHE FIELDS (For 10,000+ Bills Instant Responsiveness)
  // Kya karta hai: Jab user koi filter chip tap karta hai, toh sirf us section ka data recompute hota hai, baaki sections cached rehte hain.
  // ---------------------------------------------------------------------------
  int? _cachedBaseVersion;
  int? _cachedBaseDayStamp;
  double _todaySales = 0;
  int _todayBillsCount = 0;
  int _todayQty = 0;
  double _weeklySales = 0;
  int _weeklyBillsCount = 0;
  int _weeklyQty = 0;
  double _monthlySales = 0;
  int _monthlyBillsCount = 0;
  int _monthlyQty = 0;
  double _totalPendingAmount = 0;
  int _totalPendingBillsCount = 0;
  List<_CustomerPendingGroup> _cachedPendingGroups = const [];
  List<_DailySalesRow> _cachedDailySalesRows = const [];

  int? _cachedGraphVersion;
  _GraphPeriod? _cachedGraphPeriod;
  List<_RevenuePoint> _cachedGraphPoints = const [];

  int? _cachedProductsVersion;
  _ProductTimeFilter? _cachedProductTimeFilter;
  bool? _cachedGroupByPriceVariant;
  bool? _cachedSortByQuantity;
  List<_ProductVariantStat> _cachedTopProducts = const [];

  // Currency formatting helpers
  String _formatMoney(double value) => _currency.format(value);

  String _formatCompactMoney(double value) {
    if (value >= 10000000) {
      return '₹${(value / 10000000).toStringAsFixed(2)}Cr';
    } else if (value >= 100000) {
      return '₹${(value / 100000).toStringAsFixed(2)}L';
    } else if (value >= 1000) {
      return '₹${(value / 1000).toStringAsFixed(1)}k';
    }
    return _compactCurrency.format(value);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _startOfWeek(DateTime d) {
    final dayStart = _startOfDay(d);
    return dayStart.subtract(Duration(days: dayStart.weekday - 1));
  }

  DateTime _startOfMonth(DateTime d) => DateTime(d.year, d.month, 1);

  /// DateTime ko integer key (`YYYYMMDD`) me convert karta hai (String formatting se 100x faster!).
  int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  // ---------------------------------------------------------------------------
  // SINGLE-PASS BASE METRICS, PENDING GROUPS & DAILY BREAKDOWN (`_ensureBaseMetrics`)
  // Kya karta hai: Ek hi loop me Today/Weekly/Monthly KPIs, Customer Pending Groups, aur Daily Sales Breakdown calculate karke cache kar leta hai.
  // Kaise kaam karta hai: `DateFormat` string allocation ke bajay integer `_dayKey(bill.date)` use karta hai.
  // Core Logic: 10,000 bills par 4 alag-alag loops chalane ke bajay single O(N) pass me saara kaam khatam kar deta hai!
  // ---------------------------------------------------------------------------
  void _ensureBaseMetrics(List<Bill> bills, int version) {
    final now = DateTime.now();
    final dayStamp = _dayKey(now);

    if (_cachedBaseVersion == version && _cachedBaseDayStamp == dayStamp) {
      return;
    }

    final todayStart = _startOfDay(now);
    final weekStart = _startOfWeek(now);
    final monthStart = _startOfMonth(now);

    double todaySales = 0;
    int todayBillsCount = 0;
    int todayQty = 0;

    double weeklySales = 0;
    int weeklyBillsCount = 0;
    int weeklyQty = 0;

    double monthlySales = 0;
    int monthlyBillsCount = 0;
    int monthlyQty = 0;

    double totalPendingAmount = 0;
    int totalPendingBillsCount = 0;

    final Map<String, List<Bill>> pendingByCustomer = {};
    final Map<String, String> customerDisplayNames = {};
    final Map<int, _DayAccumulator> dailyMap = {};

    for (int i = 0; i < bills.length; i++) {
      final bill = bills[i];
      final total = bill.total;
      final qty = bill.totalQuantity;
      final date = bill.date;

      // 1. KPI Accumulations
      if (!date.isBefore(todayStart)) {
        todaySales += total;
        todayBillsCount++;
        todayQty += qty;
      }
      if (!date.isBefore(weekStart)) {
        weeklySales += total;
        weeklyBillsCount++;
        weeklyQty += qty;
      }
      if (!date.isBefore(monthStart)) {
        monthlySales += total;
        monthlyBillsCount++;
        monthlyQty += qty;
      }

      // 2. Pending Customer Grouping
      if (bill.isPending) {
        totalPendingAmount += total;
        totalPendingBillsCount++;

        final rawName = bill.hasCustomerName
            ? bill.customerName!
            : 'Walk-in Customer';
        final key = rawName.toLowerCase();
        customerDisplayNames.putIfAbsent(key, () => rawName);
        pendingByCustomer.putIfAbsent(key, () => []).add(bill);
      }

      // 3. Daily Sales Bucket Grouping (Integer Key YYYYMMDD — Zero String Allocation)
      final int dKey = _dayKey(date);
      final dayAcc = dailyMap.putIfAbsent(
        dKey,
        () => _DayAccumulator(DateTime(date.year, date.month, date.day)),
      );
      dayAcc.billCount++;
      dayAcc.totalItemsQty += qty;
      if (bill.isPaid) {
        dayAcc.paidAmount += total;
      } else {
        dayAcc.pendingAmount += total;
      }
    }

    // Build sorted Pending Customer Groups
    final List<_CustomerPendingGroup> pendingGroups = [];
    for (final entry in pendingByCustomer.entries) {
      final customerBills = entry.value
        ..sort((a, b) => b.date.compareTo(a.date));
      double custTotal = 0.0;
      for (int i = 0; i < customerBills.length; i++) {
        custTotal += customerBills[i].total;
      }
      pendingGroups.add(
        _CustomerPendingGroup(
          customerName: customerDisplayNames[entry.key] ?? 'Customer',
          bills: customerBills,
          totalPending: custTotal,
        ),
      );
    }
    pendingGroups.sort((a, b) => b.totalPending.compareTo(a.totalPending));

    // Build sorted Daily Sales Rows (sirf top 14 recent days UI me dikhane hote hain)
    final sortedDayKeys = dailyMap.keys.toList()..sort((a, b) => b.compareTo(a));
    final int maxDays = math.min(sortedDayKeys.length, 14);
    final List<_DailySalesRow> dailyRows = [];
    for (int i = 0; i < maxDays; i++) {
      final acc = dailyMap[sortedDayKeys[i]]!;
      dailyRows.add(
        _DailySalesRow(
          day: acc.day,
          billCount: acc.billCount,
          totalItemsQty: acc.totalItemsQty,
          paidAmount: acc.paidAmount,
          pendingAmount: acc.pendingAmount,
        ),
      );
    }

    _cachedBaseVersion = version;
    _cachedBaseDayStamp = dayStamp;
    _todaySales = todaySales;
    _todayBillsCount = todayBillsCount;
    _todayQty = todayQty;
    _weeklySales = weeklySales;
    _weeklyBillsCount = weeklyBillsCount;
    _weeklyQty = weeklyQty;
    _monthlySales = monthlySales;
    _monthlyBillsCount = monthlyBillsCount;
    _monthlyQty = monthlyQty;
    _totalPendingAmount = totalPendingAmount;
    _totalPendingBillsCount = totalPendingBillsCount;
    _cachedPendingGroups = pendingGroups;
    _cachedDailySalesRows = dailyRows;
  }

  // ---------------------------------------------------------------------------
  // MEMOIZED REVENUE GRAPH POINTS (`_ensureGraphPoints`)
  // Kya karta hai: Selected `_graphPeriod` (Daily 7D, Weekly 8W, Monthly 6M) ke liye chart points single pass me banata hai.
  // ---------------------------------------------------------------------------
  List<_RevenuePoint> _ensureGraphPoints(List<Bill> bills, int version) {
    if (_cachedGraphVersion == version && _cachedGraphPeriod == _graphPeriod) {
      return _cachedGraphPoints;
    }

    final now = DateTime.now();
    final List<_RevenuePoint> points = [];

    switch (_graphPeriod) {
      case _GraphPeriod.daily:
        // Last 7 days (oldest se today tak)
        final todayStart = _startOfDay(now);
        final sevenDaysAgo = todayStart.subtract(const Duration(days: 6));
        final List<double> paidBuckets = List<double>.filled(7, 0.0);
        final List<double> pendingBuckets = List<double>.filled(7, 0.0);
        final List<int> countBuckets = List<int>.filled(7, 0);

        for (int i = 0; i < bills.length; i++) {
          final bill = bills[i];
          if (bill.date.isBefore(sevenDaysAgo)) continue;
          final billDay = _startOfDay(bill.date);
          final diffDays = todayStart.difference(billDay).inDays;
          if (diffDays >= 0 && diffDays < 7) {
            final bucketIdx = 6 - diffDays;
            countBuckets[bucketIdx]++;
            if (bill.isPaid) {
              paidBuckets[bucketIdx] += bill.total;
            } else {
              pendingBuckets[bucketIdx] += bill.total;
            }
          }
        }

        for (int b = 0; b < 7; b++) {
          final daysAgo = 6 - b;
          final targetDay = todayStart.subtract(Duration(days: daysAgo));
          points.add(
            _RevenuePoint(
              label:
                  daysAgo == 0 ? 'Today' : _shortDayFormat.format(targetDay),
              fullLabel: _fullDayFormat.format(targetDay),
              paidAmount: paidBuckets[b],
              pendingAmount: pendingBuckets[b],
              billCount: countBuckets[b],
            ),
          );
        }
        break;

      case _GraphPeriod.weekly:
        // Last 8 weeks (oldest se current week tak)
        final currentWeekStart = _startOfWeek(now);
        final oldestWeekStart =
            currentWeekStart.subtract(const Duration(days: 7 * 7));
        final endOfCurrentWeek = currentWeekStart.add(const Duration(days: 7));

        final List<double> paidBuckets = List<double>.filled(8, 0.0);
        final List<double> pendingBuckets = List<double>.filled(8, 0.0);
        final List<int> countBuckets = List<int>.filled(8, 0);

        for (int i = 0; i < bills.length; i++) {
          final bill = bills[i];
          if (bill.date.isBefore(oldestWeekStart) ||
              !bill.date.isBefore(endOfCurrentWeek)) {
            continue;
          }
          final int daysFromOldest =
              _startOfDay(bill.date).difference(oldestWeekStart).inDays;
          final int bucketIdx = (daysFromOldest ~/ 7).clamp(0, 7);
          countBuckets[bucketIdx]++;
          if (bill.isPaid) {
            paidBuckets[bucketIdx] += bill.total;
          } else {
            pendingBuckets[bucketIdx] += bill.total;
          }
        }

        for (int b = 0; b < 8; b++) {
          final weeksAgo = 7 - b;
          final weekStart =
              currentWeekStart.subtract(Duration(days: weeksAgo * 7));
          final endDisplay = weekStart.add(const Duration(days: 6));
          points.add(
            _RevenuePoint(
              label: weeksAgo == 0
                  ? 'This Wk'
                  : _shortDayFormat.format(weekStart),
              fullLabel:
                  '${_shortDayFormat.format(weekStart)} - ${_shortDayFormat.format(endDisplay)}',
              paidAmount: paidBuckets[b],
              pendingAmount: pendingBuckets[b],
              billCount: countBuckets[b],
            ),
          );
        }
        break;

      case _GraphPeriod.monthly:
        // Last 6 months (oldest se current month tak)
        for (int i = 5; i >= 0; i--) {
          final monthDate = DateTime(now.year, now.month - i, 1);
          final nextMonthDate =
              DateTime(monthDate.year, monthDate.month + 1, 1);
          double paid = 0;
          double pending = 0;
          int count = 0;

          for (int j = 0; j < bills.length; j++) {
            final bill = bills[j];
            if (!bill.date.isBefore(monthDate) &&
                bill.date.isBefore(nextMonthDate)) {
              count++;
              if (bill.isPaid) {
                paid += bill.total;
              } else {
                pending += bill.total;
              }
            }
          }

          points.add(
            _RevenuePoint(
              label: _shortMonthFormat.format(monthDate),
              fullLabel: _fullMonthFormat.format(monthDate),
              paidAmount: paid,
              pendingAmount: pending,
              billCount: count,
            ),
          );
        }
        break;
    }

    _cachedGraphVersion = version;
    _cachedGraphPeriod = _graphPeriod;
    _cachedGraphPoints = points;
    return points;
  }

  // ---------------------------------------------------------------------------
  // MEMOIZED TOP PRODUCTS & PRICE VARIANTS (`_ensureTopProducts`)
  // Kya karta hai: Selected time range aur grouping mode (By Price Variant vs Combined by Name) ke hisaab se top products rank karta hai.
  // ---------------------------------------------------------------------------
  List<_ProductVariantStat> _ensureTopProducts(List<Bill> bills, int version) {
    if (_cachedProductsVersion == version &&
        _cachedProductTimeFilter == _productTimeFilter &&
        _cachedGroupByPriceVariant == _groupProductsByPriceVariant &&
        _cachedSortByQuantity == _sortProductsByQuantity) {
      return _cachedTopProducts;
    }

    final now = DateTime.now();
    final todayStart = _startOfDay(now);
    final weekStart = _startOfWeek(now);
    final monthStart = _startOfMonth(now);

    final Map<String, _ProductVariantStat> map = {};

    for (int i = 0; i < bills.length; i++) {
      final bill = bills[i];
      bool matchesTime = true;
      switch (_productTimeFilter) {
        case _ProductTimeFilter.today:
          matchesTime = !bill.date.isBefore(todayStart);
          break;
        case _ProductTimeFilter.thisWeek:
          matchesTime = !bill.date.isBefore(weekStart);
          break;
        case _ProductTimeFilter.thisMonth:
          matchesTime = !bill.date.isBefore(monthStart);
          break;
        case _ProductTimeFilter.allTime:
          matchesTime = true;
          break;
      }
      if (!matchesTime) continue;

      final Set<String> seenKeysInThisBill = {};
      for (int j = 0; j < bill.items.length; j++) {
        final item = bill.items[j];
        final cleanName = item.product.name.trim();
        final normName = item.product.nameLower;
        final priceKey = item.unitPrice.toStringAsFixed(2);

        // Jab `_groupProductsByPriceVariant == true` ho, toh har (product + selling price) alag rank hota hai.
        final key = _groupProductsByPriceVariant
            ? '${normName}__$priceKey'
            : normName;

        final stat = map.putIfAbsent(
          key,
          () => _ProductVariantStat(
            key: key,
            productName: cleanName,
            category: item.product.category,
            unit: item.product.unit,
            unitPrice: item.unitPrice,
            isPriceVariantMode: _groupProductsByPriceVariant,
          ),
        );

        stat.totalQuantity += item.quantity;
        stat.totalRevenue += item.subtotal;
        if (seenKeysInThisBill.add(key)) {
          stat.billCount += 1;
        }
      }
    }

    final list = map.values.toList();
    list.sort((a, b) {
      if (_sortProductsByQuantity) {
        final cmp = b.totalQuantity.compareTo(a.totalQuantity);
        if (cmp != 0) return cmp;
        return b.totalRevenue.compareTo(a.totalRevenue);
      } else {
        final cmp = b.totalRevenue.compareTo(a.totalRevenue);
        if (cmp != 0) return cmp;
        return b.totalQuantity.compareTo(a.totalQuantity);
      }
    });

    _cachedProductsVersion = version;
    _cachedProductTimeFilter = _productTimeFilter;
    _cachedGroupByPriceVariant = _groupProductsByPriceVariant;
    _cachedSortByQuantity = _sortProductsByQuantity;
    _cachedTopProducts = list;

    return list;
  }

  // ---------------------------------------------------------------------------
  // BUILD DASHBOARD UI
  // Kya karta hai: Memoized data se 5 sections (KPI Grid, Revenue Graph, Top Products, Pending Customers, Daily Sales) render karta hai.
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final bills = billing.billHistory;
    final version = billing.historyVersion;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    _ensureBaseMetrics(bills, version);
    final graphPoints = _ensureGraphPoints(bills, version);
    final topProducts = _ensureTopProducts(bills, version);
    final pendingGroups = _cachedPendingGroups;
    final dailySalesRows = _cachedDailySalesRows;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sales Dashboard',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            Text(
              'Revenue, Top Products, Daily Sales & Pending Dues',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxContentWidth =
                constraints.maxWidth > 1040 ? 1040.0 : constraints.maxWidth;
            final isWide = maxContentWidth >= 700;

            return Center(
              child: SizedBox(
                width: maxContentWidth,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                  children: [
                    // 1. SUMMARY KPI CARDS (Daily, Weekly, Monthly, Pending)
                    _buildKpiGrid(
                      isWide: isWide,
                      isDark: isDark,
                      scheme: scheme,
                      todaySales: _todaySales,
                      todayBillsCount: _todayBillsCount,
                      todayQty: _todayQty,
                      weeklySales: _weeklySales,
                      weeklyBillsCount: _weeklyBillsCount,
                      weeklyQty: _weeklyQty,
                      monthlySales: _monthlySales,
                      monthlyBillsCount: _monthlyBillsCount,
                      monthlyQty: _monthlyQty,
                      totalPendingAmount: _totalPendingAmount,
                      totalPendingBillsCount: _totalPendingBillsCount,
                      pendingCustomerCount: pendingGroups.length,
                    ),

                    const SizedBox(height: 18),

                    // 2. REVENUE GRAPH CARD (Daily / Weekly / Monthly)
                    _buildRevenueGraphCard(
                      graphPoints: graphPoints,
                      scheme: scheme,
                      isDark: isDark,
                    ),

                    const SizedBox(height: 18),

                    // 3. MOST SOLD PRODUCTS & PRICE VARIANTS
                    _buildTopProductsCard(
                      topProducts: topProducts,
                      scheme: scheme,
                      isDark: isDark,
                    ),

                    const SizedBox(height: 18),

                    // 4. PENDING AMOUNTS WITH CUSTOMER NAME
                    _buildPendingCustomersCard(
                      pendingGroups: pendingGroups,
                      totalPendingAmount: _totalPendingAmount,
                      scheme: scheme,
                      isDark: isDark,
                    ),

                    const SizedBox(height: 18),

                    // 5. SALES PER DAY BREAKDOWN
                    _buildDailySalesBreakdownCard(
                      dailyRows: dailySalesRows,
                      scheme: scheme,
                      isDark: isDark,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. KPI GRID BUILDER (`_buildKpiGrid`, `_kpiCard`)
  // Kya karta hai: Today's Sales, Weekly Sales, Monthly Sales aur Pending Amount ke 4 summary cards responsive grid/row me dikhata hai.
  // ---------------------------------------------------------------------------
  Widget _buildKpiGrid({
    required bool isWide,
    required bool isDark,
    required ColorScheme scheme,
    required double todaySales,
    required int todayBillsCount,
    required int todayQty,
    required double weeklySales,
    required int weeklyBillsCount,
    required int weeklyQty,
    required double monthlySales,
    required int monthlyBillsCount,
    required int monthlyQty,
    required double totalPendingAmount,
    required int totalPendingBillsCount,
    required int pendingCustomerCount,
  }) {
    final cards = [
      _kpiCard(
        title: "Today's Sales",
        value: _formatMoney(todaySales),
        subtitle: '$todayBillsCount bills • $todayQty items sold',
        icon: Icons.today_rounded,
        accent: const Color(0xFF0F2942),
        isDark: isDark,
      ),
      _kpiCard(
        title: 'Weekly Sales',
        value: _formatMoney(weeklySales),
        subtitle: '$weeklyBillsCount bills • $weeklyQty items this week',
        icon: Icons.date_range_rounded,
        accent: const Color(0xFF05CD99),
        isDark: isDark,
      ),
      _kpiCard(
        title: 'Monthly Sales',
        value: _formatMoney(monthlySales),
        subtitle: '$monthlyBillsCount bills • $monthlyQty items this month',
        icon: Icons.calendar_month_rounded,
        accent: const Color(0xFF1D4ED8),
        isDark: isDark,
      ),
      _kpiCard(
        title: 'Pending Amount',
        value: _formatMoney(totalPendingAmount),
        subtitle:
            '$totalPendingBillsCount pending bills • $pendingCustomerCount customers',
        icon: Icons.pending_actions_rounded,
        accent: Colors.orange.shade800,
        isDark: isDark,
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const PendingCustomersScreen(),
            ),
          );
        },
      ),
    ];

    if (isWide) {
      return Row(
        children: [
          for (int i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 10),
            Expanded(child: cards[1]),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: cards[2]),
            const SizedBox(width: 10),
            Expanded(child: cards[3]),
          ],
        ),
      ],
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required bool isDark,
    VoidCallback? onTap,
  }) {
    final effectiveAccent = isDark && accent == const Color(0xFF0F2942)
        ? const Color(0xFF60A5FA)
        : accent;

    final cardContent = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1526) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.035),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: effectiveAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: effectiveAccent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: isDark ? Colors.white : const Color(0xFF071124),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return cardContent;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: cardContent,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. REVENUE IN GRAPHS SECTION (`_buildRevenueGraphCard`)
  // Kya karta hai: Period selector chips (Daily 7D, Weekly 8W, Monthly 6M) aur `RepaintBoundary` wrapped `_RevenueBarLineChart` dikhata hai.
  // ---------------------------------------------------------------------------
  Widget _buildRevenueGraphCard({
    required List<_RevenuePoint> graphPoints,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    final periodTotal = graphPoints.fold(
      0.0,
      (sum, p) => sum + p.totalAmount,
    );
    final periodPaid = graphPoints.fold(
      0.0,
      (sum, p) => sum + p.paidAmount,
    );
    final periodPending = graphPoints.fold(
      0.0,
      (sum, p) => sum + p.pendingAmount,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1526) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.bar_chart_rounded,
                  color: scheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Revenue Graph',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Total: ${_formatMoney(periodTotal)}  •  Revenue: ${_formatCompactMoney(periodPaid)}  •  Pending: ${_formatCompactMoney(periodPending)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _periodChip('Daily (7D)', _GraphPeriod.daily, scheme, isDark),
                const SizedBox(width: 8),
                _periodChip('Weekly (8W)', _GraphPeriod.weekly, scheme, isDark),
                const SizedBox(width: 8),
                _periodChip(
                  'Monthly (6M)',
                  _GraphPeriod.monthly,
                  scheme,
                  isDark,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          RepaintBoundary(
            child: SizedBox(
              height: 220,
              width: double.infinity,
              child: _RevenueBarLineChart(
                points: graphPoints,
                primaryColor: scheme.primary,
                pendingColor: Colors.orange.shade700,
                isDark: isDark,
                formatCompact: _formatCompactMoney,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _legendDot(scheme.primary, 'Revenue'),
              const SizedBox(width: 18),
              _legendDot(Colors.orange.shade700, 'Pending Revenue'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _periodChip(
    String label,
    _GraphPeriod period,
    ColorScheme scheme,
    bool isDark,
  ) {
    final selected = _graphPeriod == period;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor: scheme.primary,
      backgroundColor:
          isDark ? const Color(0xFF060A13) : const Color(0xFFF8FAFC),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: selected
            ? Colors.white
            : (isDark ? Colors.white70 : Colors.black87),
      ),
      onSelected: (_) => setState(() => _graphPeriod = period),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 3. TOP SELLING PRODUCTS & VARIATION PRICES SECTION (`_buildTopProductsCard`)
  // Kya karta hai: Top 15 most sold products aur unke price variants ko progress bars aur rank badges (#1, #2, #3...) ke saath dikhata hai.
  // ---------------------------------------------------------------------------
  Widget _buildTopProductsCard({
    required List<_ProductVariantStat> topProducts,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    final int maxQty = topProducts.isEmpty
        ? 1
        : topProducts.map((e) => e.totalQuantity).reduce(math.max);
    final double maxRev = topProducts.isEmpty
        ? 1.0
        : topProducts.map((e) => e.totalRevenue).reduce(math.max);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1526) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.emoji_events_rounded,
                  color: Colors.amber.shade800,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Most Sold Products & Price Variants',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tracks which product at what exact price is sold the most',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Time range filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _productTimeChip(
                  'All Time',
                  _ProductTimeFilter.allTime,
                  scheme,
                  isDark,
                ),
                const SizedBox(width: 6),
                _productTimeChip(
                  'Today',
                  _ProductTimeFilter.today,
                  scheme,
                  isDark,
                ),
                const SizedBox(width: 6),
                _productTimeChip(
                  'This Week',
                  _ProductTimeFilter.thisWeek,
                  scheme,
                  isDark,
                ),
                const SizedBox(width: 6),
                _productTimeChip(
                  'This Month',
                  _ProductTimeFilter.thisMonth,
                  scheme,
                  isDark,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Mode & Sort toggles
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: Text(
                  _groupProductsByPriceVariant
                      ? 'Mode: By Price Variant (Product + Price)'
                      : 'Mode: Combined by Product Name',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                selected: _groupProductsByPriceVariant,
                onSelected: (v) =>
                    setState(() => _groupProductsByPriceVariant = v),
              ),
              FilterChip(
                label: Text(
                  _sortProductsByQuantity
                      ? 'Sorted by: Highest Qty Sold'
                      : 'Sorted by: Highest Revenue (₹)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                selected: _sortProductsByQuantity,
                onSelected: (_) => setState(
                  () => _sortProductsByQuantity = !_sortProductsByQuantity,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          if (topProducts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No product sales recorded for this period yet.',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            Column(
              children: [
                for (int i = 0; i < math.min(topProducts.length, 15); i++)
                  _buildProductVariantRow(
                    rank: i + 1,
                    stat: topProducts[i],
                    maxQty: maxQty,
                    maxRev: maxRev,
                    scheme: scheme,
                    isDark: isDark,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _productTimeChip(
    String label,
    _ProductTimeFilter filter,
    ColorScheme scheme,
    bool isDark,
  ) {
    final selected = _productTimeFilter == filter;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: scheme.primary,
      backgroundColor:
          isDark ? const Color(0xFF060A13) : const Color(0xFFF8FAFC),
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: selected
            ? Colors.white
            : (isDark ? Colors.white70 : Colors.black87),
      ),
      onSelected: (_) => setState(() => _productTimeFilter = filter),
    );
  }

  Widget _buildProductVariantRow({
    required int rank,
    required _ProductVariantStat stat,
    required int maxQty,
    required double maxRev,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    final double ratio = _sortProductsByQuantity
        ? (maxQty > 0 ? stat.totalQuantity / maxQty : 0.0)
        : (maxRev > 0 ? stat.totalRevenue / maxRev : 0.0);

    final Color badgeColor = rank == 1
        ? const Color(0xFFD97706)
        : rank == 2
            ? const Color(0xFF64748B)
            : rank == 3
                ? const Color(0xFFB45309)
                : scheme.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF060A13) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '#$rank',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: badgeColor,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            stat.productName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (stat.isPriceVariantMode) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              '@ ${_formatMoney(stat.unitPrice)} / ${stat.unit}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${stat.category} • Sold in ${stat.billCount} bill${stat.billCount == 1 ? '' : 's'}',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${stat.totalQuantity} ${stat.unit} sold',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatMoney(stat.totalRevenue),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.04, 1.0),
              minHeight: 6,
              backgroundColor: scheme.primary.withValues(alpha: 0.10),
              valueColor: AlwaysStoppedAnimation<Color>(
                rank == 1 ? const Color(0xFFD97706) : scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4. PENDING AMOUNTS WITH CUSTOMER NAME SECTION (`_buildPendingCustomersCard`)
  // Kya karta hai: Customer-wise pending dues dikhata hai aur har pending bill ke aage 1-tap "Mark Paid" button deta hai.
  // Core Logic: Agar 25 se zyada pending customers hon, toh initial 25 dikha kar "Show All" toggle deta hai taaki hazaaron bills hone par bhi widget tree bhari na ho.
  // ---------------------------------------------------------------------------
  Widget _buildPendingCustomersCard({
    required List<_CustomerPendingGroup> pendingGroups,
    required double totalPendingAmount,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    final int visibleGroupsCount = _showAllPendingCustomers
        ? pendingGroups.length
        : math.min(pendingGroups.length, 25);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1526) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.account_balance_wallet_rounded,
                  color: Colors.orange.shade800,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pending Amounts by Customer',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pendingGroups.isEmpty
                          ? 'All customer bills are settled!'
                          : '${pendingGroups.length} customer${pendingGroups.length == 1 ? '' : 's'} • Total Pending: ${_formatMoney(totalPendingAmount)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: pendingGroups.isEmpty
                            ? Colors.green.shade700
                            : Colors.orange.shade800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (pendingGroups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: Colors.green.shade600,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Zero pending dues right now.',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Column(
              children: [
                for (int gIdx = 0; gIdx < visibleGroupsCount; gIdx++)
                  Builder(
                    builder: (context) {
                      final group = pendingGroups[gIdx];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF060A13)
                              : const Color(0xFFFFFBF5),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.orange.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CustomerProfileScreen(
                                      customerName: group.customerName,
                                      initialPhone: group.bills
                                          .map((b) => b.customerPhone)
                                          .firstWhere(
                                            (p) =>
                                                p != null &&
                                                p.trim().isNotEmpty,
                                            orElse: () => null,
                                          ),
                                    ),
                                  ),
                                );
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 17,
                                      backgroundColor:
                                          Colors.orange.withValues(alpha: 0.18),
                                      child: Text(
                                        group.customerName[0].toUpperCase(),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          color: Colors.orange.shade900,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            group.customerName,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            '${group.bills.length} pending bill${group.bills.length == 1 ? '' : 's'} • Tap for profile',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: scheme.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      _formatMoney(group.totalPending),
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.orange.shade800,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Divider(height: 1),
                            const SizedBox(height: 6),
                            for (final bill in group.bills)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: InkWell(
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) =>
                                                  InvoiceScreen(bill: bill),
                                            ),
                                          );
                                        },
                                        child: Text(
                                          'Bill #${bill.id} • ${_billStampFormat.format(bill.date)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _formatMoney(bill.total),
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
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
                                              'Bill #${bill.id} (${group.customerName}) marked as Paid!',
                                            ),
                                          ),
                                        );
                                      },
                                      child: const Text(
                                        'Mark as Paid',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.green,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                if (pendingGroups.length > 25)
                  Center(
                    child: TextButton.icon(
                      onPressed: () => setState(
                        () => _showAllPendingCustomers =
                            !_showAllPendingCustomers,
                      ),
                      icon: Icon(
                        _showAllPendingCustomers
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                      label: Text(
                        _showAllPendingCustomers
                            ? 'Show Top 25 Customers'
                            : 'Show All ${pendingGroups.length} Customers',
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 5. SALES PER DAY BREAKDOWN SECTION (`_buildDailySalesBreakdownCard`)
  // Kya karta hai: Recent 14 active sales days ka day-by-day bill count, items sold, Paid/Pending breakdown aur total daily revenue dikhata hai.
  // ---------------------------------------------------------------------------
  Widget _buildDailySalesBreakdownCard({
    required List<_DailySalesRow> dailyRows,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    final now = DateTime.now();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1526) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1B2B48) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.calendar_view_day_rounded,
                  color: scheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sales Per Day Breakdown',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Day-by-day bill count, items sold & total daily revenue',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (dailyRows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  'No daily sales recorded yet.',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            Column(
              children: [
                for (final row in dailyRows)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF060A13)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF1B2B48)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isSameDay(row.day, now)
                                    ? 'Today (${_todayBadgeFormat.format(row.day)})'
                                    : _fullDayFormat.format(row.day),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${row.billCount} bill${row.billCount == 1 ? '' : 's'} • ${row.totalItemsQty} items  |  Revenue: ${_formatCompactMoney(row.paidAmount)} • Pending: ${_formatCompactMoney(row.pendingAmount)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatMoney(row.totalSales),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// CUSTOM BAR + TREND LINE CHART FOR REVENUE (`_RevenueBarLineChart`, `_RevenueChartPainter`)
// Kya karta hai: Canvas par 4 horizontal grid lines, Y-axis labels, Paid + Pending stacked bars, bar value labels, aur connecting trend line draw karta hai.
// Kaise kaam karta hai: `CustomPainter` ke andar exact proportional heights calculate karke `RRect` bars aur `Path` trend line paint karta hai.
// Core Logic: External heavy charting library ke bina 0ms me super crisp vector chart draw karta hai.
// =============================================================================

class _RevenueBarLineChart extends StatelessWidget {
  final List<_RevenuePoint> points;
  final Color primaryColor;
  final Color pendingColor;
  final bool isDark;
  final String Function(double) formatCompact;

  const _RevenueBarLineChart({
    required this.points,
    required this.primaryColor,
    required this.pendingColor,
    required this.isDark,
    required this.formatCompact,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RevenueChartPainter(
        points: points,
        primaryColor: primaryColor,
        pendingColor: pendingColor,
        isDark: isDark,
        formatCompact: formatCompact,
      ),
    );
  }
}

class _RevenueChartPainter extends CustomPainter {
  final List<_RevenuePoint> points;
  final Color primaryColor;
  final Color pendingColor;
  final bool isDark;
  final String Function(double) formatCompact;

  _RevenueChartPainter({
    required this.points,
    required this.primaryColor,
    required this.pendingColor,
    required this.isDark,
    required this.formatCompact,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const double leftPad = 48.0;
    const double rightPad = 12.0;
    const double topPad = 22.0;
    const double bottomPad = 28.0;

    final double chartW = math.max(1.0, size.width - leftPad - rightPad);
    final double chartH = math.max(1.0, size.height - topPad - bottomPad);

    double maxVal = 0;
    for (final p in points) {
      if (p.totalAmount > maxVal) maxVal = p.totalAmount;
    }
    if (maxVal <= 0) maxVal = 1000;
    maxVal *= 1.15; // Upar ke value labels ke liye 15% headroom

    final Paint gridPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.07)
      ..strokeWidth = 1.0;

    final TextStyle labelStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w600,
      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
    );

    // 1. 4 Horizontal Grid Lines aur Y-Axis Compact Currency Labels draw karta hai
    const int gridSteps = 4;
    for (int i = 0; i <= gridSteps; i++) {
      final double ratio = i / gridSteps;
      final double y = topPad + chartH - (ratio * chartH);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + chartW, y),
        gridPaint,
      );

      final double val = maxVal * ratio;
      final tp = TextPainter(
        text: TextSpan(text: formatCompact(val), style: labelStyle),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: leftPad - 6);
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    final int n = points.length;
    final double slotW = chartW / n;
    final double barW = math.min(28.0, slotW * 0.52);

    final List<Offset> trendCenters = [];
    final Paint paidPaint = Paint()..color = primaryColor;
    final Paint pendingPaint = Paint()..color = pendingColor;

    // 2. Har time bucket ke liye Stacked Bar (bottom: Paid, top: Pending) aur X-axis label draw karta hai
    for (int i = 0; i < n; i++) {
      final p = points[i];
      final double cx = leftPad + (i + 0.5) * slotW;
      final double baseBottom = topPad + chartH;

      final double totalH = (p.totalAmount / maxVal) * chartH;
      final double paidH = (p.paidAmount / maxVal) * chartH;
      final double pendingH = (p.pendingAmount / maxVal) * chartH;

      if (p.totalAmount > 0) {
        if (paidH > 0) {
          final Rect paidRect = Rect.fromLTWH(
            cx - barW / 2,
            baseBottom - paidH,
            barW,
            paidH,
          );
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              paidRect,
              topLeft: Radius.circular(pendingH > 0 ? 0 : 6),
              topRight: Radius.circular(pendingH > 0 ? 0 : 6),
              bottomLeft: const Radius.circular(4),
              bottomRight: const Radius.circular(4),
            ),
            paidPaint,
          );
        }

        if (pendingH > 0) {
          final Rect pendingRect = Rect.fromLTWH(
            cx - barW / 2,
            baseBottom - paidH - pendingH,
            barW,
            pendingH,
          );
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              pendingRect,
              topLeft: const Radius.circular(6),
              topRight: const Radius.circular(6),
            ),
            pendingPaint,
          );
        }

        // Bar ke upar total amount label
        final valTp = TextPainter(
          text: TextSpan(
            text: formatCompact(p.totalAmount),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : const Color(0xFF071124),
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        valTp.paint(
          canvas,
          Offset(cx - valTp.width / 2, baseBottom - totalH - valTp.height - 3),
        );
      }

      trendCenters.add(Offset(cx, baseBottom - totalH));

      // X-axis period label
      final xTp = TextPainter(
        text: TextSpan(text: p.label, style: labelStyle),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: slotW);
      xTp.paint(
        canvas,
        Offset(cx - xTp.width / 2, baseBottom + 6),
      );
    }

    // 3. Bar tops ko connect karne wali subtle Trend Line aur Dots draw karta hai
    if (trendCenters.length > 1) {
      final Path linePath = Path()
        ..moveTo(trendCenters.first.dx, trendCenters.first.dy);
      for (int i = 1; i < trendCenters.length; i++) {
        linePath.lineTo(trendCenters[i].dx, trendCenters[i].dy);
      }
      canvas.drawPath(
        linePath,
        Paint()
          ..color = primaryColor.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      for (final pt in trendCenters) {
        canvas.drawCircle(
          pt,
          3.2,
          paidPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RevenueChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.isDark != isDark ||
        oldDelegate.primaryColor != primaryColor;
  }
}
