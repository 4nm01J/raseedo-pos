// =============================================================================
// INVOICE & THERMAL PREVIEW SCREEN (`screens/invoice_screen.dart`)
// Kya karta hai: Generated bill ka 100% exact Thermal Receipt Preview dikhata hai, aur Print nikalne se pehle (ya baad me bhi) Bill ko poori tarah EDIT karne (naye products add karne, existing product delete karne, quantity `+`/`-` karne, price badalne), Customer Name edit karne, Paid/Pending status toggle karne, Google Drive par sync karne, PDF share karne, aur Bluetooth/System printer se print karne ki suvidha deta hai.
// Kaise kaam karta hai:
// 1. `buildFormattedReceiptLines(bill, paperSize)` se exact monospace receipt lines banata hai.
// 2. Edit Bill Before Printing:
//    - User seedha `InvoiceScreen` par **"Edit Items"** daba kar kisi bhi item ki quantity badha/ghata sakta hai, price edit kar sakta hai, ya item delete kar sakta hai.
//    - **"+ Add Product"** daba kar bottom sheet catalog se (ya full `HomeScreen` catalog me wapas ja kar) usi bill me naye products add kar sakta hai bina naya duplicate bill banaye!
// 3. Bug Fix & Optimization: Jab user Customer Name edit karta hai, toh `_onNameChanged` ab `saveSingleBillDebounced(widget.bill)` call karta hai jo sirf is 1 bill ko SQLite me update karta hai.
// Core Logic: Har item edit hote hi `widget.bill` ka total, Thermal Receipt Preview, PDF, aur SQLite database real-time me update ho jate hain, taaki print nikalne par 100% updated bill hi print ho!
// =============================================================================

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../constants.dart' as app_constants;
import '../models/bill.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../providers/billing_provider.dart';
import '../providers/product_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/db_helper.dart';
import '../services/invoice_pdf_builder.dart';
import '../services/printer_service.dart';
import '../services/receipt_builder.dart';
import '../widgets/price_entry_dialog.dart';
import 'home_screen.dart';
import 'printer_settings_screen.dart';

// ------------------------------------------------------------
// SHOP DETAILS CONSTANTS
// ------------------------------------------------------------

const String kShopName = app_constants.kShopName;
const String kShopAddress = 'Main Road, Gandhinagar, Kolhapur';
const String kShopMobile = app_constants.kShopMobile;

// ------------------------------------------------------------
// INVOICE SCREEN WIDGET
// ------------------------------------------------------------

class InvoiceScreen extends StatefulWidget {
  final Bill bill;

  const InvoiceScreen({super.key, required this.bill});

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );
  static const Uuid _uuid = Uuid();

  bool _isPrintingReceipt = false;
  late final TextEditingController _nameController;

  // ---------------------------------------------------------------------------
  // INIT & DISPOSE
  // Kya karta hai: `_nameController` ko bill ke existing customer name se initialize karta hai aur screen band hone par dispose karta hai.
  // ---------------------------------------------------------------------------
  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.bill.customerName ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------
  // CUSTOMER NAME & STATUS UPDATES (Optimized Single-Bill Save)
  // Kya karta hai: Customer name ya payment status (`Paid` / `Pending`) change hone par bill object aur SQLite row ko update karta hai.
  // Kaise kaam karta hai:
  // - `_onNameChanged`: Har keystroke par poori history table rewrite karne ke bajay `saveSingleBillDebounced(widget.bill)` call karta hai!
  // - `_toggleStatus`: `billing.updateBillStatus` call karta hai jo SQLite aur Google Drive dono ko update kar deta hai.
  // Core Logic: 10,000+ bills hone par bhi Customer Name typing 100% instant aur lag-free chalti hai.
  // ------------------------------------------------------------

  void _onNameChanged(String value) {
    final trimmed = value.trim();

    if (widget.bill.isPending && trimmed.isEmpty) {
      setState(() {
        widget.bill.customerName = null;
      });
      return;
    }

    setState(() {
      widget.bill.customerName = trimmed.isEmpty ? null : trimmed;
    });

    // Sirf is single bill ko debounced tarike se SQLite me update karta hai (Zero UI Lag).
    context.read<BillingProvider>().saveSingleBillDebounced(widget.bill);
  }

  Future<void> _toggleStatus(String newStatus) async {
    final normalized = Bill.normalizePaymentStatus(newStatus);
    final trimmedName = _nameController.text.trim();

    if (normalized == 'Pending' && trimmedName.isEmpty) {
      _showMessage('Enter Customer Name first to mark bill as Pending.');
      return;
    }

    final billing = context.read<BillingProvider>();
    await billing.updateBillStatus(
      widget.bill,
      normalized,
      customerName: trimmedName,
    );

    if (!mounted) return;
    setState(() {});
    _showMessage(
      normalized == 'Paid' && widget.bill.hasCustomerName
          ? 'Marked as PAID (updating Google Drive in background...)'
          : 'Bill status updated to $normalized',
    );
  }

  // ------------------------------------------------------------
  // EDIT BILL ITEMS & ADD MORE PRODUCTS BEFORE PRINTING
  // Kya karta hai: User ko "Generate Bill" click karne ke baad bhi print nikalne se pehle bill me:
  // 1. Naye products add karne (`_showAddProductToBillSheet` ya `_editBillInFullCatalog`),
  // 2. Kisi product ko delete karne,
  // 3. Kisi product ki quantity (`+`/`-`) ya price change karne (`_showEditBillItemsSheet`) ki suvidha deta hai.
  // Kaise kaam karta hai: `BillingProvider` ke `addProductToExistingBill`, `updateExistingBillItemQuantity`, `updateExistingBillItemPriceAndQty`, aur `removeExistingBillItem` methods call karta hai.
  // Core Logic: Har change turant `widget.bill` me reflect hota hai aur Thermal Preview + SQLite real-time me update ho jate hain.
  // ------------------------------------------------------------

  /// Poore bill ko wapas `HomeScreen` ke cart me load karta hai taaki user bade catalog se aaram se aur products add/edit kar sake.
  void _editBillInFullCatalog() {
    final billing = context.read<BillingProvider>();
    final trimmedName = _nameController.text.trim();
    if (trimmedName.isNotEmpty) {
      widget.bill.customerName = trimmedName;
    }
    billing.startEditingBillInCart(widget.bill);
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => const HomeScreen(),
      ),
      (route) => false,
    );
  }

  /// Kisi specific bill line item ka price aur quantity keypad dialog (`showPriceEntryDialog`) se edit karta hai.
  Future<void> _editSingleBillItemPriceAndQty(OrderItem item) async {
    final tempProduct = Product(
      id: item.product.id,
      name: item.product.name,
      category: item.product.category,
      price: item.unitPrice,
      unit: item.product.unit,
      imageUrl: item.product.imageUrl,
    );

    final result = await showPriceEntryDialog(
      context,
      tempProduct,
      title: 'Edit ${item.product.name}',
      confirmLabel: 'Update Item',
    );

    if (result == null || !mounted) return;

    await context.read<BillingProvider>().updateExistingBillItemPriceAndQty(
          widget.bill,
          item.id,
          unitPrice: result.price,
          quantity: result.quantity,
        );

    if (!mounted) return;
    setState(() {});
  }

  /// Bottom sheet kholta hai jahan user bill ke existing items ki quantity `+`/`-` kar sakta hai, delete kar sakta hai, ya naya product add kar sakta hai.
  Future<void> _showEditBillItemsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final scheme = Theme.of(ctx).colorScheme;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final items = widget.bill.items;

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.94,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Drag handle
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: scheme.outline.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Sheet Header
                      Row(
                        children: [
                          Icon(
                            Icons.edit_note_rounded,
                            color: scheme.primary,
                            size: 26,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Edit Bill #${widget.bill.id}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  '${items.length} items • Total Qty: ${widget.bill.totalQuantity} • ${_moneyFormat.format(widget.bill.total)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Top Quick Actions: "+ Add Product" & "Open Full Catalog"
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () async {
                                await _showAddProductToBillSheet();
                                if (mounted) {
                                  setState(() {});
                                  setSheetState(() {});
                                }
                              },
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Add Product'),
                              style: FilledButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(sheetCtx);
                                _editBillInFullCatalog();
                              },
                              icon: const Icon(
                                Icons.storefront_outlined,
                                size: 18,
                              ),
                              label: const Text('Full Catalog'),
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Items List
                      Expanded(
                        child: items.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.shopping_cart_outlined,
                                      size: 44,
                                      color: scheme.onSurfaceVariant
                                          .withValues(alpha: 0.5),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'No items in this bill. Add a product above!',
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                itemCount: items.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, index) {
                                  final item = items[index];
                                  return Container(
                                    key: ValueKey(item.id),
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF060A13)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: scheme.outline
                                            .withValues(alpha: 0.16),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        // Serial Badge
                                        Container(
                                          width: 28,
                                          height: 28,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: scheme.primary
                                                .withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '${index + 1}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12,
                                              color: scheme.primary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),

                                        // Product Name, Unit Price & Quantity Controls
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.product.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              InkWell(
                                                onTap: () async {
                                                  await _editSingleBillItemPriceAndQty(
                                                    item,
                                                  );
                                                  setSheetState(() {});
                                                },
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      '${_moneyFormat.format(item.unitPrice)} / ${item.product.unit}',
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600,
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
                                              const SizedBox(height: 6),
                                              // Quantity `-` / `+` Stepper
                                              Container(
                                                height: 30,
                                                decoration: BoxDecoration(
                                                  color: scheme
                                                      .surfaceContainerHighest
                                                      .withValues(alpha: 0.6),
                                                  borderRadius:
                                                      BorderRadius.circular(9),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    InkWell(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              9),
                                                      onTap: () async {
                                                        if (item.quantity <=
                                                                1 &&
                                                            items.length <= 1) {
                                                          _showMessage(
                                                            'Bill must have at least 1 item. Add another item before removing this one.',
                                                          );
                                                          return;
                                                        }
                                                        await context
                                                            .read<
                                                                BillingProvider>()
                                                            .updateExistingBillItemQuantity(
                                                              widget.bill,
                                                              item.id,
                                                              item.quantity - 1,
                                                            );
                                                        if (mounted) {
                                                          setState(() {});
                                                          setSheetState(() {});
                                                        }
                                                      },
                                                      child: SizedBox(
                                                        width: 30,
                                                        height: 30,
                                                        child: Icon(
                                                          Icons.remove_rounded,
                                                          size: 16,
                                                          color: scheme.primary,
                                                        ),
                                                      ),
                                                    ),
                                                    Container(
                                                      constraints:
                                                          const BoxConstraints(
                                                        minWidth: 32,
                                                      ),
                                                      alignment:
                                                          Alignment.center,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 4,
                                                      ),
                                                      child: Text(
                                                        '${item.quantity}',
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          fontSize: 13,
                                                        ),
                                                      ),
                                                    ),
                                                    InkWell(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              9),
                                                      onTap: () async {
                                                        await context
                                                            .read<
                                                                BillingProvider>()
                                                            .updateExistingBillItemQuantity(
                                                              widget.bill,
                                                              item.id,
                                                              item.quantity + 1,
                                                            );
                                                        if (mounted) {
                                                          setState(() {});
                                                          setSheetState(() {});
                                                        }
                                                      },
                                                      child: SizedBox(
                                                        width: 30,
                                                        height: 30,
                                                        child: Icon(
                                                          Icons.add_rounded,
                                                          size: 16,
                                                          color: scheme.primary,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                        // Subtotal & Delete Button
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              _moneyFormat
                                                  .format(item.subtotal),
                                              style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                fontSize: 14.5,
                                                color: scheme.primary,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              onTap: () async {
                                                if (items.length <= 1) {
                                                  _showMessage(
                                                    'Bill must have at least 1 item. Add another product first.',
                                                  );
                                                  return;
                                                }
                                                await context
                                                    .read<BillingProvider>()
                                                    .removeExistingBillItem(
                                                      widget.bill,
                                                      item.id,
                                                    );
                                                if (mounted) {
                                                  setState(() {});
                                                  setSheetState(() {});
                                                }
                                              },
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(6),
                                                decoration: BoxDecoration(
                                                  color: Colors.red.withValues(
                                                    alpha: 0.10,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: const Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 18,
                                                  color: Colors.redAccent,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 12),

                      // Done Editing Button
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(sheetCtx),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: Text(
                          'Done Editing • Grand Total: ${_moneyFormat.format(widget.bill.total)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /// Seedha `InvoiceScreen` par Product Catalog bottom sheet kholta hai taaki user 1-tap me naye products bill me add kar sake.
  Future<void> _showAddProductToBillSheet() async {
    String searchQuery = '';
    String selectedCategory = 'All';
    final searchCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final scheme = Theme.of(ctx).colorScheme;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final productProvider = ctx.watch<ProductProvider>();
            final categories = productProvider.categories;
            final effectiveCat = categories.contains(selectedCategory)
                ? selectedCategory
                : 'All';
            final effectiveCatLower = effectiveCat.toLowerCase();
            final q = searchQuery.trim().toLowerCase();

            final filteredProducts = productProvider.products.where((p) {
              if (effectiveCat != 'All' &&
                  p.categoryLower != effectiveCatLower) {
                return false;
              }
              if (q.isEmpty) return true;
              return p.nameLower.contains(q) || p.categoryLower.contains(q);
            }).toList(growable: false);

            final trimmedSearch = searchQuery.trim();

            Future<void> pickProduct(Product product) async {
              final result = await showPriceEntryDialog(
                ctx,
                product,
                title: 'Add to Bill #${widget.bill.id}',
                confirmLabel: 'Add to Bill',
              );
              if (result == null || !mounted) return;

              await context.read<BillingProvider>().addProductToExistingBill(
                    widget.bill,
                    product,
                    result.quantity,
                    unitPrice: result.price,
                  );

              if (!mounted) return;
              setState(() {});
              setSheetState(() {});
              _showMessage(
                '${product.name} (${result.quantity} ${product.unit}) added to Bill #${widget.bill.id}',
              );
            }

            Future<void> quickAddNewProduct(String rawName) async {
              final cleanName = rawName.trim();
              if (cleanName.isEmpty) return;

              final tempProd = Product(
                id: _uuid.v4(),
                name: cleanName,
                category: effectiveCat != 'All' ? effectiveCat : 'General',
                price: 0,
                unit: 'pcs',
              );

              final result = await showPriceEntryDialog(
                ctx,
                tempProd,
                title: 'Add "$cleanName" to Bill',
                confirmLabel: 'Add to Bill',
              );
              if (result == null || !mounted) return;

              final savedProd = Product(
                id: tempProd.id,
                name: cleanName,
                category: tempProd.category,
                price: result.price,
                unit: tempProd.unit,
              );

              await context.read<ProductProvider>().addProduct(savedProd);
              if (!mounted) return;

              await context.read<BillingProvider>().addProductToExistingBill(
                    widget.bill,
                    savedProd,
                    result.quantity,
                    unitPrice: result.price,
                  );

              if (!mounted) return;
              searchCtrl.clear();
              searchQuery = '';
              setState(() {});
              setSheetState(() {});
              _showMessage(
                '${savedProd.name} (${result.quantity} ${savedProd.unit}) added to Bill #${widget.bill.id}',
              );
            }

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              minChildSize: 0.50,
              maxChildSize: 0.95,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: scheme.outline.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            Icons.add_shopping_cart_rounded,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Add Product to Bill #${widget.bill.id}',
                              style: const TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: searchCtrl,
                        onChanged: (v) => setSheetState(() => searchQuery = v),
                        onSubmitted: (v) {
                          if (filteredProducts.isEmpty && v.trim().isNotEmpty) {
                            quickAddNewProduct(v);
                          }
                        },
                        decoration: InputDecoration(
                          hintText: 'Search product to add...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: searchQuery.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    searchCtrl.clear();
                                    setSheetState(() => searchQuery = '');
                                  },
                                  icon: const Icon(Icons.clear_rounded),
                                )
                              : null,
                        ),
                      ),
                      if (categories.length > 1) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 34,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: categories.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (_, i) {
                              final cat = categories[i];
                              final selected = effectiveCat == cat;
                              return ChoiceChip(
                                label: Text(cat),
                                selected: selected,
                                showCheckmark: false,
                                selectedColor: scheme.primary,
                                backgroundColor: isDark
                                    ? const Color(0xFF0C1526)
                                    : Colors.white,
                                labelStyle: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : (isDark
                                          ? Colors.white70
                                          : Colors.black87),
                                ),
                                onSelected: (_) => setSheetState(
                                  () => selectedCategory = cat,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Expanded(
                        child: filteredProducts.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.search_off_rounded,
                                      size: 44,
                                      color: scheme.onSurfaceVariant
                                          .withValues(alpha: 0.5),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Product not found',
                                      style: TextStyle(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (trimmedSearch.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      FilledButton.icon(
                                        onPressed: () =>
                                            quickAddNewProduct(trimmedSearch),
                                        icon: const Icon(Icons.add_rounded),
                                        label: Text(
                                          'Add "$trimmedSearch" as New Product',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                itemCount: filteredProducts.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, i) {
                                  final prod = filteredProducts[i];
                                  final hasFixedPrice = prod.price > 0;
                                  return Material(
                                    color: isDark
                                        ? const Color(0xFF060A13)
                                        : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(13),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(13),
                                      onTap: () => pickProduct(prod),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 38,
                                              height: 38,
                                              decoration: BoxDecoration(
                                                color: scheme.primary
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Icon(
                                                Icons.inventory_2_outlined,
                                                color: scheme.primary,
                                                size: 20,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    prod.name,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 14,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${prod.category} • Unit: ${prod.unit}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Text(
                                              hasFixedPrice
                                                  ? _moneyFormat
                                                      .format(prod.price)
                                                  : 'Enter price',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                                color: hasFixedPrice
                                                    ? scheme.primary
                                                    : scheme.onSurfaceVariant,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              width: 30,
                                              height: 30,
                                              decoration: BoxDecoration(
                                                color: scheme.primary,
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                              ),
                                              child: const Icon(
                                                Icons.add_rounded,
                                                color: Colors.white,
                                                size: 18,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
    searchCtrl.dispose();
  }

  /// Is single bill ko non-blocking background me Google Drive ke saath sync karta hai.
  Future<void> _uploadOrUpdateOnDrive() async {
    final billing = context.read<BillingProvider>();
    final trimmedName = _nameController.text.trim();

    if (trimmedName.isNotEmpty && widget.bill.customerName != trimmedName) {
      widget.bill.customerName = trimmedName;
      await DBHelper.insertOrUpdateBill(widget.bill);
      if (!mounted) return;
    }

    if (!widget.bill.hasCustomerName) {
      _showMessage(
        'Customer Name is required to sync a bill with Google Drive.',
      );
      return;
    }

    _showMessage(
      'Syncing Bill #${widget.bill.id} with Google Drive in background...',
    );

    billing
        .uploadSingleBillToDrive(
          widget.bill,
          interactive: true,
          allowPaidUpdate: true,
          skipIfUnchanged: true,
        )
        .then((ok) {
      if (!mounted) return;
      setState(() {});
      _showMessage(
        billing.lastDriveMessage ??
            (ok
                ? 'Bill #${widget.bill.id} synced with Google Drive!'
                : 'Google Drive sync failed.'),
      );
    });
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Share PDF ke liye A4 Invoice PDF bytes generate karta hai (bina top title ke).
  Future<Uint8List> _buildPdfBytes() {
    return buildInvoicePdf(widget.bill);
  }

  // ------------------------------------------------------------
  // GUARANTEED THERMAL RECEIPT PRINTING
  // Kya karta hai: Bluetooth ESC/POS thermal printer ya System Print Spooler se receipt print karta hai.
  // Kaise kaam karta hai:
  // 1. Agar Normal Printer select hai ya platform Bluetooth support nahi karta, toh `buildThermalRollPdf` bana kar system print dialog kholta hai.
  // 2. Bluetooth mode me `buildReceiptBytes` bana kar `printer.printBytes(bytes)` bhejta hai.
  // 3. Agar Bluetooth printer band ya out-of-range ho, toh `_showPrintFallbackDialog` dikhata hai jahan se user 1-tap me print nikal sakta hai.
  // Core Logic: Shopkeeper ka print kabhi nahi atakta — har haal me receipt print nikalne ka rasta milta hai.
  // ------------------------------------------------------------

  Future<void> _printThermalViaSystemSpooler() async {
    final printer = PrinterService.instance;
    final shop = context.read<ShopSettingsProvider>();
    final thermalPdfBytes = await buildThermalRollPdf(
      widget.bill,
      printer.paperSize,
      shopName: shop.shopName,
      shopAddress: shop.shopAddress,
      shopMobile: shop.ownerPhone,
      upiId: shop.upiId,
    );
    await Printing.layoutPdf(
      onLayout: (_) async => thermalPdfBytes,
      name: 'Receipt_${widget.bill.id}',
    );
  }

  Future<void> _printReceipt() async {
    if (_isPrintingReceipt) return;

    if (widget.bill.items.isEmpty) {
      _showMessage('Add at least 1 product to print the bill.');
      return;
    }

    setState(() {
      _isPrintingReceipt = true;
    });

    final printer = PrinterService.instance;
    final shop = context.read<ShopSettingsProvider>();

    try {
      await printer.load();

      if (printer.isNormalPrinter) {
        await _printThermalViaSystemSpooler();
        if (!mounted) return;
        _showMessage('Opened print dialog with exact thermal receipt layout');
        return;
      }

      if (!printer.isSupported) {
        await _printThermalViaSystemSpooler();
        return;
      }

      final bytes = await buildReceiptBytes(
        widget.bill,
        printer.paperSize,
        shopName: shop.shopName,
        shopAddress: shop.shopAddress,
        shopMobile: shop.ownerPhone,
        upiId: shop.upiId,
      );
      final ok = await printer.printBytes(bytes);

      if (!mounted) return;

      if (ok) {
        _showMessage('Receipt printed successfully!');
        return;
      }

      await _showPrintFallbackDialog(
        printer.lastPrintError ??
            'Bluetooth printer not connected. Make sure it is switched ON.',
      );
    } catch (e) {
      if (!mounted) return;
      await _showPrintFallbackDialog('Bluetooth print error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isPrintingReceipt = false;
        });
      }
    }
  }

  /// Bluetooth printer connect na hone par fallback options (Bluetooth Settings ya System Print) ka dialog dikhata hai.
  Future<void> _showPrintFallbackDialog(String reason) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Row(
            children: [
              Icon(Icons.print_rounded, color: Color(0xFF0F2942)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Print Thermal Receipt',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
              ),
            ],
          ),
          content: Text(
            '$reason\n\nYou can select/reconnect your Bluetooth printer, or print the exact same thermal receipt right now using System / Wi-Fi / USB / RawBT Print.',
            style: const TextStyle(fontSize: 13.5, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogCtx);
                _openPrinterSettings();
              },
              child: const Text('Bluetooth Settings'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(dialogCtx);
                try {
                  await _printThermalViaSystemSpooler();
                } catch (e) {
                  _showMessage('System print error: $e');
                }
              },
              icon: const Icon(Icons.print_outlined, size: 18),
              label: const Text('Print Thermal Now'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openPrinterSettings() async {
    final printer = PrinterService.instance;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const PrinterSettingsScreen(),
      ),
    );

    if (!mounted) return;
    setState(() {});

    if (printer.hasSavedPrinter) {
      _showMessage('Printer ready. Tap Print Bill to print.');
    }
  }

  void _closeReceipt() {
    context.read<BillingProvider>().cancelEditingBill();
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => const HomeScreen(),
      ),
      (route) => false,
    );
  }

  // ------------------------------------------------------------
  // BUILD INVOICE SCREEN UI
  // Kya karta hai: AppBar (Edit Bill + Sync Drive buttons ke saath), Customer & Status + Edit Bill Control Bar, Monospace Thermal Paper Roll Preview, aur Bottom Action Buttons (Share PDF, Print Bill, Done) render karta hai.
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bill = widget.bill;
    // Watch BillingProvider taaki jab bill me items add/delete/quantity change hon, toh Thermal Preview turant rebuild ho!
    final billing = context.watch<BillingProvider>();
    final isSyncing = billing.isSyncing;
    final scheme = Theme.of(context).colorScheme;
    final isPaid = bill.isPaid;
    final paperSize = PrinterService.instance.paperSize;

    // Physical thermal printer ke liye use hone wali exact ReceiptLine list banata hai.
    final shop = context.watch<ShopSettingsProvider>();
    final receiptLines = buildFormattedReceiptLines(
      bill,
      paperSize,
      shopName: shop.shopName,
      shopAddress: shop.shopAddress,
      shopMobile: shop.ownerPhone,
    );
    final charWidth = receiptCharWidthForPaper(paperSize);
    final double baseFontSize = charWidth > 35 ? 11.5 : 13.5;
    final double itemFontSize =
        charWidth > 35 ? (11.5 * 48 / 64) : (13.5 * 32 / 42);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Thermal Preview #${bill.id}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: 'Edit Bill Items / Add Product',
            onPressed: _showEditBillItemsSheet,
            icon: const Icon(Icons.edit_note_rounded),
          ),
          if (bill.hasCustomerName && (bill.isPending || bill.serverId != null))
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: isSyncing ? null : _uploadOrUpdateOnDrive,
                icon: isSyncing
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        bill.driveSyncedStatus?.toLowerCase() ==
                                bill.paymentStatus.toLowerCase()
                            ? Icons.cloud_done_rounded
                            : Icons.cloud_upload_outlined,
                        color: Colors.white,
                        size: 19,
                      ),
                label: Text(
                  isSyncing
                      ? 'Syncing...'
                      : (bill.driveSyncedStatus?.toLowerCase() ==
                              bill.paymentStatus.toLowerCase()
                          ? 'On Drive (${bill.driveSyncedStatus})'
                          : 'Sync Drive'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
        ],
      ),

      // ----------------------------------------------------------
      // RECEIPT PREVIEW BODY (100% IDENTICAL TO THERMAL PRINTOUT)
      // ----------------------------------------------------------
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              children: [
                // 1. Customer Name, Payment Status & Edit Bill Control Bar
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: scheme.outline.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _nameController,
                              onChanged: _onNameChanged,
                              textInputAction: TextInputAction.done,
                              decoration: InputDecoration(
                                labelText: bill.isPending
                                    ? 'Customer Name * (Pending)'
                                    : 'Customer Name (Optional)',
                                hintText: 'Enter customer name',
                                isDense: true,
                                prefixIcon: const Icon(
                                  Icons.person_outline_rounded,
                                  size: 20,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          PopupMenuButton<String>(
                            tooltip: 'Change Payment Status',
                            onSelected: _toggleStatus,
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'Paid',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline,
                                      color: Colors.green,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text('Mark as Paid'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'Pending',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.schedule_rounded,
                                      color: Colors.orange,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text('Mark as Pending'),
                                  ],
                                ),
                              ),
                            ],
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: (isPaid ? Colors.green : Colors.orange)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: (isPaid ? Colors.green : Colors.orange)
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isPaid
                                        ? Icons.check_circle_rounded
                                        : Icons.schedule_rounded,
                                    size: 16,
                                    color: isPaid
                                        ? Colors.green.shade700
                                        : Colors.orange.shade800,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isPaid ? 'Paid' : 'Pending',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: isPaid
                                          ? Colors.green.shade700
                                          : Colors.orange.shade800,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.arrow_drop_down_rounded,
                                    size: 18,
                                    color: isPaid
                                        ? Colors.green.shade700
                                        : Colors.orange.shade800,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Edit Bill / Add More Products Bar (Print se pehle bill edit karne ke liye)
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _showEditBillItemsSheet,
                              icon: const Icon(
                                Icons.edit_note_rounded,
                                size: 18,
                              ),
                              label: Text(
                                'Edit Items (${bill.items.length})',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: _showAddProductToBillSheet,
                              icon: const Icon(
                                Icons.add_shopping_cart_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'Add Product',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      if (bill.hasCustomerName &&
                          (bill.isPending || bill.serverId != null)) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              bill.driveSyncedStatus?.toLowerCase() ==
                                      bill.paymentStatus.toLowerCase()
                                  ? Icons.cloud_done_outlined
                                  : Icons.cloud_sync_outlined,
                              size: 15,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                bill.driveSyncedStatus?.toLowerCase() ==
                                        bill.paymentStatus.toLowerCase()
                                    ? 'Synced on Google Drive as ${bill.driveSyncedStatus!.toUpperCase()}'
                                    : (bill.isPaid
                                        ? 'Marked Paid — syncing PAID status to Google Drive...'
                                        : 'Pending bill (${bill.customerName}) queued for Google Drive'),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                // 2. Exact Monospace Thermal Receipt Paper Roll Preview
                Expanded(
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          // Fixed character-grid width taaki har 32-char ya 48-char line thermal roll se 1:1 align ho
                          width: charWidth > 35 ? 360 : 288,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final line in receiptLines)
                                line.text.isEmpty
                                    ? const SizedBox(height: 8)
                                    : Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical:
                                              line.isItemSection ? 0.8 : 1.2,
                                        ),
                                        child: Text(
                                          line.text,
                                          textAlign: line.center
                                              ? TextAlign.center
                                              : TextAlign.left,
                                          softWrap: false,
                                          overflow: TextOverflow.visible,
                                          style: TextStyle(
                                            fontFamily: 'Courier',
                                            fontSize: line.isItemSection
                                                ? itemFontSize
                                                : baseFontSize,
                                            height: 1.22,
                                            fontWeight: line.bold
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: Colors.black,
                                          ),
                                        ),
                                      ),
                              if (shop.hasUpiId && bill.total > 0) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '-' * charWidth,
                                  textAlign: TextAlign.center,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontFamily: 'Courier',
                                    fontSize: baseFontSize,
                                    color: Colors.black,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'SCAN & PAY VIA UPI',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Courier',
                                    fontSize: baseFontSize,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.black,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Center(
                                  child: _UpiQrCodeWidget(
                                    data: buildUpiPaymentUri(
                                      upiId: shop.upiId,
                                      shopName: shop.shopName,
                                      amount: bill.total,
                                      billId: bill.id,
                                    ),
                                    size: 120,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'UPI: ${shop.upiId}',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Courier',
                                    fontSize: baseFontSize - 1,
                                    color: Colors.black,
                                  ),
                                ),
                                Text(
                                  'AMT: Rs. ${bill.total.toStringAsFixed(2)}',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Courier',
                                    fontSize: baseFontSize,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.black,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),

      // ------------------------------------------------------------
      // BOTTOM ACTION BUTTONS (Share PDF, Print Bill, Done / Back to Home)
      // ------------------------------------------------------------
      bottomNavigationBar: SafeArea(
        child: Container(
          color: Theme.of(context).scaffoldBackgroundColor,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.share_outlined, size: 18),
                      label: const Text('Share PDF'),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          final bytes = await _buildPdfBytes();
                          if (kIsWeb) {
                            await Printing.sharePdf(
                              bytes: bytes,
                              filename: 'Invoice_${bill.id}.pdf',
                            );
                            return;
                          }
                          final tempDir = await getTemporaryDirectory();
                          final file =
                              File('${tempDir.path}/Invoice_${bill.id}.pdf');
                          await file.writeAsBytes(bytes);

                          await SharePlus.instance.share(
                            ShareParams(
                              files: [XFile(file.path)],
                              subject: 'Invoice ${bill.id}',
                            ),
                          );
                        } catch (e) {
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(content: Text('Failed to share PDF: $e')),
                          );
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      icon: _isPrintingReceipt
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_rounded, size: 19),
                      label: Text(
                        _isPrintingReceipt ? 'Printing...' : 'Print Bill',
                      ),
                      onPressed: _isPrintingReceipt ? null : _printReceipt,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: _closeReceipt,
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
                  label: const Text(
                    'Done / Back to Home',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpiQrCodeWidget extends StatelessWidget {
  final String data;
  final double size;

  const _UpiQrCodeWidget({required this.data, this.size = 120});

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(6),
      child: CustomPaint(
        size: Size.square(size),
        painter: _UpiQrPainter(qrImage),
      ),
    );
  }
}

class _UpiQrPainter extends CustomPainter {
  final QrImage qrImage;

  _UpiQrPainter(this.qrImage);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    final count = qrImage.moduleCount;
    final cellSize = size.width / count;

    for (int r = 0; r < count; r++) {
      for (int c = 0; c < count; c++) {
        if (qrImage.isDark(r, c)) {
          canvas.drawRect(
            Rect.fromLTWH(c * cellSize, r * cellSize, cellSize, cellSize),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _UpiQrPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}
