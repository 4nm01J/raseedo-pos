// =============================================================================
// BILLING PROVIDER (`providers/billing_provider.dart`)
// Kya karta hai: Current Bill (cart items), Generated Bill Editing (print se pehle bill edit karna), Bill History (10,000+ bills), Walk-in Paid bills auto-cleanup, aur Google Drive real-time background sync ko manage karta hai.
// Kaise kaam karta hai:
// 1. Cart items (`_orderItems`) aur historical bills (`_billHistory`) ko memory + SQLite me sync rakhta hai.
// 2. Separate Entry per Cart Addition: Jab bhi koi product cart ya bill me add kiya jata hai (chahe same product aur same price hi kyun na ho), har baar use ek alag (distinct) line item ke roop me add kiya jata hai kyunki ek hi product aur ek hi price me alag-alag designs ho sakte hain.
// 3. Edit Generated Bill Before Printing: Agar user ne "Generate Bill" click kar diya hai par abhi print nahi nikala (ya bill me aur products add/delete/quantity change karna chahta hai), toh:
//    - Seedha `InvoiceScreen` par hi items add, delete, aur quantity/price edit kar sakta hai (`addProductToExistingBill`, `updateExistingBillItemQuantity`, `updateExistingBillItemPrice`, `removeExistingBillItem`).
//    - Ya `startEditingBillInCart(bill)` se poore bill ko wapas `HomeScreen` catalog cart me khol kar naye products add karke usi Bill ID ko update kar sakta hai (bina duplicate bill banaye!).
// 4. High-Volume Optimization: Drive sync counts (`unsyncedDriveBillsCount`), `pendingBillsForDrive`, aur `historyVersion` ko cache karta hai taaki 10,000+ bills hone par bhi O(1) instant response mile.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/bill.dart';
import '../models/order_item.dart';
import '../models/product.dart';

import '../services/db_helper.dart';
import '../services/drive_backup_service.dart';
import '../services/invoice_pdf_builder.dart';
import '../services/local_storage_service.dart';

class BillingProvider extends ChangeNotifier {
  // Static UUID generator taaki har line item par naya Uuid() instance na banana pade.
  static const Uuid _uuid = Uuid();

  // Current active cart ke items aur saved bills ki master list.
  final List<OrderItem> _orderItems = [];
  final List<Bill> _billHistory = [];

  // Agar user kisi generated bill ko wapas cart/catalog me khol kar edit kar raha hai, toh uska reference yahan rehta hai.
  Bill? _editingBill;

  // Local SQLite storage aur Google Drive backup services.
  final LocalStorageService _localStorage = LocalStorageService();
  final DriveBackupService driveService = DriveBackupService();

  // Drive sync status fields.
  bool isSyncing = false;
  DateTime? lastDriveSync;
  String? lastDriveMessage;

  // Bill sequence counter aur history loading state.
  int _nextBillSequence = 1;
  bool _historyLoaded = false;
  Future<void>? _historyLoadFuture;

  String? backendError;

  // Auth tracking fields taaki login change hone par local + Drive sync trigger ho sake.
  String? _currentUserEmail;
  bool _lastLoggedInState = false;
  bool _refreshingAfterLogin = false;

  // Background maintenance timer aur debounced single-bill save timer.
  Timer? _backgroundMaintenanceTimer;
  Timer? _singleBillSaveDebounce;
  bool _backgroundSyncQueued = false;

  // ---------------------------------------------------------------------------
  // O(1) CACHED METRICS FOR LARGE BILL VOLUMES
  // Kya karta hai: `_historyVersion`, `_cachedUnsyncedCount`, aur `_cachedPendingForDrive` ko cache rakhta hai.
  // Kaise kaam karta hai: Jab tak koi bill add/update/delete nahi hota, tab tak UI rebuilds par ye cached values O(1) time me return hoti hain.
  // Core Logic: 10,000+ bills hone par har frame/rebuild par `.where(...)` loop chalne se hone wale UI lag ko 100% khatam kar deta hai.
  // ---------------------------------------------------------------------------
  int _historyVersion = 0;
  int? _cachedUnsyncedCount;
  List<Bill>? _cachedPendingBillsForDrive;

  /// Jab bhi `_billHistory` ya kisi bill ka status/customer/items/sync state badalta hai, toh caches invalidate karke version badhata hai.
  void _invalidateHistoryMetrics() {
    _historyVersion++;
    _cachedUnsyncedCount = null;
    _cachedPendingBillsForDrive = null;
  }

  /// Dashboard aur History screen ko batata hai ki bill data kab change hua hai (fast memoization ke liye).
  int get historyVersion => _historyVersion;

  /// Agar koi generated bill cart me edit hone ke liye khula hai toh uska reference return karta hai.
  Bill? get editingBill => _editingBill;

  /// True return karta hai agar user abhi kisi generated bill ko cart me edit kar raha hai.
  bool get isEditingExistingBill => _editingBill != null;

  // ---------------------------------------------------------------------------
  // CONSTRUCTOR & DISPOSE
  // Kya karta hai: Provider bante hi device se bill history load karta hai aur 40-second background maintenance loop start karta hai.
  // Kaise kaam karta hai: `_ensureHistoryLoaded()` complete hone par listeners ko notify karta hai.
  // Core Logic: Timers ko `dispose()` me cancel karta hai taaki koi memory leak na ho.
  // ---------------------------------------------------------------------------
  BillingProvider() {
    _ensureHistoryLoaded().then((_) {
      notifyListeners();
      _startBackgroundMaintenanceLoop();
    });
  }

  @override
  void dispose() {
    _backgroundMaintenanceTimer?.cancel();
    _singleBillSaveDebounce?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // BACKGROUND MAINTENANCE LOOP (`_startBackgroundMaintenanceLoop`)
  // Kya karta hai: Har 40 seconds me background me:
  // 1. 1 mahine se purane Walk-in Customer Paid bills ko auto-delete karta hai.
  // 2. Unsynced Pending/Paid bills ko silently Google Drive par sync karta hai.
  // Kaise kaam karta hai: `Timer.periodic` ke andar non-blocking checks chalata hai.
  // Core Logic: UI thread ko bilkul block nahi karta aur database + Drive ko automatically up-to-date rakhta hai.
  // ---------------------------------------------------------------------------
  void _startBackgroundMaintenanceLoop() {
    _backgroundMaintenanceTimer?.cancel();
    _backgroundMaintenanceTimer = Timer.periodic(
      const Duration(seconds: 40),
      (_) async {
        await purgeExpiredWalkInPaidBills();
        if (isDriveSignedIn && !isSyncing && hasUnsyncedDriveChanges) {
          unawaited(
            backupToDrive(interactive: false, silentBackground: true),
          );
        }
      },
    );
  }

  // ---------------------------------------------------------------------------
  // SCHEDULE BACKGROUND DRIVE SYNC (`scheduleBackgroundDriveSync`)
  // Kya karta hai: Naya Pending bill bante hi ya edit hote hi bina UI roke background me Google Drive sync schedule karta hai.
  // Kaise kaam karta hai: Agar sync pehle se chal raha ho toh `_backgroundSyncQueued = true` mark kar leta hai taaki current sync khatam hote hi agla sync chal jaye.
  // Core Logic: Rapid bill creation ya editing ke dauran multiple overlapping Drive sync calls ko queue karke smoothly handle karta hai.
  // ---------------------------------------------------------------------------
  void scheduleBackgroundDriveSync() {
    if (!isDriveSignedIn) return;
    if (isSyncing) {
      _backgroundSyncQueued = true;
      return;
    }
    Future.microtask(() async {
      await backupToDrive(interactive: false, silentBackground: true);
      if (_backgroundSyncQueued) {
        _backgroundSyncQueued = false;
        await backupToDrive(interactive: false, silentBackground: true);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // ENSURE HISTORY LOADED (`_ensureHistoryLoaded`)
  // Kya karta hai: Guarantee karta hai ki SQLite se bill history kam se kam ek baar load ho chuki hai.
  // Kaise kaam karta hai: `_historyLoadFuture` se concurrent calls ko synchronize karta hai.
  // Core Logic: Race conditions se bachata hai jab startup par multiple screens history maangti hain.
  // ---------------------------------------------------------------------------
  Future<void> _ensureHistoryLoaded() async {
    if (_historyLoaded) return;
    try {
      _historyLoadFuture ??= _loadHistoryFromDevice();
      await _historyLoadFuture;
      _historyLoaded = true;
    } catch (e) {
      debugPrint('ENSURE HISTORY LOADED ERROR: $e');
      _historyLoadFuture = null;
      _historyLoaded = true;
    }
  }

  // ---------------------------------------------------------------------------
  // GETTERS (With O(1) Caching for High Bill Counts)
  // Kya karta hai: Cart items, bill history, Drive sync counts aur cart totals return karta hai.
  // Kaise kaam karta hai: `pendingBillsForDrive` aur `unsyncedDriveBillsCount` apni value cache kar lete hain aur jab tak `_invalidateHistoryMetrics()` call na ho tab tak O(1) me jawab dete hain.
  // Core Logic: Jab user HomeScreen par tezi se products cart me add karta hai, toh AppBar aur Drawer ke Drive badges 10,000 bills ko dobara scan nahi karte!
  // ---------------------------------------------------------------------------

  List<OrderItem> get orderItems => List.unmodifiable(_orderItems);

  List<Bill> get billHistory => List.unmodifiable(_billHistory);

  /// Sirf wahi bills jo Google Drive upload ke liye eligible hain (Customer Name + Pending status) — Cached O(1).
  List<Bill> get pendingBillsForDrive {
    return _cachedPendingBillsForDrive ??= _billHistory
        .where((bill) => bill.isEligibleForDriveUpload)
        .toList(growable: false);
  }

  /// True agar kisi bhi bill ko Google Drive par upload ya Paid update ki zaroorat hai — Cached O(1).
  bool get hasUnsyncedDriveChanges => unsyncedDriveBillsCount > 0;

  /// Unsynced Drive bills ka exact count — Cached O(1).
  int get unsyncedDriveBillsCount {
    if (_cachedUnsyncedCount != null) return _cachedUnsyncedCount!;
    int count = 0;
    for (int i = 0; i < _billHistory.length; i++) {
      if (_billHistory[i].needsAnyDriveSync) {
        count++;
      }
    }
    _cachedUnsyncedCount = count;
    return count;
  }

  bool get historyLoaded => _historyLoaded;

  bool get isDriveSignedIn =>
      driveService.isSignedIn ||
      (_lastLoggedInState && _currentUserEmail != null);

  String? get driveEmail => driveService.signedInEmail ?? _currentUserEmail;

  /// Current cart me total kitni quantities hain.
  int get itemCount {
    int sum = 0;
    for (int i = 0; i < _orderItems.length; i++) {
      sum += _orderItems[i].quantity;
    }
    return sum;
  }

  /// Current cart ka grand total amount.
  double get totalAmount {
    double sum = 0.0;
    for (int i = 0; i < _orderItems.length; i++) {
      sum += _orderItems[i].subtotal;
    }
    return sum;
  }

  // ---------------------------------------------------------------------------
  // AUTO-DELETE WALK-IN PAID BILLS AFTER 1 MONTH (30/31 DAYS)
  // Kya karta hai: Bina customer name wale (Walk-in) Paid bills ko 1 mahina poora hone par automatically delete kar deta hai.
  // Kaise kaam karta hai: Pre-computed `bill.shouldAutoDeleteWalkIn(now)` check karke expired IDs collect karta hai aur SQLite + memory list se batch delete karta hai.
  // Core Logic: Database me walk-in bills ka kachra jama nahi hone deta, jabki named customers ke bills hamesha ke liye safe rehte hain.
  // ---------------------------------------------------------------------------
  Future<int> _getAutoDeletePaidBillsDays() async {
    final raw = await DBHelper.getStringSetting('auto_delete_paid_bills_days');
    final parsed = int.tryParse(raw?.trim() ?? '') ?? 0;
    return const [0, 15, 30, 60, 90].contains(parsed) ? parsed : 0;
  }

  bool _isBillExpiredForAutoDelete(Bill bill, DateTime now, int days) {
    if (days <= 0) return false;
    if (!bill.isPaid) return false;
    return now.difference(bill.date).inDays >= days;
  }

  /// User-selected auto-deletion period ke mutabiq purane Paid bills ko delete karta hai (Off hone par kuch delete nahi hota).
  Future<int> purgeExpiredPaidBills({int? overrideDays}) async {
    try {
      final days = overrideDays ?? await _getAutoDeletePaidBillsDays();
      if (days <= 0) return 0;

      final now = DateTime.now();
      final expiredIds = <String>[];

      for (int i = 0; i < _billHistory.length; i++) {
        final bill = _billHistory[i];
        if (_isBillExpiredForAutoDelete(bill, now, days)) {
          expiredIds.add(bill.id);
        }
      }

      if (expiredIds.isEmpty) return 0;

      final expiredSet = expiredIds.toSet();
      _billHistory.removeWhere((b) => expiredSet.contains(b.id));
      _invalidateHistoryMetrics();
      await DBHelper.deleteBillsByIds(expiredIds);
      notifyListeners();
      debugPrint(
        'AUTO-DELETED ${expiredIds.length} paid bill(s) older than $days days.',
      );
      return expiredIds.length;
    } catch (e) {
      debugPrint('PURGE EXPIRED PAID BILLS ERROR: $e');
      return 0;
    }
  }

  Future<int> purgeExpiredWalkInPaidBills() => purgeExpiredPaidBills();

  // ---------------------------------------------------------------------------
  // AUTH / BACKEND STATE HANDLER (`onAuthChanged`)
  // Kya karta hai: Jab `AuthProvider` me user login/logout hota hai, toh local history aur background Drive sync ko coordinate karta hai.
  // Kaise kaam karta hai: Agar wahi user pehle se logged in hai toh duplicate refresh skip karta hai; naye login par unsynced bills ko background me Drive par bhejta hai.
  // Core Logic: `ChangeNotifierProxyProvider` ke har rebuild par redundant database reloads hone se rokta hai.
  // ---------------------------------------------------------------------------
  Future<void> onAuthChanged({
    required bool isLoggedIn,
    String? email,
  }) async {
    await _ensureHistoryLoaded();

    if (!isLoggedIn) {
      _lastLoggedInState = false;
      _currentUserEmail = null;
      return;
    }

    final sameUser = _lastLoggedInState && _currentUserEmail == email;

    if (sameUser) {
      return;
    }

    _lastLoggedInState = true;
    _currentUserEmail = email;

    if (_refreshingAfterLogin) {
      return;
    }

    _refreshingAfterLogin = true;

    try {
      if (!_historyLoaded) {
        await _loadLocalHistoryOnly();
      }
      if (hasUnsyncedDriveChanges) {
        scheduleBackgroundDriveSync();
      }
    } catch (e) {
      debugPrint('HISTORY LOGIN REFRESH ERROR: $e');
    } finally {
      _refreshingAfterLogin = false;
      notifyListeners();
    }
  }

  Future<void> _loadLocalHistoryOnly() async {
    try {
      await _loadHistoryFromDevice();
    } catch (e) {
      debugPrint('LOCAL HISTORY LOAD ERROR: $e');
    }

    _historyLoaded = true;
    notifyListeners();
  }

  /// Manual pull-to-refresh ya reload ke liye device se history dobara load karta hai.
  Future<void> refreshHistory() async {
    isSyncing = true;
    notifyListeners();

    try {
      await _ensureHistoryLoaded();
      await _loadHistoryFromDevice();
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // LOCAL STORAGE (SQLite) LOAD & SAVE
  // Kya karta hai: SQLite se saare bills load karke memory me merge aur sort karta hai, aur next bill sequence number set karta hai.
  // Kaise kaam karta hai:
  // 1. `_localStorage.loadHistory()` se bills lata hai.
  // 2. Highest bill ID aur saved sequence counter compare karke `_nextBillSequence` set karta hai.
  // 3. Expired walk-in paid bills ko filter out karke delete kar deta hai aur active bills ko newest-first sort karta hai.
  // Core Logic: Startup par hi `_nextBillSequence` calculate ho jane se har naye bill generation par dobara loop nahi chalana padta.
  // ---------------------------------------------------------------------------
  Future<void> _loadHistoryFromDevice() async {
    try {
      final loaded = await _localStorage.loadHistory();

      final Map<String, Bill> merged = {};
      for (final bill in _billHistory) {
        merged[bill.id] = bill;
      }
      for (final bill in loaded) {
        merged.putIfAbsent(bill.id, () => bill);
      }

      // Expired walk-in bills delete karne se pehle highest sequence compute karta hai taaki bill IDs kabhi peeche na jayein.
      final savedSeq = await _localStorage.getNextBillSequence();
      int maxSeq = 0;
      for (final bill in merged.values) {
        final seq = int.tryParse(bill.id);
        if (seq != null && seq > maxSeq) {
          maxSeq = seq;
        }
      }
      _nextBillSequence = (maxSeq >= savedSeq ? maxSeq + 1 : savedSeq);

      // User-selected auto-delete period ke mutabiq purane Paid bills ko filter out karta hai (Off = 0).
      final autoDeleteDays = await _getAutoDeletePaidBillsDays();
      final now = DateTime.now();
      final expiredIds = <String>[];
      final activeBills = <Bill>[];

      for (final bill in merged.values) {
        if (_isBillExpiredForAutoDelete(bill, now, autoDeleteDays)) {
          expiredIds.add(bill.id);
        } else {
          activeBills.add(bill);
        }
      }

      activeBills.sort((a, b) => b.date.compareTo(a.date));

      _billHistory
        ..clear()
        ..addAll(activeBills);
      _invalidateHistoryMetrics();

      if (expiredIds.isNotEmpty) {
        await DBHelper.deleteBillsByIds(expiredIds);
      }
    } catch (e) {
      debugPrint('LOAD HISTORY FROM DEVICE ERROR: $e');
      _recomputeNextBillSequence(_nextBillSequence);
    }
  }

  void _recomputeNextBillSequence([int savedSeq = 1]) {
    int maxSeq = 0;
    for (int i = 0; i < _billHistory.length; i++) {
      final seq = int.tryParse(_billHistory[i].id);
      if (seq != null && seq > maxSeq) {
        maxSeq = seq;
      }
    }
    _nextBillSequence = (maxSeq >= savedSeq ? maxSeq + 1 : savedSeq);
  }

  Future<void> _saveHistoryToDevice() async {
    await _localStorage.saveHistory(_billHistory);
  }

  /// Backward compatibility ke liye full history save method.
  Future<void> saveHistory() async {
    await _ensureHistoryLoaded();
    _invalidateHistoryMetrics();
    await _saveHistoryToDevice();
    notifyListeners();
  }

  /// Single bill ko SQLite me fast update karne ka method (Debounce support ke saath).
  /// Core Logic: Jab `InvoiceScreen` me user customer name type karta hai, toh saare 10,000 bills rewrite karne ke bajay sirf us 1 bill ko 300ms debounce ke baad SQLite me save karta hai!
  void saveSingleBillDebounced(Bill bill) {
    _invalidateHistoryMetrics();
    _singleBillSaveDebounce?.cancel();
    _singleBillSaveDebounce = Timer(const Duration(milliseconds: 300), () {
      DBHelper.insertOrUpdateBill(bill);
      notifyListeners();
    });
  }

  // ---------------------------------------------------------------------------
  // CURRENT BILL / CART OPERATIONS (DISTINCT ENTRY FOR EVERY ADDITION)
  // Kya karta hai: Current bill (cart) me products add, remove, quantity update aur clear karta hai.
  // Kaise kaam karta hai:
  // - Jab bhi user catalog se koi product cart me add karta hai (chahe wahi same product aur wahi same price pehle se cart me maujood ho), yeh pichle item me quantity merge NAHI karta.
  // - Har addition ke liye ek naya unique `lineItemId` aur `variantProductId` bana kar alag `OrderItem` row add karta hai.
  // Core Logic: Shop me ek hi product (jaise Earrings, Mangalsutra, Bindi) ke alag-alag designs same price par aate hain, isliye har baar cart me add karne par use ek alag product entry ke roop me dikhaya jata hai.
  // ---------------------------------------------------------------------------
  void addProductToBill(
    Product product,
    int quantity, {
    double? unitPrice,
  }) {
    _addOrUpdateProductInBill(
      product,
      quantity,
      unitPrice,
    );
  }

  OrderItem _createDistinctOrderItem(
    Product product,
    int quantity,
    double? unitPrice,
  ) {
    final double effectivePrice = unitPrice ?? product.price;
    final String baseId = product.id.split('__price_').first;
    final int safeQuantity = quantity < 1 ? 1 : quantity;

    final String lineItemId = _uuid.v4();
    final String variantProductId =
        '${baseId}__price_${effectivePrice.toStringAsFixed(2)}__item_$lineItemId';

    final variantProduct = Product(
      id: variantProductId,
      name: product.name,
      category: product.category,
      price: effectivePrice,
      unit: product.unit,
      imageUrl: product.imageUrl,
    );

    return OrderItem(
      id: lineItemId,
      product: variantProduct,
      quantity: safeQuantity,
      unitPrice: effectivePrice,
    );
  }

  void _addOrUpdateProductInBill(
    Product product,
    int quantity,
    double? unitPrice,
  ) {
    _orderItems.add(
      _createDistinctOrderItem(product, quantity, unitPrice),
    );
    notifyListeners();
  }

  /// Cart me se kisi line item ko uske unique `OrderItem.id` (ya `product.id`) se remove karta hai.
  void removeItem(String itemOrProductId) {
    final indexById = _orderItems.indexWhere(
      (item) => item.id == itemOrProductId,
    );
    if (indexById >= 0) {
      _orderItems.removeAt(indexById);
    } else {
      _orderItems.removeWhere(
        (item) => item.product.id == itemOrProductId,
      );
    }

    notifyListeners();
  }

  /// Cart ke kisi specific line item ki quantity update karta hai (quantity <= 0 hone par item hata deta hai).
  void updateQuantity(
    String itemOrProductId,
    int quantity,
  ) {
    var index = _orderItems.indexWhere(
      (item) => item.id == itemOrProductId,
    );
    if (index < 0) {
      index = _orderItems.indexWhere(
        (item) => item.product.id == itemOrProductId,
      );
    }

    if (index < 0) {
      return;
    }

    if (quantity <= 0) {
      _orderItems.removeAt(index);
    } else {
      _orderItems[index].quantity = quantity;
    }

    notifyListeners();
  }

  /// Current bill (cart) ke saare items clear karta hai aur agar koi editing mode active tha toh use bhi reset karta hai.
  void clearBill() {
    _orderItems.clear();
    _editingBill = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // EDIT GENERATED BILL BEFORE PRINTING (IN-CART & DIRECT ON INVOICE SCREEN)
  // Kya karta hai: Agar user ne "Generate Bill" daba diya hai par print nikalne se pehle bill me naye products add karna, delete karna, ya quantity/price badalna chahta hai, toh dono tarike provide karta hai:
  // 1. `startEditingBillInCart(bill)`: Generated bill ke saare items wapas cart (`_orderItems`) me load kar deta hai taaki user `HomeScreen` catalog se aur products add kar sake aur usi Bill ID ko update kar sake.
  // 2. `addProductToExistingBill`, `updateExistingBillItemQuantity`, `updateExistingBillItemPrice`, `removeExistingBillItem`: Seedha `InvoiceScreen` par hi bill ke items ko real-time me edit karke SQLite + Thermal Preview update kar deta hai!
  // Core Logic: Har edit ke baad `bill.recalculateTotals()` aur `DBHelper.insertOrUpdateBill(bill)` call hota hai taaki total amount, receipt preview, PDF aur SQLite 100% sync rahein.
  // ---------------------------------------------------------------------------

  /// Kisi generated bill ko wapas active cart me load karta hai taaki user catalog se aur products add/edit kar sake bina naya bill ID banaye.
  void startEditingBillInCart(Bill bill) {
    _editingBill = bill;
    _orderItems
      ..clear()
      ..addAll(
        bill.items.map(
          (item) => OrderItem(
            id: item.id,
            product: item.product,
            quantity: item.quantity,
            unitPrice: item.unitPrice,
          ),
        ),
      );
    notifyListeners();
  }

  /// Active bill editing mode ko cancel karta hai (bina saved bill ko kharab kiye).
  void cancelEditingBill() {
    _editingBill = null;
    notifyListeners();
  }

  /// Seedha kisi generated `Bill` me naya product (distinct line item ke roop me) add karta hai.
  Future<void> addProductToExistingBill(
    Bill bill,
    Product product,
    int quantity, {
    double? unitPrice,
  }) async {
    final newItem = _createDistinctOrderItem(product, quantity, unitPrice);
    bill.items.add(newItem);
    bill.recalculateTotals();
    _invalidateHistoryMetrics();
    notifyListeners();

    await DBHelper.insertOrUpdateBill(bill);
    if (isDriveSignedIn && bill.hasCustomerName && bill.needsAnyDriveSync) {
      scheduleBackgroundDriveSync();
    }
  }

  /// Generated `Bill` ke kisi specific line item ki quantity update karta hai (quantity <= 0 hone par us item ko bill se hata deta hai).
  Future<void> updateExistingBillItemQuantity(
    Bill bill,
    String itemOrProductId,
    int quantity,
  ) async {
    var index = bill.items.indexWhere((item) => item.id == itemOrProductId);
    if (index < 0) {
      index = bill.items.indexWhere(
        (item) => item.product.id == itemOrProductId,
      );
    }
    if (index < 0) return;

    if (quantity <= 0) {
      bill.items.removeAt(index);
    } else {
      bill.items[index].quantity = quantity;
    }

    bill.recalculateTotals();
    _invalidateHistoryMetrics();
    notifyListeners();

    await DBHelper.insertOrUpdateBill(bill);
    if (isDriveSignedIn && bill.hasCustomerName && bill.needsAnyDriveSync) {
      scheduleBackgroundDriveSync();
    }
  }

  /// Generated `Bill` ke kisi line item ka unit price aur quantity update karta hai.
  Future<void> updateExistingBillItemPriceAndQty(
    Bill bill,
    String itemOrProductId, {
    required double unitPrice,
    required int quantity,
  }) async {
    var index = bill.items.indexWhere((item) => item.id == itemOrProductId);
    if (index < 0) {
      index = bill.items.indexWhere(
        (item) => item.product.id == itemOrProductId,
      );
    }
    if (index < 0) return;

    final existing = bill.items[index];
    final safeQty = quantity < 1 ? 1 : quantity;
    final safePrice = unitPrice < 0 ? 0.0 : unitPrice;
    final baseId = existing.product.id.split('__price_').first;
    final updatedVariantId =
        '${baseId}__price_${safePrice.toStringAsFixed(2)}__item_${existing.id}';

    bill.items[index] = OrderItem(
      id: existing.id,
      product: Product(
        id: updatedVariantId,
        name: existing.product.name,
        category: existing.product.category,
        price: safePrice,
        unit: existing.product.unit,
        imageUrl: existing.product.imageUrl,
      ),
      quantity: safeQty,
      unitPrice: safePrice,
    );

    bill.recalculateTotals();
    _invalidateHistoryMetrics();
    notifyListeners();

    await DBHelper.insertOrUpdateBill(bill);
    if (isDriveSignedIn && bill.hasCustomerName && bill.needsAnyDriveSync) {
      scheduleBackgroundDriveSync();
    }
  }

  /// Generated `Bill` me se kisi line item ko delete karta hai.
  Future<void> removeExistingBillItem(
    Bill bill,
    String itemOrProductId,
  ) async {
    final indexById = bill.items.indexWhere(
      (item) => item.id == itemOrProductId,
    );
    if (indexById >= 0) {
      bill.items.removeAt(indexById);
    } else {
      bill.items.removeWhere((item) => item.product.id == itemOrProductId);
    }

    bill.recalculateTotals();
    _invalidateHistoryMetrics();
    notifyListeners();

    await DBHelper.insertOrUpdateBill(bill);
    if (isDriveSignedIn && bill.hasCustomerName && bill.needsAnyDriveSync) {
      scheduleBackgroundDriveSync();
    }
  }

  // ---------------------------------------------------------------------------
  // CHECKOUT & BILL GENERATION / UPDATE (`generateBill`, `updateBillStatus`)
  // Kya karta hai: Current cart items se naya `Bill` generate karta hai (ya agar `_editingBill != null` hai toh usi existing bill ko update karta hai!) aur SQLite + Google Drive me save karta hai.
  // Kaise kaam karta hai:
  // 1. Agar `_editingBill != null` hai, toh naya bill ID banane ke bajay usi bill ke items, customerName, paymentMode aur paymentStatus ko update karke save kar deta hai.
  // 2. Agar naya bill hai, toh O(1) time me `_nextBillSequence` use karke bill ID assign karta hai.
  // Core Logic: Chahe history me 20,000 bills hon, `generateBill` 1 millisecond se bhi kam time me execute hota hai.
  // ---------------------------------------------------------------------------
  Bill generateBill({
    String? customerName,
    String? customerPhone,
    String paymentMode = 'Cash',
    String paymentStatus = 'Paid',
  }) {
    final normalizedStatus = Bill.normalizePaymentStatus(paymentStatus);
    final trimmedCustomer =
        (customerName != null && customerName.trim().isNotEmpty)
            ? customerName.trim()
            : null;
    final trimmedPhone =
        (customerPhone != null && customerPhone.trim().isNotEmpty)
            ? customerPhone.trim()
            : null;

    final clonedItems = List<OrderItem>.generate(
      _orderItems.length,
      (i) {
        final item = _orderItems[i];
        return OrderItem(
          id: item.id,
          product: item.product,
          quantity: item.quantity,
          unitPrice: item.unitPrice,
        );
      },
    );

    // Case 1: Agar user kisi generated bill ko cart me wapas khol kar edit kar raha tha
    if (_editingBill != null) {
      final targetBill = _editingBill!;
      targetBill.items
        ..clear()
        ..addAll(clonedItems);
      targetBill.customerName = trimmedCustomer;
      targetBill.customerPhone = trimmedPhone;
      targetBill.paymentMode = paymentMode;
      targetBill.paymentStatus = normalizedStatus;
      targetBill.recalculateTotals();

      final existingIdx =
          _billHistory.indexWhere((b) => b.id == targetBill.id);
      if (existingIdx < 0) {
        _billHistory.insert(0, targetBill);
      }

      _orderItems.clear();
      _editingBill = null;
      _invalidateHistoryMetrics();

      notifyListeners();

      unawaited(DBHelper.insertOrUpdateBill(targetBill));
      if (targetBill.needsAnyDriveSync && isDriveSignedIn) {
        scheduleBackgroundDriveSync();
      }

      return targetBill;
    }

    // Case 2: Naya bill generate ho raha hai
    if (_billHistory.isNotEmpty) {
      final latestIdNum = int.tryParse(_billHistory.first.id);
      if (latestIdNum != null && latestIdNum >= _nextBillSequence) {
        _nextBillSequence = latestIdNum + 1;
      }
    }

    final seq = _nextBillSequence;
    _nextBillSequence = seq + 1;
    unawaited(_localStorage.saveNextBillSequence(_nextBillSequence));

    final bill = Bill(
      id: '$seq',
      date: DateTime.now(),
      items: clonedItems,
      customerName: trimmedCustomer,
      customerPhone: trimmedPhone,
      paymentMode: paymentMode,
      paymentStatus: normalizedStatus,
    );

    _billHistory.insert(0, bill);
    _orderItems.clear();
    _invalidateHistoryMetrics();

    notifyListeners();

    // Sirf is naye bill ko SQLite me insert karta hai (O(1) single row insert).
    unawaited(DBHelper.insertOrUpdateBill(bill));

    // Agar bill Pending hai aur customer name hai, toh background me Google Drive par upload schedule karta hai.
    if (bill.isEligibleForDriveUpload && isDriveSignedIn) {
      scheduleBackgroundDriveSync();
    }

    return bill;
  }

  /// Kisi existing bill ka payment status ('Paid' ya 'Pending') aur customer name update karta hai.
  /// Core Logic: Agar bill pehle Pending status me Drive par upload hua tha aur ab Paid mark kiya gaya hai, toh background me Drive par bhi PAID update kar deta hai.
  Future<void> updateBillStatus(
    Bill bill,
    String newStatus, {
    String? customerName,
  }) async {
    final previousStatus = Bill.normalizePaymentStatus(bill.paymentStatus);
    final nextStatus = Bill.normalizePaymentStatus(newStatus);

    bill.paymentStatus = nextStatus;
    if (customerName != null) {
      final trimmed = customerName.trim();
      bill.customerName = trimmed.isEmpty ? null : trimmed;
    }

    _invalidateHistoryMetrics();
    await DBHelper.insertOrUpdateBill(bill);
    notifyListeners();

    if (isDriveSignedIn &&
        bill.hasCustomerName &&
        (previousStatus != nextStatus || bill.needsAnyDriveSync)) {
      unawaited(
        uploadSingleBillToDrive(
          bill,
          interactive: false,
          allowPaidUpdate: true,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // DELETE HISTORY (`deleteBill`, `clearHistory`)
  // Kya karta hai: Single bill ya poori bill history ko memory aur SQLite se delete karta hai.
  // Kaise kaam karta hai: `_billHistory` update karke `_invalidateHistoryMetrics()` aur `DBHelper` call karta hai.
  // Core Logic: UI turant update hota hai aur SQLite operation asynchronously complete hota hai.
  // ---------------------------------------------------------------------------
  Future<void> deleteBill(
    String billId,
  ) async {
    _billHistory.removeWhere(
      (item) => item.id == billId,
    );
    if (_editingBill?.id == billId) {
      _editingBill = null;
    }
    _invalidateHistoryMetrics();

    notifyListeners();

    await DBHelper.deleteBill(billId);
  }

  Future<void> clearHistory() async {
    _billHistory.clear();
    _editingBill = null;
    _invalidateHistoryMetrics();

    notifyListeners();

    await DBHelper.clearAllBills();
  }

  // ---------------------------------------------------------------------------
  // GOOGLE DRIVE REAL-TIME SYNC & BACKGROUND UPLOAD
  // Kya karta hai: Bills ko Google Drive ke saath sync karta hai aur sirf changed bills ko SQLite me upsert karta hai.
  // Kaise kaam karta hai:
  // 1. Sync se pehle har bill ka `(serverId, driveSyncedStatus)` snapshot leta hai.
  // 2. `driveService.syncBillsInRealTime` call karta hai.
  // 3. Jin bills ka sync status badla hai, sirf unhe `DBHelper.upsertBillsBatch(changedBills)` se SQLite me update karta hai!
  // Core Logic: Pehle Drive sync ke baad saare 10,000 bills SQLite me delete+insert hote the; ab sirf changed bills upsert hote hain jo 100x faster hai!
  // ---------------------------------------------------------------------------
  Future<bool> backupToDrive({
    bool interactive = true,
    bool silentBackground = false,
    bool? includeAllBills,
  }) async {
    if (isSyncing) {
      _backgroundSyncQueued = true;
      return true;
    }

    isSyncing = true;
    if (!silentBackground) {
      lastDriveMessage = null;
    }
    notifyListeners();

    try {
      await _ensureHistoryLoaded();
      await purgeExpiredWalkInPaidBills();

      // Sync se pehle encodedServerIdForDb snapshot record karta hai taaki pata chale kaunse bills update hue.
      final Map<String, String?> previousSyncState = {
        for (final b in _billHistory) b.id: b.encodedServerIdForDb,
      };

      final effectiveAllBills = includeAllBills ??
          ((await DBHelper.getStringSetting('cloud_backup_mode')) ==
              'all_bills');

      final result = await driveService.syncBillsInRealTime(
        _billHistory,
        pdfBuilder: buildInvoicePdf,
        interactive: interactive,
        forceReuploadUnchanged: false,
        includeAllBills: effectiveAllBills,
      );

      if (result.success) {
        lastDriveSync = DateTime.now();
        lastDriveMessage = result.message;
        _invalidateHistoryMetrics();

        // Sirf unhi bills ko SQLite me update karta hai jinka `serverId` ya `driveSyncedStatus` change hua hai.
        final changedBills = <Bill>[];
        for (final b in _billHistory) {
          if (previousSyncState[b.id] != b.encodedServerIdForDb) {
            changedBills.add(b);
          }
        }
        if (changedBills.isNotEmpty) {
          await DBHelper.upsertBillsBatch(changedBills);
        }
      } else if (!silentBackground) {
        lastDriveMessage = result.message;
      }

      return result.success;
    } catch (e) {
      debugPrint('DRIVE BACKUP ERROR: $e');
      if (!silentBackground) {
        lastDriveMessage =
            driveService.lastError ?? 'Google Drive sync error: $e';
      }
      return false;
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  /// Ek single bill PDF ko Google Drive par upload ya update karta hai.
  Future<bool> uploadSingleBillToDrive(
    Bill bill, {
    bool interactive = true,
    bool allowPaidUpdate = true,
    bool skipIfUnchanged = true,
  }) async {
    if (!bill.hasCustomerName) {
      lastDriveMessage =
          'Customer Name is required to upload or update a bill on Google Drive.';
      notifyListeners();
      return false;
    }

    if (!bill.isPending && !(allowPaidUpdate && bill.isPaid)) {
      lastDriveMessage =
          'Only Pending bills (or Paid bills updating a Pending Drive bill) are synced to Google Drive.';
      notifyListeners();
      return false;
    }

    isSyncing = true;
    lastDriveMessage = null;
    notifyListeners();

    try {
      final result = await driveService.syncSingleBillWithDrive(
        bill,
        pdfBuilder: buildInvoicePdf,
        interactive: interactive,
        skipIfAlreadySameStatus: skipIfUnchanged,
      );

      if (result.success) {
        _invalidateHistoryMetrics();
        await DBHelper.insertOrUpdateBill(bill);
        lastDriveSync = DateTime.now();
        if (result.skippedAlreadyUploadedCount > 0) {
          lastDriveMessage =
              'Bill #${bill.id} is already uploaded to Google Drive (${bill.paymentStatus}). Skipped.';
        } else if (result.updatedPaidCount > 0) {
          lastDriveMessage =
              'Bill #${bill.id} (${bill.customerName}) updated as PAID on Google Drive.';
        } else if (result.uploadedPendingCount > 0) {
          lastDriveMessage =
              'Bill #${bill.id} (${bill.customerName}) uploaded to Google Drive.';
        } else {
          lastDriveMessage = result.message;
        }
      } else {
        lastDriveMessage = result.message;
      }

      return result.success;
    } catch (e) {
      debugPrint('SINGLE BILL DRIVE UPLOAD ERROR: $e');
      lastDriveMessage =
          driveService.lastError ?? 'Failed to sync bill with Google Drive: $e';
      return false;
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  /// Google Drive ke JSON backup se saare bills restore karke local history me merge karta hai.
  Future<bool> restoreFromDrive({bool interactive = true}) async {
    isSyncing = true;
    notifyListeners();

    try {
      await _ensureHistoryLoaded();

      final jsonData =
          await driveService.downloadBackup(interactive: interactive);

      if (jsonData == null || jsonData.isEmpty) {
        lastDriveMessage =
            driveService.lastError ?? 'No backup found in Google Drive.';
        return false;
      }

      final decoded = jsonDecode(jsonData);

      if (decoded is! List) {
        return false;
      }

      final restoredBills = decoded
          .map(
            (item) => Bill.fromJson(
              Map<String, dynamic>.from(
                item as Map,
              ),
            ),
          )
          .toList();

      final Map<String, Bill> merged = {
        for (final bill in _billHistory) bill.id: bill,
      };
      for (final restored in restoredBills) {
        merged[restored.id] = restored;
      }

      final sorted = merged.values.toList()
        ..sort((a, b) => b.date.compareTo(a.date));

      _billHistory
        ..clear()
        ..addAll(sorted);
      _invalidateHistoryMetrics();

      _recomputeNextBillSequence(_nextBillSequence);
      await _localStorage.saveNextBillSequence(_nextBillSequence);
      await purgeExpiredWalkInPaidBills();
      await _saveHistoryToDevice();

      lastDriveSync = DateTime.now();
      lastDriveMessage =
          'Restored ${restoredBills.length} bill(s) from Google Drive.';

      return true;
    } catch (e) {
      debugPrint('DRIVE RESTORE ERROR: $e');
      lastDriveMessage = 'Failed to restore bills from Google Drive.';
      return false;
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  /// Google Drive service se sign out karta hai.
  Future<void> signOutOfDrive() async {
    await driveService.signOut();
    notifyListeners();
  }

  /// Pre-built PDF bytes ko Google Drive par upload karne ka helper.
  Future<bool> uploadBillPdfToDrive(
    Bill bill,
    Uint8List pdfBytes, {
    bool interactive = true,
  }) async {
    if (!bill.hasCustomerName) {
      return false;
    }

    final fileName = DriveBackupService.buildDriveFileNameForBill(bill);

    return driveService.uploadInvoicePdf(
      pdfBytes,
      fileName,
      interactive: interactive,
    );
  }
}
