// =============================================================================
// CURRENT BILL / CART SCREEN (`screens/bill_screen.dart`)
// Kya karta hai: Compact phones par current bill ke saare added items, customer name, Pending hone par dynamic Phone Number + Contacts picker, Payment Mode/Status, Grand Total, aur Mobile Standard View me existing catalog products se direct "Add Product" picker dikhata hai.
// =============================================================================

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../providers/billing_provider.dart';
import '../providers/product_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/contact_picker_helper.dart';
import '../services/product_image_search_service.dart';
import '../utils/responsive_layout.dart';
import '../widgets/order_item_card.dart';
import '../widgets/price_entry_dialog.dart';
import 'invoice_screen.dart';

class BillScreen extends StatefulWidget {
  const BillScreen({super.key});

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  static const Uuid _uuid = Uuid();
  static final NumberFormat _currency = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );

  String selectedPaymentMode = 'Cash';
  String selectedPaymentStatus = 'Paid';
  bool _isQuickAdding = false;
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerPhoneController =
      TextEditingController();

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
          selectedPaymentMode = editing.paymentMode;
          selectedPaymentStatus = editing.paymentStatus;
        });
      }
    });
  }

  @override
  void dispose() {
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    super.dispose();
  }

  Future<void> _pickContactForPhone() async {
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

  /// Background me web image fetch karke product update karta hai taaki Quick Add bilkul block na ho.
  Future<void> _attachWebImageInBackground(
    ProductProvider productProv,
    Product savedProduct,
  ) async {
    try {
      final url = await ProductImageSearchService.searchProductImageUrl(
        savedProduct.name,
      );
      if (url == null || url.trim().isEmpty) return;
      final latest = productProv.getById(savedProduct.id) ?? savedProduct;
      if (latest.imageUrl.trim().isNotEmpty) return;
      await productProv.updateProduct(latest.copyWith(imageUrl: url.trim()));
    } catch (_) {}
  }

  /// Quick-add a brand new product directly from the Current Bill search bar (non-blocking, double-tap guarded).
  Future<void> _quickAddFromBillSearch(
    BuildContext sheetCtx,
    String rawSearchTerm,
  ) async {
    final trimmedName = rawSearchTerm.trim();
    if (trimmedName.isEmpty || _isQuickAdding) return;
    _isQuickAdding = true;

    try {
      final tempProduct = Product(
        id: _uuid.v4(),
        name: trimmedName,
        category: 'General',
        price: 0,
        unit: 'pcs',
        imageUrl: '',
      );

      final result = await showPriceEntryDialog(sheetCtx, tempProduct);
      if (result == null || !mounted) return;

      final shopSettings = context.read<ShopSettingsProvider>();
      final productProv = context.read<ProductProvider>();
      final newProduct = Product(
        id: tempProduct.id,
        name: trimmedName,
        category: 'General',
        price: result.price,
        unit: tempProduct.unit,
        imageUrl: '',
        stockQuantity:
            shopSettings.inventoryManagementEnabled ? result.quantity : null,
      );

      await productProv.addProduct(newProduct);
      if (!mounted) return;

      context.read<BillingProvider>().addProductToBill(
            newProduct,
            result.quantity,
            unitPrice: result.price,
          );

      if (sheetCtx.mounted) {
        Navigator.pop(sheetCtx);
      }

      if (shopSettings.autoWebImageSearch) {
        _attachWebImageInBackground(productProv, newProduct);
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${newProduct.name} (${result.quantity} ${newProduct.unit}) quick-added to catalog & bill',
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      _isQuickAdding = false;
    }
  }

  /// Mobile Standard View: pick from existing catalog products OR quick-add a new product directly to Current Bill.
  Future<void> _showExistingProductsPickerSheet() async {
    String query = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final productProv = sheetCtx.watch<ProductProvider>();
            final inventoryEnabled = sheetCtx
                .watch<ShopSettingsProvider>()
                .inventoryManagementEnabled;
            final scheme = Theme.of(sheetCtx).colorScheme;
            final filtered = productProv.searchProducts(query);

            return SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(sheetCtx).height * 0.72,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Add Product to Bill',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            textInputAction: TextInputAction.done,
                            onChanged: (v) => setSheetState(() => query = v),
                            onSubmitted: (v) {
                              if (v.trim().isNotEmpty && filtered.isEmpty) {
                                _quickAddFromBillSearch(sheetCtx, v);
                              }
                            },
                            decoration: const InputDecoration(
                              hintText: 'Search or type new item to quick-add...',
                              prefixIcon: Icon(Icons.search_rounded),
                              isDense: true,
                            ),
                          ),
                          if (query.trim().isNotEmpty &&
                              filtered.isNotEmpty &&
                              !filtered.any((p) =>
                                  p.name.trim().toLowerCase() ==
                                  query.trim().toLowerCase())) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.tonalIcon(
                                onPressed: () =>
                                    _quickAddFromBillSearch(sheetCtx, query),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: Text(
                                  'Quick Add "${query.trim()}" to Bill',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.add_shopping_cart_rounded,
                                      size: 40,
                                      color: scheme.primary
                                          .withValues(alpha: 0.7),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      query.trim().isNotEmpty
                                          ? '"${query.trim()}" is not in catalog yet.'
                                          : 'No products in catalog yet.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    if (query.trim().isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      FilledButton.icon(
                                        onPressed: () =>
                                            _quickAddFromBillSearch(
                                                sheetCtx, query),
                                        icon: const Icon(Icons.add_rounded),
                                        label: Text(
                                          'Quick Add "${query.trim()}" & Add to Bill',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (ctx, i) {
                                final product = filtered[i];
                                final stock = product.stockQuantity ?? 0;
                                final outOfStock =
                                    inventoryEnabled && stock <= 0;

                                return Opacity(
                                  opacity: outOfStock ? 0.55 : 1.0,
                                  child: Card(
                                    margin: EdgeInsets.zero,
                                    child: ListTile(
                                      leading: _buildProductThumb(product, scheme),
                                      title: Text(
                                        product.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: Wrap(
                                        spacing: 6,
                                        runSpacing: 2,
                                        children: [
                                          Text(
                                            product.price > 0
                                                ? '${_currency.format(product.price)} • ${product.unit}'
                                                : 'Enter price • ${product.unit}',
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                          if (inventoryEnabled)
                                            Text(
                                              outOfStock
                                                  ? 'Out of Stock'
                                                  : 'Stock: $stock',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: outOfStock
                                                    ? Colors.redAccent
                                                    : Colors.green.shade500,
                                              ),
                                            ),
                                        ],
                                      ),
                                      trailing: Icon(
                                        outOfStock
                                            ? Icons.block_rounded
                                            : Icons.add_circle_rounded,
                                        color: outOfStock
                                            ? Colors.redAccent
                                            : scheme.primary,
                                      ),
                                      onTap: () async {
                                        final billingProv =
                                            context.read<BillingProvider>();
                                        final baseId =
                                            product.id.split('__price_').first;
                                        final inCartQty = billingProv.orderItems
                                            .where((i) =>
                                                i.product.id
                                                    .split('__price_')
                                                    .first ==
                                                baseId)
                                            .fold<int>(
                                                0, (s, i) => s + i.quantity);
                                        final originalEditQty = billingProv
                                                .editingBill?.items
                                                .where((i) =>
                                                    i.product.id
                                                        .split('__price_')
                                                        .first ==
                                                    baseId)
                                                .fold<int>(
                                                    0, (s, i) => s + i.quantity) ??
                                            0;
                                        final remainingStock =
                                            (stock + originalEditQty) -
                                                inCartQty;

                                        if (inventoryEnabled &&
                                            remainingStock <= 0) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                stock <= 0 &&
                                                        originalEditQty <= 0
                                                    ? '"${product.name}" is out of stock. Update stock in Products or turn off Inventory Management.'
                                                    : 'All available stock for "${product.name}" is already in the current bill.',
                                              ),
                                              backgroundColor: Colors.redAccent,
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                          return;
                                        }
                                        final result =
                                            await showPriceEntryDialog(
                                          sheetCtx,
                                          product,
                                        );
                                        if (result == null || !mounted) return;
                                        if (inventoryEnabled &&
                                            result.quantity > remainingStock) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Only $remainingStock ${product.unit} available in stock for "${product.name}".',
                                              ),
                                              backgroundColor: Colors.redAccent,
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                          return;
                                        }
                                        billingProv.addProductToBill(
                                          product,
                                          result.quantity,
                                          unitPrice: result.price,
                                        );
                                        if (sheetCtx.mounted) {
                                          Navigator.pop(sheetCtx);
                                        }
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              '${product.name} (${result.quantity} ${product.unit}) added to bill',
                                            ),
                                            duration:
                                                const Duration(seconds: 1),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      },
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
          },
        );
      },
    );
  }

  Widget _buildProductThumb(Product product, ColorScheme scheme) {
    final img = product.imageUrl.trim();
    Widget child = Icon(Icons.inventory_2_outlined, color: scheme.primary);
    if (img.startsWith('http://') || img.startsWith('https://')) {
      child = Image.network(
        img,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            Icon(Icons.inventory_2_outlined, color: scheme.primary),
      );
    } else if (!kIsWeb && img.isNotEmpty && File(img).existsSync()) {
      child = Image.file(File(img), fit: BoxFit.cover);
    }
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: child,
      ),
    );
  }

  Future<void> _handleGenerateBill(BillingProvider billing) async {
    final isPending = selectedPaymentStatus.toLowerCase() == 'pending';
    final customerName = _customerNameController.text.trim();
    final customerPhone =
        isPending ? _customerPhoneController.text.trim() : null;

    if (isPending && customerName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Customer Name is required for pending bills'),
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
        final baseId = item.product.id.split('__price_').first;
        stockDelta[baseId] = (stockDelta[baseId] ?? 0) + item.quantity;
      }
      if (previousBill != null) {
        for (final oldItem in previousBill.items) {
          final baseId = oldItem.product.id.split('__price_').first;
          stockDelta[baseId] = (stockDelta[baseId] ?? 0) - oldItem.quantity;
        }
      }
      stockDelta.removeWhere((_, delta) => delta == 0);
    }

    final bill = billing.generateBill(
      customerName: customerName,
      customerPhone: customerPhone,
      paymentMode: selectedPaymentMode,
      paymentStatus: selectedPaymentStatus,
    );

    if (stockDelta.isNotEmpty) {
      await productProv.adjustStockDelta(stockDelta);
      if (!mounted) return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => InvoiceScreen(bill: bill),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final shopSettings = context.watch<ShopSettingsProvider>();
    final scheme = Theme.of(context).colorScheme;
    final isPending = selectedPaymentStatus == 'Pending';
    final editingBill = billing.editingBill;

    final mediaSize = MediaQuery.sizeOf(context);
    final showMobileAddProductButton = !ResponsiveLayout.isSplitViewActive(
      mediaSize,
      mediaSize.width,
      shopSettings.splitViewOnMobile,
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              editingBill != null
                  ? 'Edit Bill #${editingBill.id}'
                  : 'Current Bill',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            if (billing.orderItems.isNotEmpty)
              Text(
                '${billing.orderItems.length} products • ${billing.itemCount} total qty',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white70,
                ),
              ),
          ],
        ),
        actions: [
          if (showMobileAddProductButton)
            IconButton(
              tooltip: 'Add Existing Product to Bill',
              onPressed: _showExistingProductsPickerSheet,
              icon: const Icon(Icons.add_shopping_cart_rounded),
            ),
          if (billing.orderItems.isNotEmpty)
            TextButton.icon(
              onPressed: () => billing.clearBill(),
              icon: const Icon(
                Icons.delete_sweep_outlined,
                color: Colors.white,
                size: 19,
              ),
              label: const Text(
                'Clear',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
      body: billing.orderItems.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: .10),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.shopping_cart_outlined,
                        size: 40,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'No items in bill',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Select products from the catalog to start billing.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (showMobileAddProductButton) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _showExistingProductsPickerSheet,
                        icon: const Icon(Icons.add_shopping_cart_rounded),
                        label: const Text('Add Product'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      itemCount: billing.orderItems.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final item = billing.orderItems[i];
                        return OrderItemCard(
                          key: ValueKey(item.id),
                          item: item,
                          onQuantityChanged: (qty) {
                            if (shopSettings.inventoryManagementEnabled &&
                                qty > item.quantity) {
                              final baseId =
                                  item.product.id.split('__price_').first;
                              final catalogProd =
                                  context.read<ProductProvider>().getById(baseId);
                              if (catalogProd != null) {
                                final otherCartQty = billing.orderItems
                                    .where((o) =>
                                        o.id != item.id &&
                                        o.product.id.split('__price_').first ==
                                            baseId)
                                    .fold<int>(0, (s, o) => s + o.quantity);
                                final origEditQty = billing.editingBill?.items
                                        .where((o) =>
                                            o.product.id
                                                .split('__price_')
                                                .first ==
                                            baseId)
                                        .fold<int>(0, (s, o) => s + o.quantity) ??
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
                            context
                                .read<BillingProvider>()
                                .updateQuantity(item.id, qty);
                          },
                          onRemove: () => context
                              .read<BillingProvider>()
                              .removeItem(item.id),
                        );
                      },
                    ),
                  ),

                  // CHECKOUT PANEL
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      border: Border(
                        top: BorderSide(
                          color: scheme.outline.withValues(alpha: .12),
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 16,
                          offset: const Offset(0, -4),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _customerNameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              labelText: isPending
                                  ? 'Customer Name * (Required for Pending)'
                                  : 'Customer Name (Optional)',
                              hintText: 'Enter customer name',
                              prefixIcon: Icon(
                                Icons.person_outline_rounded,
                                color: isPending
                                    ? Colors.orange.shade700
                                    : scheme.primary,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                          ),
                          if (isPending) ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _customerPhoneController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                labelText: 'Phone Number',
                                hintText: 'Enter customer phone number',
                                prefixIcon: Icon(
                                  Icons.phone_outlined,
                                  color: Colors.orange.shade700,
                                ),
                                suffixIcon: IconButton(
                                  tooltip: 'Select from Contacts',
                                  onPressed: _pickContactForPhone,
                                  icon: const Icon(Icons.contacts_outlined),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),

                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: selectedPaymentMode,
                                  decoration: InputDecoration(
                                    labelText: 'Payment Mode',
                                    prefixIcon: const Icon(
                                      Icons.account_balance_wallet_outlined,
                                      size: 19,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 12,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'Cash',
                                      child: Text('Cash'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'UPI',
                                      child: Text('UPI'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Card',
                                      child: Text('Card'),
                                    ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => selectedPaymentMode = v);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: selectedPaymentStatus,
                                  decoration: InputDecoration(
                                    labelText: 'Payment Status',
                                    prefixIcon: Icon(
                                      selectedPaymentStatus == 'Paid'
                                          ? Icons.check_circle_outline_rounded
                                          : Icons.schedule_rounded,
                                      size: 19,
                                      color: selectedPaymentStatus == 'Paid'
                                          ? Colors.green
                                          : Colors.orange,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 12,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'Paid',
                                      child: Text('Paid'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Pending',
                                      child: Text('Pending'),
                                    ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => selectedPaymentStatus = v);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.receipt_long_outlined,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'Grand Total',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Text(
                                  _currency.format(billing.totalAmount),
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: Text(
                                editingBill != null
                                    ? 'Update Bill #${editingBill.id}'
                                    : 'Generate Bill',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              onPressed: () => _handleGenerateBill(billing),
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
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
  }
}
