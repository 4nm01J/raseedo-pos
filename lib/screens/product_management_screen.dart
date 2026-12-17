// =============================================================================
// PRODUCT MANAGEMENT SCREEN (`screens/product_management_screen.dart`)
// Kya karta hai: Modern, clean product catalog management screen — search, category/stock filters, redesigned zero-overlap cards, aur ek single unified "+ Add Product" action sheet (Single + Bulk Add).
// =============================================================================

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../providers/product_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/product_image_search_service.dart';
import '../widgets/price_entry_dialog.dart';
import 'bulk_add_products_screen.dart';

class ProductManagementScreen extends StatefulWidget {
  const ProductManagementScreen({super.key});

  @override
  State<ProductManagementScreen> createState() =>
      _ProductManagementScreenState();
}

class _ProductManagementScreenState extends State<ProductManagementScreen> {
  static const Uuid _uuid = Uuid();
  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'All';
  bool _onlyOutOfStock = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ProductProvider>().loadProducts();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  void _showAddEditDialog({Product? product, String? initialName}) {
    showDialog(
      context: context,
      builder: (context) => _AddEditProductDialog(
        product: product,
        initialName: initialName,
        onSave: () {
          if (mounted) {
            context.read<ProductProvider>().loadProducts();
          }
        },
      ),
    );
  }

  /// Single unified bottom sheet for adding products (Single Product vs Bulk Add).
  void _showAddProductOptions() {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text(
                    'Add to Catalog',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.add_box_outlined,
                        color: scheme.primary,
                      ),
                    ),
                    title: const Text(
                      'Add Single Product',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Name, category, price, unit, stock & image',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showAddEditDialog();
                    },
                  ),
                ),
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: scheme.secondary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.playlist_add_rounded,
                        color: scheme.secondary,
                      ),
                    ),
                    title: const Text(
                      'Bulk Add Products',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Add multiple items at once in a single step',
                      style: TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openBulkAdd();
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _quickAddFromSearch(String rawSearchTerm) async {
    final trimmedName = rawSearchTerm.trim();
    if (trimmedName.isEmpty) return;

    FocusScope.of(context).unfocus();

    final tempProduct = Product(
      id: _uuid.v4(),
      name: trimmedName,
      category: 'General',
      price: 0,
      unit: 'pcs',
      imageUrl: '',
    );

    final result = await showPriceEntryDialog(
      context,
      tempProduct,
      title: 'Quick Add Product',
      confirmLabel: 'Add Product',
    );

    if (result == null || !mounted) return;

    final autoWeb = context.read<ShopSettingsProvider>().autoWebImageSearch;
    String fetchedImage = '';
    if (autoWeb) {
      fetchedImage =
          (await ProductImageSearchService.searchProductImageUrl(trimmedName)) ??
              '';
    }
    if (!mounted) return;

    final newProduct = Product(
      id: tempProduct.id,
      name: trimmedName,
      category: tempProduct.category,
      price: result.price,
      unit: tempProduct.unit,
      imageUrl: fetchedImage,
    );

    await context.read<ProductProvider>().addProduct(newProduct);

    if (!mounted) return;

    setState(() {
      _searchController.clear();
      _searchQuery = '';
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${newProduct.name} added to catalog'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _confirmDelete(Product product) {
    final productProvider = context.read<ProductProvider>();
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: const Text(
          'Delete Product?',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Are you sure you want to remove "${product.name}" from your catalog?',
        ),
        actionsPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () async {
              final nav = Navigator.of(context);
              await productProvider.deleteProduct(product.id);
              nav.pop();
              messenger.showSnackBar(
                SnackBar(content: Text('${product.name} deleted')),
              );
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final allProducts = productProvider.products;
    final isLoading = productProvider.isLoading;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final inventoryEnabled =
        context.watch<ShopSettingsProvider>().inventoryManagementEnabled;

    // Build dynamic category list
    final categorySet = <String>{'All'};
    for (final p in allProducts) {
      if (p.category.trim().isNotEmpty) {
        categorySet.add(p.category.trim());
      }
    }
    final categories = categorySet.toList();
    if (!categories.contains(_selectedCategory)) {
      _selectedCategory = 'All';
    }

    final searched = productProvider.searchProducts(_searchQuery);
    final filteredProducts = searched.where((p) {
      if (_selectedCategory != 'All' &&
          p.category.trim() != _selectedCategory) {
        return false;
      }
      if (inventoryEnabled && _onlyOutOfStock && (p.stockQuantity ?? 0) > 0) {
        return false;
      }
      return true;
    }).toList();

    final outOfStockCount =
        allProducts.where((p) => (p.stockQuantity ?? 0) <= 0).length;
    final inStockCount = allProducts.length - outOfStockCount;

    final trimmedSearch = _searchQuery.trim();
    final showQuickAddDropdown =
        filteredProducts.isEmpty && trimmedSearch.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Manage Products',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            Text(
              '${allProducts.length} items in catalog',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // 1. Inventory Quick Stats Strip (when Inventory Management is ON)
                if (inventoryEnabled && allProducts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: _StatPill(
                            label: 'Total',
                            value: '${allProducts.length}',
                            color: colorScheme.primary,
                            selected: !_onlyOutOfStock,
                            onTap: () =>
                                setState(() => _onlyOutOfStock = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatPill(
                            label: 'In Stock',
                            value: '$inStockCount',
                            color: Colors.green.shade600,
                            selected: false,
                            onTap: () =>
                                setState(() => _onlyOutOfStock = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatPill(
                            label: 'Out of Stock',
                            value: '$outOfStockCount',
                            color: Colors.redAccent,
                            selected: _onlyOutOfStock,
                            onTap: () => setState(
                              () => _onlyOutOfStock = !_onlyOutOfStock,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // 2. Search Bar & Quick-Add Prompt
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        onSubmitted: (v) {
                          if (filteredProducts.isEmpty &&
                              v.trim().isNotEmpty) {
                            _quickAddFromSearch(v);
                          }
                        },
                        decoration: InputDecoration(
                          hintText: 'Search products by name or category...',
                          prefixIcon: const Icon(Icons.search_rounded),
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
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color:
                                  colorScheme.primary.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Add "$trimmedSearch" to catalog?',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: () =>
                                    _quickAddFromSearch(trimmedSearch),
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text('Quick Add'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

                // 3. Category Filter Chips
                if (categories.length > 2)
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, idx) {
                        final cat = categories[idx];
                        final selected = _selectedCategory == cat;
                        return ChoiceChip(
                          label: Text(cat),
                          selected: selected,
                          showCheckmark: false,
                          selectedColor: colorScheme.primary,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? colorScheme.onPrimary
                                : colorScheme.onSurface,
                          ),
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        );
                      },
                    ),
                  ),

                const SizedBox(height: 6),

                // 4. Redesigned Product Catalog List
                Expanded(
                  child: filteredProducts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.inventory_2_outlined,
                                  size: 56,
                                  color: colorScheme.outline
                                      .withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  trimmedSearch.isEmpty
                                      ? (_onlyOutOfStock
                                          ? 'No out-of-stock products!'
                                          : 'Your catalog is empty.\nTap "+ Add Product" below to get started.')
                                      : 'No matching products found.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    height: 1.45,
                                    color: colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                          itemCount: filteredProducts.length,
                          itemBuilder: (context, index) {
                            final product = filteredProducts[index];
                            final hasPrice = product.price > 0;
                            final stockQty = product.stockQuantity ?? 0;
                            final isOut = inventoryEnabled && stockQty <= 0;

                            return Card(
                              key: ValueKey(product.id),
                              margin: const EdgeInsets.only(bottom: 10),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () =>
                                    _showAddEditDialog(product: product),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      // Product Thumbnail
                                      Container(
                                        width: 52,
                                        height: 52,
                                        decoration: BoxDecoration(
                                          color: colorScheme.primary
                                              .withValues(alpha: 0.10),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          child: _buildProductThumb(
                                            product,
                                            colorScheme,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),

                                      // Details Column
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              product.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                                color: colorScheme.onSurface,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              hasPrice
                                                  ? '${_moneyFormat.format(product.price)} / ${product.unit}'
                                                  : 'Custom price • ${product.unit}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: hasPrice
                                                    ? FontWeight.w800
                                                    : FontWeight.w600,
                                                color: hasPrice
                                                    ? colorScheme.primary
                                                    : colorScheme
                                                        .onSurfaceVariant,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 2.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: colorScheme
                                                        .surfaceContainerHighest,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      6,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    product.category,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                                if (inventoryEnabled)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2.5,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: isOut
                                                          ? Colors.redAccent
                                                              .withValues(
                                                              alpha: isDark
                                                                  ? 0.22
                                                                  : 0.14,
                                                            )
                                                          : Colors.green
                                                              .withValues(
                                                              alpha: isDark
                                                                  ? 0.22
                                                                  : 0.14,
                                                            ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        6,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      isOut
                                                          ? 'Out of Stock'
                                                          : 'Stock: $stockQty',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: isOut
                                                            ? Colors.redAccent
                                                            : (isDark
                                                                ? Colors
                                                                    .greenAccent
                                                                : Colors.green
                                                                    .shade700),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),

                                      // Clean Non-Overlapping Trailing Actions
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'Edit Product',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
                                            ),
                                            onPressed: () => _showAddEditDialog(
                                              product: product,
                                            ),
                                            icon: Icon(
                                              Icons.edit_outlined,
                                              color: colorScheme.primary,
                                              size: 19,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Delete Product',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
                                            ),
                                            onPressed: () =>
                                                _confirmDelete(product),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              color: Colors.redAccent,
                                              size: 19,
                                            ),
                                          ),
                                        ],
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
      // Single Unified Add Product Action Button (opens Single vs Bulk Add sheet)
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddProductOptions,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add Product',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _buildProductThumb(Product product, ColorScheme colorScheme) {
    final url = product.imageUrl.trim();
    if (url.isEmpty) {
      return Icon(
        Icons.inventory_2_outlined,
        color: colorScheme.primary,
        size: 24,
      );
    }
    if (url.startsWith('http')) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Icon(
          Icons.inventory_2_outlined,
          color: colorScheme.primary,
          size: 24,
        ),
      );
    }
    if (!kIsWeb && File(url).existsSync()) {
      return Image.file(
        File(url),
        fit: BoxFit.cover,
      );
    }
    return Icon(
      Icons.inventory_2_outlined,
      color: colorScheme.primary,
      size: 24,
    );
  }
}

class _StatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _StatPill({
    required this.label,
    required this.value,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.16) : scheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? color
                : scheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// ADD / EDIT PRODUCT DIALOG (`_AddEditProductDialog`)
// Kya karta hai: Product ka Name, Category, Default Price aur Unit (pcs/pair/metre/pack/set/box) enter ya edit karne ka form dialog dikhata hai.
// Kaise kaam karta hai: Input validate karke `ProductProvider.addProduct` ya `updateProduct` call karta hai.
// =============================================================================
class _AddEditProductDialog extends StatefulWidget {
  final Product? product;
  final String? initialName;
  final VoidCallback onSave;

  const _AddEditProductDialog({
    this.product,
    this.initialName,
    required this.onSave,
  });

  @override
  State<_AddEditProductDialog> createState() => _AddEditProductDialogState();
}

class _AddEditProductDialogState extends State<_AddEditProductDialog> {
  static const Uuid _uuid = Uuid();
  static const List<String> _units = [
    'pcs',
    'pair',
    'metre',
    'pack',
    'set',
    'box',
    'kg',
    'gm',
    'ltr',
  ];

  final ImagePicker _picker = ImagePicker();

  late final TextEditingController nameController;
  late final TextEditingController priceController;
  late final TextEditingController categoryController;
  late final TextEditingController stockController;
  late String selectedUnit;
  late String _imageUrl;
  bool _isSearchingImage = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final isEdit = widget.product != null;
    nameController = TextEditingController(
      text: isEdit ? widget.product!.name : (widget.initialName ?? ''),
    );
    priceController = TextEditingController(
      text: (isEdit && widget.product!.price > 0)
          ? widget.product!.price.toString()
          : '',
    );
    categoryController = TextEditingController(
      text: isEdit ? widget.product!.category : 'General',
    );
    stockController = TextEditingController(
      text: (isEdit && widget.product!.stockQuantity != null)
          ? widget.product!.stockQuantity.toString()
          : '',
    );
    final currentUnit = isEdit ? widget.product!.unit : 'pcs';
    selectedUnit = _units.contains(currentUnit) ? currentUnit : 'pcs';
    _imageUrl = isEdit ? widget.product!.imageUrl : '';
  }

  @override
  void dispose() {
    nameController.dispose();
    priceController.dispose();
    categoryController.dispose();
    stockController.dispose();
    super.dispose();
  }

  Future<void> _searchWebImage() async {
    final name = nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter product name first')),
      );
      return;
    }
    setState(() => _isSearchingImage = true);
    final urls = await ProductImageSearchService.searchProductImages(
      name,
      limit: 9,
    );
    if (!mounted) return;
    setState(() => _isSearchingImage = false);

    if (urls.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No web images found. Check internet connection or try another name.',
          ),
        ),
      );
      return;
    }

    if (urls.length == 1) {
      setState(() => _imageUrl = urls.first);
      return;
    }

    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Select Image for "$name"',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 320,
          height: 300,
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: urls.length,
            itemBuilder: (context, index) {
              final url = urls[index];
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.pop(ctx, url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: Image.network(
                      url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        size: 24,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected != null && mounted) {
      setState(() => _imageUrl = selected);
    }
  }

  Future<void> _pickGalleryImage() async {
    if (kIsWeb) return;
    try {
      final XFile? picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 600,
        maxHeight: 600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final savedPath =
          await ProductImageSearchService.saveCustomProductImage(picked.path);
      if (!mounted) return;
      if (savedPath != null) {
        setState(() => _imageUrl = savedPath);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick image: $e')),
      );
    }
  }

  Widget _buildImagePreview(ColorScheme scheme) {
    final img = _imageUrl.trim();
    Widget child;
    if (img.isEmpty) {
      child = Icon(
        Icons.image_outlined,
        size: 28,
        color: scheme.onSurfaceVariant,
      );
    } else if (img.startsWith('http://') || img.startsWith('https://')) {
      child = Image.network(
        img,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Icon(
          Icons.broken_image_outlined,
          size: 26,
          color: scheme.onSurfaceVariant,
        ),
      );
    } else if (!kIsWeb && File(img).existsSync()) {
      child = Image.file(File(img), fit: BoxFit.cover);
    } else {
      child = Icon(
        Icons.image_outlined,
        size: 28,
        color: scheme.onSurfaceVariant,
      );
    }

    return Container(
      width: 62,
      height: 62,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline.withValues(alpha: 0.2)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.product != null;
    final scheme = Theme.of(context).colorScheme;
    final shopSettings = context.watch<ShopSettingsProvider>();
    final autoWebEnabled = shopSettings.autoWebImageSearch;
    final inventoryEnabled = shopSettings.inventoryManagementEnabled;

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      title: Text(
        isEdit ? 'Edit Product' : 'Add New Product',
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Optional Product Image Row (Web Search + Gallery + Clear)
            Row(
              children: [
                _buildImagePreview(scheme),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Product Image (Optional)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (autoWebEnabled)
                            OutlinedButton.icon(
                              onPressed:
                                  _isSearchingImage ? null : _searchWebImage,
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              icon: _isSearchingImage
                                  ? const SizedBox(
                                      width: 12,
                                      height: 12,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.search_rounded, size: 15),
                              label: const Text(
                                'Web',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          OutlinedButton.icon(
                            onPressed: _pickGalleryImage,
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 15,
                            ),
                            label: const Text(
                              'Gallery',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_imageUrl.isNotEmpty)
                            IconButton(
                              tooltip: 'Remove image',
                              onPressed: () => setState(() => _imageUrl = ''),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: Colors.redAccent,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Product Name *',
                hintText: 'Enter product name',
                prefixIcon: Icon(Icons.shopping_bag_outlined, size: 20),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: categoryController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Category',
                hintText: 'e.g. Jewellery, Accessories, Sewing',
                prefixIcon: Icon(Icons.category_outlined, size: 20),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: priceController,
                    autofocus: widget.initialName != null &&
                        widget.initialName!.trim().isNotEmpty,
                    decoration: const InputDecoration(
                      labelText: 'Default Price (₹)',
                      hintText: '0.00 (Optional)',
                      prefixIcon:
                          Icon(Icons.currency_rupee_rounded, size: 20),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: false,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: selectedUnit,
                    decoration: const InputDecoration(
                      labelText: 'Unit',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                    ),
                    items: _units
                        .map(
                          (u) => DropdownMenuItem(
                            value: u,
                            child: Text(u),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => selectedUnit = v);
                    },
                  ),
                ),
              ],
            ),
            if (inventoryEnabled) ...[
              const SizedBox(height: 14),
              TextField(
                controller: stockController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Stock Quantity *',
                  hintText: 'Enter available stock count',
                  prefixIcon: Icon(Icons.inventory_outlined, size: 20),
                ),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSaving
              ? null
              : () async {
                  final name = nameController.text.trim();
                  final priceText = priceController.text.trim();
                  final category = categoryController.text.trim().isEmpty
                      ? 'General'
                      : categoryController.text.trim();

                  if (name.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Product name is required'),
                      ),
                    );
                    return;
                  }

                  double price = 0.0;
                  if (priceText.isNotEmpty) {
                    final parsed = double.tryParse(priceText);
                    if (parsed == null || parsed < 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please enter a valid non-negative price',
                          ),
                        ),
                      );
                      return;
                    }
                    price = parsed;
                  }

                  final shopProv = context.read<ShopSettingsProvider>();
                  int? stockQty = isEdit ? widget.product!.stockQuantity : null;
                  if (shopProv.inventoryManagementEnabled) {
                    final parsedStock = int.tryParse(stockController.text.trim());
                    if (parsedStock == null || parsedStock < 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please enter a valid stock quantity (0 or more)',
                          ),
                        ),
                      );
                      return;
                    }
                    stockQty = parsedStock;
                  }

                  setState(() => _isSaving = true);
                  final nav = Navigator.of(context);
                  final productProvider = context.read<ProductProvider>();
                  final autoWeb = shopProv.autoWebImageSearch;

                  var finalImageUrl = _imageUrl.trim();
                  if (!isEdit && finalImageUrl.isEmpty && autoWeb) {
                    finalImageUrl =
                        (await ProductImageSearchService.searchProductImageUrl(
                              name,
                            )) ??
                            '';
                  }

                  final newProduct = Product(
                    id: isEdit ? widget.product!.id : _uuid.v4(),
                    name: name,
                    price: price,
                    category: category,
                    unit: selectedUnit,
                    imageUrl: finalImageUrl,
                    stockQuantity: stockQty,
                  );

                  if (isEdit) {
                    await productProvider.updateProduct(newProduct);
                  } else {
                    await productProvider.addProduct(newProduct);
                  }

                  nav.pop();
                  widget.onSave();
                },
          child: Text(_isSaving ? 'Saving...' : 'Save Product'),
        ),
      ],
    );
  }
}
