// =============================================================================
// BILL MODEL (`models/bill.dart`)
// Kya karta hai: Ek complete generated invoice/bill ka data model hai jisme items, customer name, optional customer phone, payment status, Drive sync status, aur auto-expiry logic hota hai.
// =============================================================================

import 'order_item.dart';

class Bill {
  final String id;
  final DateTime date;
  final List<OrderItem> items;

  String? _customerName;
  String? _customerPhone;
  String _paymentMode;
  String _paymentStatus;
  String? _serverId;
  String? _driveSyncedStatus;

  double? _cachedTotal;
  int? _cachedTotalQuantity;
  int? _cachedItemsLength;
  String? _cachedSearchIndex;
  late final DateTime _walkInExpiryDate = calculateWalkInExpiryDate(date);

  Bill({
    required this.id,
    required this.date,
    required List<OrderItem> items,
    String? customerName,
    String? customerPhone,
    String paymentMode = 'Cash',
    String paymentStatus = 'Paid',
    String? serverId,
    String? driveSyncedStatus,
  })  : items = List<OrderItem>.from(items),
        _customerName = (customerName != null && customerName.trim().isNotEmpty)
            ? customerName.trim()
            : null,
        _customerPhone =
            (customerPhone != null && customerPhone.trim().isNotEmpty)
                ? customerPhone.trim()
                : null,
        _paymentMode = paymentMode,
        _paymentStatus = normalizePaymentStatus(paymentStatus),
        _serverId = _extractCleanServerId(serverId),
        _driveSyncedStatus =
            driveSyncedStatus ?? _extractSyncedStatusFromServerId(serverId);

  String? get customerName => _customerName;
  set customerName(String? value) {
    final trimmed = (value != null && value.trim().isNotEmpty)
        ? value.trim()
        : null;
    if (_customerName != trimmed) {
      _customerName = trimmed;
      _cachedSearchIndex = null;
    }
  }

  String? get customerPhone => _customerPhone;
  set customerPhone(String? value) {
    final trimmed = (value != null && value.trim().isNotEmpty)
        ? value.trim()
        : null;
    if (_customerPhone != trimmed) {
      _customerPhone = trimmed;
      _cachedSearchIndex = null;
    }
  }

  bool get hasCustomerPhone =>
      _customerPhone != null && _customerPhone!.isNotEmpty;

  String get paymentMode => _paymentMode;
  set paymentMode(String value) {
    if (_paymentMode != value) {
      _paymentMode = value;
      _cachedSearchIndex = null;
    }
  }

  String get paymentStatus => _paymentStatus;
  set paymentStatus(String value) {
    final norm = normalizePaymentStatus(value);
    if (_paymentStatus != norm) {
      _paymentStatus = norm;
      _cachedSearchIndex = null;
    }
  }

  String? get serverId => _serverId;
  set serverId(String? value) {
    _serverId = _extractCleanServerId(value);
  }

  String? get driveSyncedStatus => _driveSyncedStatus;
  set driveSyncedStatus(String? value) {
    _driveSyncedStatus = (value != null && value.trim().isNotEmpty)
        ? normalizePaymentStatus(value)
        : null;
  }

  void recalculateTotals({bool markDriveUnsynced = true}) {
    double sumTotal = 0.0;
    int sumQty = 0;
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      sumTotal += item.subtotal;
      sumQty += item.quantity;
    }
    _cachedTotal = sumTotal;
    _cachedTotalQuantity = sumQty;
    _cachedItemsLength = items.length;
    _cachedSearchIndex = null;
    if (markDriveUnsynced && _driveSyncedStatus != null) {
      _driveSyncedStatus = null;
    }
  }

  static String? _extractCleanServerId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parts = raw.split('|');
    final id = parts.first.trim();
    return id.isEmpty ? null : id;
  }

  static String? _extractSyncedStatusFromServerId(String? raw) {
    if (raw == null || !raw.contains('|')) return null;
    final parts = raw.split('|');
    if (parts.length < 2) return null;
    final status = parts[1].trim();
    return status.isEmpty ? null : normalizePaymentStatus(status);
  }

  String? get encodedServerIdForDb {
    if (_serverId == null || _serverId!.trim().isEmpty) return null;
    final cleanId = _serverId!.trim();
    final synced = _driveSyncedStatus?.trim();
    if (synced != null && synced.isNotEmpty) {
      return '$cleanId|${normalizePaymentStatus(synced)}';
    }
    return cleanId;
  }

  static String normalizePaymentStatus(String? raw) {
    final lower = (raw ?? 'Paid').trim().toLowerCase();
    if (lower == 'pending' || lower == 'unpaid') {
      return 'Pending';
    }
    return 'Paid';
  }

  bool get isPaid => _paymentStatus == 'Paid';

  bool get isPending => _paymentStatus == 'Pending';

  bool get hasCustomerName =>
      _customerName != null && _customerName!.isNotEmpty;

  bool get isEligibleForDriveUpload => isPending && hasCustomerName;

  bool get needsDrivePaidUpdate =>
      isPaid &&
      hasCustomerName &&
      _serverId != null &&
      _serverId!.isNotEmpty &&
      _driveSyncedStatus?.toLowerCase() != 'paid';

  bool get needsAnyDriveSync {
    if (isEligibleForDriveUpload) {
      return _serverId == null ||
          _serverId!.isEmpty ||
          _driveSyncedStatus?.toLowerCase() != 'pending';
    }
    if (needsDrivePaidUpdate) {
      return true;
    }
    return false;
  }

  static DateTime calculateWalkInExpiryDate(DateTime created) {
    final int nextYear = created.month == 12 ? created.year + 1 : created.year;
    final int nextMonth = created.month == 12 ? 1 : created.month + 1;
    final int maxDayInCreatedMonth =
        DateTime(created.year, created.month + 1, 0).day;
    final int maxDayInNextMonth = DateTime(nextYear, nextMonth + 1, 0).day;

    final bool createdAtMonthEnd =
        created.day >= 30 || created.day == maxDayInCreatedMonth;

    final int targetDay = createdAtMonthEnd
        ? maxDayInNextMonth
        : (created.day > maxDayInNextMonth ? maxDayInNextMonth : created.day);

    return DateTime(
      nextYear,
      nextMonth,
      targetDay,
      created.hour,
      created.minute,
      created.second,
    );
  }

  bool shouldAutoDeleteWalkIn([DateTime? now]) {
    if (hasCustomerName || !isPaid) return false;
    final current = now ?? DateTime.now();
    return !current.isBefore(_walkInExpiryDate);
  }

  void _ensureTotalsComputed() {
    if (_cachedTotal != null &&
        _cachedTotalQuantity != null &&
        _cachedItemsLength == items.length) {
      return;
    }
    recalculateTotals(markDriveUnsynced: false);
  }

  double get total {
    _ensureTotalsComputed();
    return _cachedTotal!;
  }

  int get totalQuantity {
    _ensureTotalsComputed();
    return _cachedTotalQuantity!;
  }

  bool matchesSearchQuery(String lowerQuery) {
    if (lowerQuery.isEmpty) return true;
    _cachedSearchIndex ??= _buildSearchIndex();
    return _cachedSearchIndex!.contains(lowerQuery);
  }

  String _buildSearchIndex() {
    final buffer = StringBuffer()
      ..write(id.toLowerCase())
      ..write(' ')
      ..write(_customerName?.toLowerCase() ?? '')
      ..write(' ')
      ..write(_customerPhone?.toLowerCase() ?? '')
      ..write(' ')
      ..write(_paymentMode.toLowerCase())
      ..write(' ')
      ..write(_paymentStatus.toLowerCase());
    for (int i = 0; i < items.length; i++) {
      buffer
        ..write(' ')
        ..write(items[i].product.nameLower);
    }
    return buffer.toString();
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date.toIso8601String(),
      'customerName': hasCustomerName ? _customerName : null,
      'customerPhone': hasCustomerPhone ? _customerPhone : null,
      'paymentMode': _paymentMode,
      'paymentStatus': _paymentStatus,
      'serverId': _serverId,
      'driveSyncedStatus': _driveSyncedStatus,
      'items': items.map((item) => item.toJson()).toList(),
    };
  }

  factory Bill.fromJson(
    Map<String, dynamic> json,
  ) {
    final rawCustomer = json['customerName']?.toString().trim();
    final rawPhone = json['customerPhone']?.toString().trim();
    final rawServerId = json['serverId']?.toString();
    final rawSyncedStatus = json['driveSyncedStatus']?.toString();
    return Bill(
      id: json['id']?.toString() ?? '',
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      customerName:
          (rawCustomer != null && rawCustomer.isNotEmpty) ? rawCustomer : null,
      customerPhone:
          (rawPhone != null && rawPhone.isNotEmpty) ? rawPhone : null,
      paymentMode: json['paymentMode']?.toString() ?? 'Cash',
      paymentStatus: normalizePaymentStatus(json['paymentStatus']?.toString()),
      serverId: rawServerId,
      driveSyncedStatus: rawSyncedStatus,
      items: (json['items'] as List? ?? [])
          .map(
            (item) => OrderItem.fromJson(
              Map<String, dynamic>.from(
                item as Map,
              ),
            ),
          )
          .toList(),
    );
  }
}
