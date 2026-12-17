// =============================================================================
// HOME SCREEN (`screens/home_screen.dart`)
// Kya karta hai: App ka main POS billing workspace hai jahan Product Catalog, Search + Quick-Add, Category filter chips, Side-by-Side Current Bill pane (tablets/big screens ke liye), Navigation Drawer, aur Bottom Navigation Bar hota hai.
// Kaise kaam karta hai:
// 1. Pre-computed lowercase fields (`nameLower`, `categoryLower`) se product catalog ko 0ms me filter karta hai.
// 2. Har `ProductCard` ko `RepaintBoundary` aur `ValueKey` ke saath render karta hai taaki scrolling aur cart updates par unnecessary repaints na hon.
// 3. Edit Generated Bill Support: Agar user `InvoiceScreen` se kisi generated bill ko edit karne ke liye wapas catalog me aaya hai (`billing.editingBill != null`), toh Customer Name, Mode, aur Status pre-fill karta hai aur usi bill ko update karta hai.
// Core Logic: Responsive `LayoutBuilder` ke zariye compact phones par single-column + FloatingActionButton dikhata hai, aur tablets/big screens par split-view (Catalog + Live Bill Preview) dikhata hai.
// =============================================================================

import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../providers/product_provider.dart';
import '../providers/billing_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/cloud_restore_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/db_helper.dart';
import '../services/drive_backup_service.dart';
import '../services/contact_picker_helper.dart';
import '../services/product_image_search_service.dart';

import '../widgets/product_card.dart';
import '../widgets/order_item_card.dart';
import '../widgets/price_entry_dialog.dart';

import 'bill_screen.dart';
import 'dashboard_screen.dart';
import 'invoice_screen.dart';
import 'history_screen.dart';
import 'product_management_screen.dart';
import 'printer_settings_screen.dart';
import 'app_guide_screen.dart';
import 'business_details_screen.dart';
import 'settings_screen.dart';
import '../utils/responsive_layout.dart';
import 'bulk_add_products_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Static UUID aur Currency Formatters taaki har build par naye objects na banein.
  static const Uuid _uuid = Uuid();
  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );
  static final NumberFormat _compactMoneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerPhoneController = TextEditingController();

  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedPaymentMode = 'Cash';
  // App me sirf 2 payment status options hain: 'Paid' aur 'Pending'.
  String _selectedPaymentStatus = 'Paid';
  // Adjustable split ratio for tablets/big screens and mobile landscape.
  double? _splitRatio;
  bool _isQuickAdding = false;
  int _lastHandledRestoreNonce = 0;

  // Keys for interactive first-time / Settings-triggered live button tour
  final GlobalKey _menuButtonKey = GlobalKey();
  final GlobalKey _searchBarKey = GlobalKey();
  final GlobalKey _dashboardIconKey = GlobalKey();
  final GlobalKey _syncIconKey = GlobalKey();
  final GlobalKey _productsTabKey = GlobalKey();
  final GlobalKey _historyTabKey = GlobalKey();
  final GlobalKey _settingsTabKey = GlobalKey();
  OverlayEntry? _tourOverlay;

  // ---------------------------------------------------------------------------
  // INIT STATE & DISPOSE
  // Kya karta hai: Agar koi existing bill edit hone ke liye cart me khula hai (`editingBill != null`), toh uska customer name, payment mode aur status pre-fill karta hai.
  // ---------------------------------------------------------------------------
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final editing = context.read<BillingProvider>().editingBill;
      if (editing != null) {
        setState(() {
          _customerNameController.text = editing.customerName ?? '';
          _customerPhoneController.text = editing.customerPhone ?? '';
          _selectedPaymentMode = editing.paymentMode;
          _selectedPaymentStatus = editing.paymentStatus;
        });
      } else {
        _checkAndShowFirstTimeGuide();
      }
    });
  }

  Future<void> _checkAndShowFirstTimeGuide() async {
    try {
      // Agar user ne login popup se background cloud restore start kiya hai, toh blank Business Details screen force na karein (backup se fetch ho raha hai).
      final isRestoringInBg = context.read<CloudRestoreProvider>().isRestoring;
      if (isRestoringInBg) return;

      // 1. Mandatory first-time Business Details setup
      final businessDone =
          await DBHelper.getStringSetting('business_setup_completed');
      if (businessDone != '1' && mounted) {
        await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => const BusinessDetailsScreen(isFirstTimeSetup: true),
          ),
        );
      }

      if (!mounted) return;

      // 2. First-time interactive App Guide & Live Tour
      final guideDone = await DBHelper.getStringSetting('app_guide_completed');
      if (guideDone == '1' || !mounted) return;
      final result = await Navigator.push<AppGuideResult>(
        context,
        MaterialPageRoute(
          builder: (_) => const AppGuideScreen(isFirstLaunch: true),
        ),
      );
      await DBHelper.setStringSetting('app_guide_completed', '1');
      if (result == AppGuideResult.startLiveTour && mounted) {
        _startSpotlightTour();
      }
    } catch (e) {
      debugPrint('First-time onboarding check error: $e');
    }
  }

  void _startSpotlightTour() {
    _tourOverlay?.remove();
    _tourOverlay = null;
    final steps = <SpotlightStep>[
      SpotlightStep(
        targetKey: _menuButtonKey,
        title: 'Navigation Menu',
        description:
            'Tap these three lines anytime to open the side drawer for Google Sign-In, Drive Sync, Printer Settings, and Dark Mode.',
      ),
      SpotlightStep(
        targetKey: _searchBarKey,
        title: 'Search & Quick-Add',
        description:
            'Search products by name or category. If an item is not in your catalog yet, type its name to quick-add it directly.',
      ),
      SpotlightStep(
        targetKey: _dashboardIconKey,
        title: 'Sales Dashboard',
        description:
            'View today, weekly, and monthly sales totals, top-selling products, and pending dues.',
      ),
      SpotlightStep(
        targetKey: _syncIconKey,
        title: 'Google Drive Sync',
        description:
            'Back up your pending and paid invoice PDFs safely to your Google Drive in one tap.',
      ),
      SpotlightStep(
        targetKey: _productsTabKey,
        title: 'Products & Bulk Add',
        description:
            'Add single products with optional web/gallery images, or use Bulk Add to add many products at once.',
      ),
      SpotlightStep(
        targetKey: _historyTabKey,
        title: 'Bill History',
        description:
            'Search past bills, edit items, mark pending bills as paid, reprint receipts, or share A4 PDFs.',
      ),
      SpotlightStep(
        targetKey: _settingsTabKey,
        title: 'Shop Settings & Guide',
        description:
            'Customize your Shop Logo, Business Details, UPI ID for QR billing, Auto Web Images, and replay this guide anytime.',
      ),
    ];

    _tourOverlay = OverlayEntry(
      builder: (_) => HomeSpotlightTourOverlay(
        steps: steps,
        onFinish: () {
          _tourOverlay?.remove();
          _tourOverlay = null;
        },
      ),
    );
    Overlay.of(context).insert(_tourOverlay!);
  }

  @override
  void dispose() {
    _tourOverlay?.remove();
    _tourOverlay = null;
    _searchController.dispose();
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    super.dispose();
  }

  // ============================================================
  // ADD PRODUCT TO BILL (`_addToOrder`)
  // Kya karta hai: Product card par tap hone par `showPriceEntryDialog` kholta hai aur chune gaye price + quantity ke saath item ko current bill me add karta hai.
  // Kaise kaam karta hai: `BillingProvider.addProductToBill` call karta hai aur floating confirmation SnackBar dikhata hai.
  // Core Logic: Same product aur same price hone par bhi har addition ko alag design/item ke roop me add karta hai.
  // ============================================================

  Future<void> _addToOrder(Product product) async {
    final inventoryEnabled =
        context.read<ShopSettingsProvider>().inventoryManagementEnabled;
    final billingProv = context.read<BillingProvider>();
    final int totalStock = product.stockQuantity ?? 0;
    final String catalogId = product.id.split('__price_').first;
    final int inCartQty = billingProv.orderItems
        .where((i) => i.product.id.split('__price_').first == catalogId)
        .fold<int>(0, (sum, i) => sum + i.quantity);
    final int origEditQty = billingProv.editingBill?.items
            .where((i) => i.product.id.split('__price_').first == catalogId)
            .fold<int>(0, (sum, i) => sum + i.quantity) ??
        0;
    final int remainingStock = (totalStock + origEditQty) - inCartQty;

    if (inventoryEnabled && remainingStock <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            totalStock <= 0
                ? '"${product.name}" is out of stock. Update stock in Products or turn off Inventory Management.'
                : 'All available stock ($totalStock) for "${product.name}" is already in the current bill.',
          ),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final result = await showPriceEntryDialog(
      context,
      product,
    );

    if (result == null || !mounted) return;

    if (inventoryEnabled && result.quantity > remainingStock) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Only $remainingStock ${product.unit} available in stock for "${product.name}".',
          ),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    billingProv.addProductToBill(
          product,
          result.quantity,
          unitPrice: result.price,
        );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${product.name} (${result.quantity} ${product.unit}) added to bill',
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ============================================================
  // QUICK-ADD FROM SEARCH BAR (`_quickAddFromSearch`)
  // Kya karta hai: Agar search kiya gaya product catalog me na mile, toh turant naya product catalog me save karke current bill me bhi add kar deta hai!
  // Kaise kaam karta hai: Selected category (ya `'General'`) ke saath temporary product banata hai, keypad dialog se price/qty leta hai, aur `ProductProvider` + `BillingProvider` dono me add karta hai.
  // Core Logic: Billing ke waqt naye product ke liye alag screen par jane ka time bachata hai.
  // ============================================================

  Future<void> _attachQuickAddImageInBackground(
    ProductProvider productProvider,
    Product savedProduct,
  ) async {
    try {
      final url = await ProductImageSearchService.searchProductImageUrl(
        savedProduct.name,
      );
      if (url == null || url.trim().isEmpty) return;
      final latest = productProvider.getById(savedProduct.id) ?? savedProduct;
      if (latest.imageUrl.trim().isNotEmpty) return;
      await productProvider.updateProduct(latest.copyWith(imageUrl: url.trim()));
    } catch (_) {}
  }

  Future<void> _quickAddFromSearch(String rawSearchTerm) async {
    final trimmedName = rawSearchTerm.trim();
    if (trimmedName.isEmpty || _isQuickAdding) return;
    _isQuickAdding = true;

    try {
      FocusScope.of(context).unfocus();

      final productProvider = context.read<ProductProvider>();
      final shopSettings = context.read<ShopSettingsProvider>();
      final categories = productProvider.categories;
      final effectiveCategory =
          (_selectedCategory != 'All' && categories.contains(_selectedCategory))
              ? _selectedCategory
              : 'General';

      final tempProduct = Product(
        id: _uuid.v4(),
        name: trimmedName,
        category: effectiveCategory,
        price: 0,
        unit: 'pcs',
        imageUrl: '',
      );

      final result = await showPriceEntryDialog(
        context,
        tempProduct,
      );

      if (result == null || !mounted) return;

      final newProduct = Product(
        id: tempProduct.id,
        name: trimmedName,
        category: effectiveCategory,
        price: result.price,
        unit: tempProduct.unit,
        imageUrl: '',
        stockQuantity:
            shopSettings.inventoryManagementEnabled ? result.quantity : null,
      );

      await productProvider.addProduct(newProduct);
      if (!mounted) return;

      context.read<BillingProvider>().addProductToBill(
            newProduct,
            result.quantity,
            unitPrice: result.price,
          );

      if (shopSettings.autoWebImageSearch) {
        _attachQuickAddImageInBackground(productProvider, newProduct);
      }

      setState(() {
        _searchController.clear();
        _searchQuery = '';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${newProduct.name} (${result.quantity} ${newProduct.unit}) added to bill',
                ),
              ),
            ],
          ),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      _isQuickAdding = false;
    }
  }

  // ============================================================
  // SIGN OUT (MANUAL ONLY)
  // Kya karta hai: Navigation drawer se manual Google Sign-Out execute karta hai.
  // ============================================================

  Future<void> _signOut() async {
    Navigator.pop(context);

    await context.read<AuthProvider>().logout();

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Successfully signed out')),
    );
  }

  // ============================================================
  // NAVIGATION HELPERS
  // Kya karta hai: BillScreen, DashboardScreen, HistoryScreen, ProductManagementScreen aur PrinterSettingsScreen open karta hai.
  // ============================================================

  void _openBill() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const BillScreen(),
      ),
    );
  }

  void _openDashboard() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const DashboardScreen(),
      ),
    );
  }

  void _openHistory() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const HistoryScreen(),
      ),
    );
  }

  void _openProductManagement() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const ProductManagementScreen(),
      ),
    );
  }

  Future<void> _openSettings() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const SettingsScreen(),
      ),
    );
    if (result == 'start_live_tour' && mounted) {
      _startSpotlightTour();
    }
  }

  Future<void> _openBulkAdd() async {
    final added = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (_) => const BulkAddProductsScreen(),
      ),
    );
    if (added != null && added > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$added products added to catalog'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _printer() {
    Navigator.pop(context);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const PrinterSettingsScreen(),
      ),
    );
  }

  // ============================================================
  // GOOGLE DRIVE REAL-TIME BACKGROUND SYNC (`_backupToDrive`)
  // Kya karta hai: AppBar ya Drawer se Google Drive sync start karta hai aur result SnackBar me dikhata hai.
  // ============================================================

  Future<void> _pickContactForSplitPane() async {
    if (!ContactPickerHelper.isSupported) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select from Contacts is available on Android and iOS devices.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    try {
      final picked = await ContactPickerHelper.pickContact();
      if (picked == null || !mounted) return;
      setState(() {
        _customerPhoneController.text = picked.phone;
        if (_customerNameController.text.trim().isEmpty &&
            picked.name != null &&
            picked.name!.isNotEmpty) {
          _customerNameController.text = picked.name!;
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _backupToDrive({bool closeDrawer = true}) async {
    if (closeDrawer) {
      Navigator.pop(context);
    }

    final shopSettings = context.read<ShopSettingsProvider>();
    final selectedMode = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Choose Cloud Backup Mode',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Select which bills to sync to Google Drive:',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.pending_actions_rounded),
                title: const Text(
                  'Backup Only Pending Bills',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Syncs pending customer bills and updates them when paid',
                  style: TextStyle(fontSize: 12),
                ),
                trailing: !shopSettings.backupAllBillsMode
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.pop(ctx, 'pending_only'),
              ),
              const SizedBox(height: 6),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.cloud_upload_outlined),
                title: const Text(
                  'Backup All Bills',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Syncs both Paid and Pending bills to Google Drive',
                  style: TextStyle(fontSize: 12),
                ),
                trailing: shopSettings.backupAllBillsMode
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.pop(ctx, 'all_bills'),
              ),
            ],
          ),
        ),
      ),
    );

    if (selectedMode == null || !mounted) return;
    await shopSettings.setCloudBackupMode(selectedMode);
    if (!mounted) return;
    final includeAll = selectedMode == 'all_bills';
    final billing = context.read<BillingProvider>();
    final messenger = ScaffoldMessenger.of(context);

    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Syncing bills with Google Drive in background (checking existing bills)...',
        ),
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );

    billing.backupToDrive(interactive: true, includeAllBills: includeAll).then((success) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            billing.lastDriveMessage ??
                (success
                    ? 'Google Drive sync completed!'
                    : 'Google Drive sync failed.'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    });
  }

  // ============================================================
  // PRODUCT CATALOG PANE (`_productPane`)
  // Kya karta hai: Search bar, horizontal category chips, aur responsive `SliverGrid` me product cards render karta hai.
  // Kaise kaam karta hai: Pre-computed `product.categoryLower` aur `product.nameLower` se fast filtering karta hai aur har `ProductCard` ko `RepaintBoundary` me wrap karta hai.
  // Core Logic: `SliverLayoutBuilder` screen width ke hisaab se 2, 3, 4, ya 5 columns ka grid automatically banata hai.
  // ============================================================

  Widget get _productPane {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final productProvider = context.watch<ProductProvider>();
    final categories = productProvider.categories;
    final effectiveCategory =
        categories.contains(_selectedCategory) ? _selectedCategory : 'All';
    final effectiveCategoryLower = effectiveCategory.toLowerCase();
    final q = _searchQuery.toLowerCase().trim();

    final products = productProvider.products.where((product) {
      if (effectiveCategory != 'All' &&
          product.categoryLower != effectiveCategoryLower) {
        return false;
      }
      if (q.isEmpty) return true;
      return product.nameLower.contains(q) || product.categoryLower.contains(q);
    }).toList(growable: false);

    final trimmedSearch = _searchQuery.trim();
    final showQuickAddDropdown = products.isEmpty && trimmedSearch.isNotEmpty;

    return CustomScrollView(
      slivers: [
        // 1. Catalog Title & Item Count Badge
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Catalog',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${products.length} items',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // 2. Search Bar & Quick-Add Dropdown
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: _searchBarKey,
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onSubmitted: (v) {
                    if (products.isEmpty && v.trim().isNotEmpty) {
                      _quickAddFromSearch(v);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'Search products by name or category...',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(Icons.clear_rounded),
                          )
                        : null,
                  ),
                ),
                if (showQuickAddDropdown)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.25),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.22 : 0.06,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Product not found',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () => _quickAddFromSearch(trimmedSearch),
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 18,
                          ),
                          label: Text(
                            'Add "$trimmedSearch" as New Product',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 3. Horizontal Category Filter Chips
        if (categories.length > 1)
          SliverPadding(
            padding: const EdgeInsets.only(top: 10),
            sliver: SliverToBoxAdapter(
              child: SizedBox(
                height: 36,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  scrollDirection: Axis.horizontal,
                  itemCount: categories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final cat = categories[index];
                    final selected = effectiveCategory == cat;
                    return ChoiceChip(
                      label: Text(cat),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: scheme.primary,
                      backgroundColor:
                          isDark ? const Color(0xFF0C1526) : Colors.white,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? Colors.white
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                      side: BorderSide(
                        color: selected
                            ? scheme.primary
                            : scheme.outline.withValues(alpha: 0.18),
                      ),
                      onSelected: (_) {
                        setState(() => _selectedCategory = cat);
                      },
                    );
                  },
                ),
              ),
            ),
          ),

        // 4. Empty State OR Responsive SliverGrid of Products
        if (products.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.search_off_rounded,
                      size: 48,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      trimmedSearch.isNotEmpty
                          ? 'Product not found'
                          : 'No products in your catalog yet',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (trimmedSearch.isEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Add your shop products one by one or in bulk to start billing.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: _openProductManagement,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add Product'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _openBulkAdd,
                            icon: const Icon(Icons.playlist_add_rounded, size: 18),
                            label: const Text('Bulk Add'),
                          ),
                        ],
                      ),
                    ] else ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => _quickAddFromSearch(trimmedSearch),
                        icon: const Icon(Icons.add_rounded, size: 19),
                        label: Text(
                          'Add "$trimmedSearch" as New Product',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.crossAxisExtent;
                // Narrow mobile Split View: render clean 1-column compact cards instead of squished 2-column grid
                if (width < 290) {
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final product = products[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: RepaintBoundary(
                            child: ProductCard(
                              key: ValueKey(product.id),
                              product: product,
                              compact: true,
                              onTap: () => _addToOrder(product),
                            ),
                          ),
                        );
                      },
                      childCount: products.length,
                    ),
                  );
                }
                final count = width >= 920
                    ? 5
                    : width >= 680
                        ? 4
                        : width >= 430
                            ? 3
                            : 2;
                return SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final product = products[index];
                      return RepaintBoundary(
                        child: ProductCard(
                          key: ValueKey(product.id),
                          product: product,
                          onTap: () => _addToOrder(product),
                        ),
                      );
                    },
                    childCount: products.length,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: .84,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  // ============================================================
  // BILL PREVIEW PANE (`_billPreviewPane`)
  // Kya karta hai: Tablets, foldables, aur wide screens par right side me live Current Bill + Checkout controls dikhata hai.
  // ============================================================

  Widget get _billPreviewPane {
    final billing = context.watch<BillingProvider>();
    final scheme = Theme.of(context).colorScheme;
    final isPending = _selectedPaymentStatus == 'Pending';
    final editingBill = billing.editingBill;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrowPane = constraints.maxWidth < 260;

        final modeDropdown = DropdownButtonFormField<String>(
          initialValue: _selectedPaymentMode,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Mode',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(
              horizontal: isNarrowPane ? 8 : 10,
              vertical: isNarrowPane ? 8 : 10,
            ),
          ),
          items: const [
            DropdownMenuItem(value: 'Cash', child: Text('Cash')),
            DropdownMenuItem(value: 'UPI', child: Text('UPI')),
            DropdownMenuItem(value: 'Card', child: Text('Card')),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(() => _selectedPaymentMode = v);
            }
          },
        );

        final statusDropdown = DropdownButtonFormField<String>(
          initialValue: _selectedPaymentStatus,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Status',
            isDense: true,
            contentPadding: EdgeInsets.symmetric(
              horizontal: isNarrowPane ? 8 : 10,
              vertical: isNarrowPane ? 8 : 10,
            ),
          ),
          items: const [
            DropdownMenuItem(value: 'Paid', child: Text('Paid')),
            DropdownMenuItem(value: 'Pending', child: Text('Pending')),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(() => _selectedPaymentStatus = v);
            }
          },
        );

        return Container(
          color: scheme.surface,
          child: Column(
            children: [
              // 1. Current Bill Header
              Container(
                padding: EdgeInsets.fromLTRB(
                  isNarrowPane ? 10 : 14,
                  10,
                  isNarrowPane ? 6 : 12,
                  10,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.outline.withValues(alpha: 0.12),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      editingBill != null
                          ? Icons.edit_note_rounded
                          : Icons.shopping_cart_outlined,
                      color: scheme.primary,
                      size: isNarrowPane ? 18 : 20,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        editingBill != null
                            ? (isNarrowPane
                                ? 'Edit #${editingBill.id}'
                                : 'Editing Bill #${editingBill.id} (${billing.itemCount})')
                            : (isNarrowPane
                                ? (billing.orderItems.isEmpty
                                    ? 'Bill'
                                    : 'Bill (${billing.itemCount})')
                                : (billing.orderItems.isEmpty
                                    ? 'Current Bill'
                                    : 'Current Bill (${billing.itemCount})')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isNarrowPane ? 14 : 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (billing.orderItems.isNotEmpty)
                      isNarrowPane
                          ? IconButton(
                              tooltip: 'Clear Bill',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 30,
                                minHeight: 30,
                              ),
                              onPressed: () => billing.clearBill(),
                              icon: const Icon(
                                Icons.delete_sweep_outlined,
                                size: 18,
                                color: Colors.redAccent,
                              ),
                            )
                          : TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () => billing.clearBill(),
                              child: const Text('Clear'),
                            ),
                  ],
                ),
              ),

              // 2. Cart Order Items List
              Expanded(
                child: billing.orderItems.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.shopping_bag_outlined,
                                size: isNarrowPane ? 34 : 42,
                                color: scheme.onSurfaceVariant
                                    .withValues(alpha: 0.4),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No items in bill',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: isNarrowPane ? 12.5 : 14,
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.all(isNarrowPane ? 8 : 12),
                        itemCount: billing.orderItems.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final item = billing.orderItems[i];
                          return OrderItemCard(
                            key: ValueKey(item.id),
                            item: item,
                            onQuantityChanged: (qty) {
                              final invOn = context
                                  .read<ShopSettingsProvider>()
                                  .inventoryManagementEnabled;
                              if (invOn && qty > item.quantity) {
                                final baseId =
                                    item.product.id.split('__price_').first;
                                final catalogProd = context
                                    .read<ProductProvider>()
                                    .getById(baseId);
                                if (catalogProd != null) {
                                  final otherCartQty = billing.orderItems
                                      .where((o) =>
                                          o.id != item.id &&
                                          o.product.id
                                                  .split('__price_')
                                                  .first ==
                                              baseId)
                                      .fold<int>(0, (s, o) => s + o.quantity);
                                  final origEditQty = billing.editingBill?.items
                                          .where((o) =>
                                              o.product.id
                                                  .split('__price_')
                                                  .first ==
                                              baseId)
                                          .fold<int>(
                                              0, (s, o) => s + o.quantity) ??
                                      0;
                                  final maxAllowed =
                                      (catalogProd.stockQuantity ?? 0) +
                                          origEditQty;
                                  if (otherCartQty + qty > maxAllowed) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Only $maxAllowed ${catalogProd.unit} available in stock for "${catalogProd.name}".',
                                        ),
                                        backgroundColor: Colors.redAccent,
                                        behavior: SnackBarBehavior.floating,
                                        duration: const Duration(seconds: 1),
                                      ),
                                    );
                                    return;
                                  }
                                }
                              }
                              billing.updateQuantity(item.id, qty);
                            },
                            onRemove: () => billing.removeItem(item.id),
                          );
                        },
                      ),
              ),

              // 3. Checkout Form & Generate / Update Bill Button
              if (billing.orderItems.isNotEmpty)
                Container(
                  padding: EdgeInsets.all(isNarrowPane ? 8 : 12),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: scheme.outline.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _customerNameController,
                        textCapitalization: TextCapitalization.words,
                        style: TextStyle(fontSize: isNarrowPane ? 13 : 14),
                        decoration: InputDecoration(
                          labelText: isPending
                              ? (isNarrowPane
                                  ? 'Customer *'
                                  : 'Customer Name * (Required)')
                              : (isNarrowPane
                                  ? 'Customer'
                                  : 'Customer Name (Optional)'),
                          prefixIcon: Icon(
                            Icons.person_outline_rounded,
                            size: isNarrowPane ? 16 : 19,
                          ),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: isNarrowPane ? 8 : 10,
                            vertical: isNarrowPane ? 8 : 10,
                          ),
                        ),
                      ),
                      if (isPending) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _customerPhoneController,
                          keyboardType: TextInputType.phone,
                          style: TextStyle(fontSize: isNarrowPane ? 13 : 14),
                          decoration: InputDecoration(
                            labelText: 'Phone Number',
                            hintText: isNarrowPane
                                ? 'Phone'
                                : 'Enter customer phone number',
                            prefixIcon: Icon(
                              Icons.phone_outlined,
                              size: isNarrowPane ? 16 : 18,
                            ),
                            suffixIcon: IconButton(
                              tooltip: 'Select from Contacts',
                              onPressed: _pickContactForSplitPane,
                              icon: const Icon(
                                Icons.contacts_outlined,
                                size: 17,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: isNarrowPane ? 8 : 10,
                              vertical: isNarrowPane ? 8 : 10,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (isNarrowPane) ...[
                        modeDropdown,
                        const SizedBox(height: 8),
                        statusDropdown,
                      ] else
                        Row(
                          children: [
                            Expanded(child: modeDropdown),
                            const SizedBox(width: 8),
                            Expanded(child: statusDropdown),
                          ],
                        ),
                      const SizedBox(height: 8),
                      if (isNarrowPane)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Grand Total',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _moneyFormat.format(billing.totalAmount),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Grand Total',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _moneyFormat.format(billing.totalAmount),
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        style: isNarrowPane
                            ? FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 11,
                                ),
                              )
                            : null,
                        onPressed: () async {
                          final isPendingBill =
                              _selectedPaymentStatus.toLowerCase() == 'pending';
                          final customerName =
                              _customerNameController.text.trim();

                          if (isPendingBill && customerName.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Customer Name is required for pending bills',
                                ),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                            return;
                          }

                          final shopProv = context.read<ShopSettingsProvider>();
                          final productProv = context.read<ProductProvider>();
                          final previousBill = billing.editingBill;
                          final stockDelta = <String, int>{};
                          if (shopProv.inventoryManagementEnabled) {
                            for (final item in billing.orderItems) {
                              final baseId =
                                  item.product.id.split('__price_').first;
                              stockDelta[baseId] =
                                  (stockDelta[baseId] ?? 0) + item.quantity;
                            }
                            if (previousBill != null) {
                              for (final oldItem in previousBill.items) {
                                final baseId =
                                    oldItem.product.id.split('__price_').first;
                                stockDelta[baseId] =
                                    (stockDelta[baseId] ?? 0) - oldItem.quantity;
                              }
                            }
                            stockDelta.removeWhere((_, delta) => delta == 0);
                          }
                          final bill = billing.generateBill(
                            customerName: customerName,
                            customerPhone: isPendingBill
                                ? _customerPhoneController.text.trim()
                                : null,
                            paymentMode: _selectedPaymentMode,
                            paymentStatus: _selectedPaymentStatus,
                          );
                          final navigator = Navigator.of(context);
                          if (stockDelta.isNotEmpty) {
                            await productProv.adjustStockDelta(stockDelta);
                            if (!mounted) return;
                          }
                          _customerNameController.clear();
                          _customerPhoneController.clear();
                          navigator.push(
                            MaterialPageRoute(
                              builder: (_) => InvoiceScreen(bill: bill),
                            ),
                          );
                        },
                        icon: Icon(
                          Icons.receipt_long_rounded,
                          size: isNarrowPane ? 16 : 19,
                        ),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            editingBill != null
                                ? (isNarrowPane
                                    ? 'Update #${editingBill.id}'
                                    : 'Update Bill #${editingBill.id}')
                                : 'Generate Bill',
                            style: TextStyle(
                              fontSize: isNarrowPane ? 13 : 15,
                              fontWeight: FontWeight.w800,
                            ),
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
    );
  }

  // ============================================================
  // DRAWER MENU ITEM HELPER (`_menuItem`)
  // Kya karta hai: Navigation drawer ke andar har option (Home, Dashboard, History, Manage Products, Drive Sync, Printer, Dark Mode) ka tile banata hai.
  // ============================================================

  Widget _menuItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
    Widget? trailing,
    bool selected = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 3,
      ),
      child: Material(
        color: selected
            ? colorScheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: selected
                        ? colorScheme.primary.withValues(alpha: 0.15)
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // NAVIGATION DRAWER (`_buildDrawer`)
  // Kya karta hai: Side drawer menu render karta hai jisme shop header, current cart summary, navigation links, Google Drive sync, Printer settings, Theme toggle aur Google Account login/logout footer hota hai.
  // ============================================================

  Widget _buildDrawer(
    BuildContext context,
    BillingProvider billingProvider,
    ThemeProvider themeProvider,
    AuthProvider authProvider,
    ShopSettingsProvider shopSettings,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final unsyncedCount = billingProvider.unsyncedDriveBillsCount;

    return Drawer(
      width: 315,
      child: SafeArea(
        child: Column(
          children: [
            // 1. Drawer Top Brand Header + Live Cart Summary Pill
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
              decoration: const BoxDecoration(
                color: Color(0xFF071124),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset(
                            'assets/logo.png',
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Raseedo',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Billing & POS Solution',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.shopping_cart_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            billingProvider.orderItems.isEmpty
                                ? 'No items in current bill'
                                : '${billingProvider.itemCount} items in current bill',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (billingProvider.orderItems.isNotEmpty)
                          Text(
                            '₹${billingProvider.totalAmount.toStringAsFixed(2)}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 2. Drawer Scrollable Navigation Items
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _menuItem(
                    context: context,
                    icon: Icons.home_outlined,
                    title: 'Home',
                    subtitle: 'Browse products',
                    selected: true,
                    onTap: () => Navigator.pop(context),
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.bar_chart_rounded,
                    title: 'Sales Dashboard',
                    subtitle: 'Daily, weekly, monthly sales & top products',
                    onTap: () {
                      Navigator.pop(context);
                      _openDashboard();
                    },
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.shopping_cart_outlined,
                    title: 'Current Bill',
                    subtitle: billingProvider.orderItems.isEmpty
                        ? 'No items'
                        : '${billingProvider.itemCount} items',
                    onTap: () {
                      Navigator.pop(context);
                      _openBill();
                    },
                    trailing: billingProvider.orderItems.isNotEmpty
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${billingProvider.orderItems.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        : null,
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.receipt_long_outlined,
                    title: 'Bill History',
                    subtitle: 'View previous invoices',
                    onTap: () {
                      Navigator.pop(context);
                      _openHistory();
                    },
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.inventory_2_outlined,
                    title: 'Manage Products',
                    subtitle: 'Add, edit or delete products',
                    onTap: () {
                      Navigator.pop(context);
                      _openProductManagement();
                    },
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                    child: Divider(),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 22, bottom: 5),
                    child: Text(
                      'CLOUD & HARDWARE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.cloud_upload_outlined,
                    title: 'Sync Bills to Google Drive',
                    subtitle: authProvider.isLoggedIn
                        ? (unsyncedCount == 0
                            ? 'All eligible bills synced on Drive'
                            : '$unsyncedCount bill${unsyncedCount == 1 ? '' : 's'} ready to sync')
                        : 'Tap to connect Google Drive & sync',
                    onTap: () => _backupToDrive(closeDrawer: true),
                    trailing: authProvider.isLoggedIn
                        ? Icon(
                            unsyncedCount == 0
                                ? Icons.cloud_done_rounded
                                : Icons.sync_rounded,
                            color: unsyncedCount == 0
                                ? Colors.green
                                : colorScheme.primary,
                            size: 20,
                          )
                        : null,
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.storefront_outlined,
                    title: 'Shop Settings',
                    subtitle: 'Customize shop name, logo, address & phone',
                    onTap: () {
                      Navigator.pop(context);
                      _openSettings();
                    },
                  ),
                  _menuItem(
                    context: context,
                    icon: Icons.print_outlined,
                    title: 'Printer Settings',
                    subtitle: 'Connect Bluetooth or system printer',
                    onTap: _printer,
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                    child: Divider(),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 22, bottom: 5),
                    child: Text(
                      'APPEARANCE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  _menuItem(
                    context: context,
                    icon: themeProvider.isDarkMode
                        ? Icons.light_mode
                        : Icons.dark_mode,
                    title:
                        themeProvider.isDarkMode ? 'Light Mode' : 'Dark Mode',
                    subtitle: themeProvider.isDarkMode
                        ? 'Switch to light theme'
                        : 'Switch to dark theme',
                    trailing: Switch(
                      value: themeProvider.isDarkMode,
                      onChanged: (_) {
                        context.read<ThemeProvider>().toggleTheme();
                      },
                    ),
                    onTap: () {
                      context.read<ThemeProvider>().toggleTheme();
                    },
                  ),
                ],
              ),
            ),

            // 3. Account Footer (Google Sign-In / Sign-Out)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outline.withValues(alpha: 0.15),
                  ),
                ),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  if (authProvider.isLoggedIn && authProvider.email != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 5, 12, 10),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor:
                                colorScheme.primary.withValues(alpha: 0.12),
                            child: Icon(
                              Icons.verified_user_rounded,
                              color: colorScheme.primary,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  authProvider.shopName ?? 'Shop Owner',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  authProvider.email!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (authProvider.isLoggedIn)
                    _menuItem(
                      context: context,
                      icon: Icons.logout_rounded,
                      title: 'Sign Out',
                      subtitle: 'Sign out of your Google account',
                      onTap: _signOut,
                    )
                  else
                    _menuItem(
                      context: context,
                      icon: Icons.login_rounded,
                      title: 'Sign In with Google',
                      subtitle: 'Stay signed in & enable Drive backup',
                      onTap: () async {
                        final authProv = context.read<AuthProvider>();
                        final cloudRestoreProv =
                            context.read<CloudRestoreProvider>();
                        final shopSettingsProv =
                            context.read<ShopSettingsProvider>();
                        final productProv = context.read<ProductProvider>();
                        final billingProv = context.read<BillingProvider>();
                        final messenger = ScaffoldMessenger.of(context);
                        Navigator.pop(context);

                        final success = await authProv.signInWithGoogle();
                        if (!mounted) return;

                        if (success) {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Signed in with Google!'),
                            ),
                          );
                          // Check if this Google account already has a cloud backup on Drive
                          final backupInfo = await DriveBackupService()
                              .checkCloudBackupInfo(interactive: false);
                          if (!mounted) return;
                          if (backupInfo.hasAnyBackup) {
                            final shouldRestore =
                                await CloudRestoreProvider.showBackupFoundDialog(
                              this.context,
                              backupInfo,
                            );
                            if (!mounted) return;
                            if (shouldRestore) {
                              cloudRestoreProv.startBackgroundRestore(
                                shopSettings: shopSettingsProv,
                                productProvider: productProv,
                                billingProvider: billingProv,
                                backupInfo: backupInfo,
                              );
                            }
                          } else {
                            // No cloud backup yet -> silently link & upload current local business details + logo
                            unawaited(
                              shopSettingsProv.syncBusinessProfileToCloud(
                                interactive: false,
                              ),
                            );
                          }
                        } else {
                          final error = authProv.errorMessage;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(error ?? 'Sign in failed'),
                            ),
                          );
                        }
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

  // ============================================================
  // BUILD HOME SCREEN SCAFFOLD
  // Kya karta hai: AppBar, Responsive Body (Split-Pane on wide screens, Single-Pane on compact phones), Bottom Navigation Bar, aur View/Edit Bill FAB render karta hai.
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final auth = context.watch<AuthProvider>();
    final shopSettings = context.watch<ShopSettingsProvider>();
    final cloudRestore = context.watch<CloudRestoreProvider>();
    final scheme = Theme.of(context).colorScheme;

    if (cloudRestore.completionNonce != _lastHandledRestoreNonce) {
      _lastHandledRestoreNonce = cloudRestore.completionNonce;
      final msg = cloudRestore.lastRestoreMessage;
      final ok = cloudRestore.lastRestoreSuccess ?? false;
      if (msg != null && msg.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: ok ? const Color(0xFF16A34A) : Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        });
      }
    }
    final unsyncedCount = billing.unsyncedDriveBillsCount;
    final mediaSize = MediaQuery.sizeOf(context);
    final editingBill = billing.editingBill;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Tablets / big screens: split view ALWAYS enabled & freely adjustable.
        // Mobile landscape: split view enabled & gently adjustable (not too much).
        // Mobile portrait: user-toggleable via Settings -> Split Screen Mode (fixed 50/50).
        final isTabletOrDesktop = ResponsiveLayout.isTabletOrDesktop(
            mediaSize, constraints.maxWidth);
        final isMobileLandscape = ResponsiveLayout.isMobileLandscape(
            mediaSize, constraints.maxWidth);
        final isWide = ResponsiveLayout.isSplitViewActive(
          mediaSize,
          constraints.maxWidth,
          shopSettings.splitViewOnMobile,
        );
        final isAdjustableSplit = ResponsiveLayout.isSplitAdjustable(
            mediaSize, constraints.maxWidth);
        final double minSplit = isTabletOrDesktop ? 0.36 : 0.44;
        final double maxSplit = isTabletOrDesktop ? 0.72 : 0.60;
        final double defaultSplit =
            isTabletOrDesktop ? 0.58 : (isMobileLandscape ? 0.52 : 0.50);
        final double effectiveSplit = isAdjustableSplit
            ? (_splitRatio ?? defaultSplit).clamp(minSplit, maxSplit)
            : 0.50;
        final int leftFlex = (effectiveSplit * 1000).round();
        final int rightFlex = ((1.0 - effectiveSplit) * 1000).round();

        return Scaffold(
          drawer: _buildDrawer(
            context,
            billing,
            context.watch<ThemeProvider>(),
            auth,
            shopSettings,
          ),
          appBar: AppBar(
            leading: Builder(
              builder: (ctx) => IconButton(
                key: _menuButtonKey,
                icon: const Icon(Icons.menu_rounded, size: 26),
                onPressed: () => Scaffold.of(ctx).openDrawer(),
              ),
            ),
            titleSpacing: 0,
            title: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/logo.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Raseedo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        'POS & Billing Solution',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                key: _dashboardIconKey,
                tooltip: 'Sales Dashboard',
                onPressed: _openDashboard,
                icon: const Icon(Icons.bar_chart_rounded),
              ),
              IconButton(
                key: _syncIconKey,
                tooltip: 'Sync Pending & Paid Bills with Google Drive',
                onPressed: billing.isSyncing
                    ? null
                    : () => _backupToDrive(closeDrawer: false),
                icon: billing.isSyncing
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
                                  billing.pendingBillsForDrive.isNotEmpty
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_upload_outlined,
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12, left: 4),
                child: GestureDetector(
                  onTap: _openSettings,
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: auth.isLoggedIn
                        ? Colors.greenAccent.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.16),
                    child: Text(
                      (auth.isLoggedIn && auth.email?.isNotEmpty == true
                              ? auth.email![0]
                              : 'M')
                          .toUpperCase(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (cloudRestore.isRestoring)
                  Material(
                    color: scheme.primary.withValues(alpha: 0.12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  cloudRestore.statusMessage.isNotEmpty
                                      ? cloudRestore.statusMessage
                                      : 'Restoring backup in background...',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const LinearProgressIndicator(minHeight: 2),
                      ],
                    ),
                  ),
                Expanded(
                  child: isWide
                ? Row(
                    children: [
                      Expanded(
                        flex: leftFlex,
                        child: _productPane,
                      ),
                      if (isAdjustableSplit)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeColumn,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (details) {
                              if (constraints.maxWidth <= 0) return;
                              final delta =
                                  details.delta.dx / constraints.maxWidth;
                              setState(() {
                                _splitRatio = (effectiveSplit + delta)
                                    .clamp(minSplit, maxSplit);
                              });
                            },
                            onDoubleTap: () {
                              setState(() => _splitRatio = defaultSplit);
                            },
                            child: SizedBox(
                              width: 14,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  VerticalDivider(
                                    thickness: 1,
                                    width: 1,
                                    color:
                                        scheme.outline.withValues(alpha: 0.28),
                                  ),
                                  Container(
                                    width: 4,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        const VerticalDivider(thickness: 1, width: 1),
                      Expanded(
                        flex: rightFlex,
                        child: _billPreviewPane,
                      ),
                    ],
                  )
                : _productPane,
                ),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: scheme.outline.withValues(alpha: .12),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .06),
                    blurRadius: 14,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _bottomNavItem(
                    context,
                    Icons.home_rounded,
                    'Home',
                    true,
                    () {},
                  ),
                  _bottomNavItem(
                    context,
                    Icons.bar_chart_rounded,
                    'Dashboard',
                    false,
                    _openDashboard,
                  ),
                  KeyedSubtree(
                    key: _productsTabKey,
                    child: _bottomNavItem(
                      context,
                      Icons.inventory_2_outlined,
                      'Products',
                      false,
                      _openProductManagement,
                    ),
                  ),
                  KeyedSubtree(
                    key: _historyTabKey,
                    child: _bottomNavItem(
                      context,
                      Icons.receipt_long_rounded,
                      'History',
                      false,
                      _openHistory,
                    ),
                  ),
                  KeyedSubtree(
                    key: _settingsTabKey,
                    child: _bottomNavItem(
                      context,
                      Icons.settings_rounded,
                      'Settings',
                      false,
                      _openSettings,
                    ),
                  ),
                ],
              ),
            ),
          ),
          floatingActionButton: isWide || billing.orderItems.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: _openBill,
                  icon: const Icon(Icons.shopping_cart_checkout_rounded),
                  label: Text(
                    editingBill != null
                        ? 'Edit Bill #${editingBill.id} (${billing.itemCount}) • ${_compactMoneyFormat.format(billing.totalAmount)}'
                        : 'View Bill (${billing.itemCount}) • ${_compactMoneyFormat.format(billing.totalAmount)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
        );
      },
    );
  }

  /// Bottom Navigation Bar ke har tab icon + label ka helper widget.
  Widget _bottomNavItem(
    BuildContext context,
    IconData icon,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
