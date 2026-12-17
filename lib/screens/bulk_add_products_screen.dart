// =============================================================================
// BULK ADD PRODUCTS SCREEN (`screens/bulk_add_products_screen.dart`)
// Kya karta hai: Shopkeeper ko ek saath bohot saare products add karne ke 2 fast tarike deta hai:
// 1. Quick Rows (Spreadsheet-style multi-row entry: Name, Category, Price, Unit)
// 2. Paste List (Multi-line text import: har line me ek product, optional comma-separated Category, Price, Unit)
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../providers/product_provider.dart';
import '../providers/shop_settings_provider.dart';
import '../services/product_image_search_service.dart';

class BulkAddProductsScreen extends StatefulWidget {
  const BulkAddProductsScreen({super.key});

  @override
  State<BulkAddProductsScreen> createState() => _BulkAddProductsScreenState();
}

class _BulkAddRowData {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController categoryController = TextEditingController(
    text: 'General',
  );
  final TextEditingController priceController = TextEditingController();
  String unit = 'pcs';

  void dispose() {
    nameController.dispose();
    categoryController.dispose();
    priceController.dispose();
  }
}

class _BulkAddProductsScreenState extends State<BulkAddProductsScreen>
    with SingleTickerProviderStateMixin {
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

  late final TabController _tabController;
  final List<_BulkAddRowData> _rows = [];
  final TextEditingController _pasteController = TextEditingController();
  final TextEditingController _defaultCategoryController =
      TextEditingController(text: 'General');

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _addRows(5);
  }

  @override
  void dispose() {
    _tabController.dispose();
    for (final row in _rows) {
      row.dispose();
    }
    _pasteController.dispose();
    _defaultCategoryController.dispose();
    super.dispose();
  }

  void _addRows(int count) {
    final defaultCat = _defaultCategoryController.text.trim().isEmpty
        ? 'General'
        : _defaultCategoryController.text.trim();
    setState(() {
      for (int i = 0; i < count; i++) {
        final row = _BulkAddRowData();
        row.categoryController.text = defaultCat;
        _rows.add(row);
      }
    });
  }

  void _removeRow(int index) {
    if (_rows.length <= 1) return;
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
    });
  }

  int get _validRowCount {
    int count = 0;
    for (final r in _rows) {
      if (r.nameController.text.trim().isNotEmpty) {
        count++;
      }
    }
    return count;
  }

  List<Product> _parsePastedLines() {
    final raw = _pasteController.text;
    if (raw.trim().isEmpty) return const [];

    final defaultCat = _defaultCategoryController.text.trim().isEmpty
        ? 'General'
        : _defaultCategoryController.text.trim();

    final lines = raw.split(RegExp(r'\r?\n'));
    final parsed = <Product>[];

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      final parts = trimmed.split(',').map((e) => e.trim()).toList();
      final name = parts[0];
      if (name.isEmpty) continue;

      final category =
          (parts.length > 1 && parts[1].isNotEmpty) ? parts[1] : defaultCat;

      double price = 0.0;
      if (parts.length > 2 && parts[2].isNotEmpty) {
        final p = double.tryParse(parts[2]);
        if (p != null && p >= 0) {
          price = p;
        }
      }

      String unit = 'pcs';
      if (parts.length > 3 && parts[3].isNotEmpty) {
        final candidate = parts[3].toLowerCase();
        unit = _units.contains(candidate) ? candidate : parts[3];
      }

      parsed.add(
        Product(
          id: _uuid.v4(),
          name: name,
          category: category,
          price: price,
          unit: unit,
          imageUrl: '',
        ),
      );
    }

    return parsed;
  }

  Future<void> _saveQuickRows() async {
    FocusScope.of(context).unfocus();

    final productsToAdd = <Product>[];
    for (int i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final name = r.nameController.text.trim();
      final priceText = r.priceController.text.trim();

      if (name.isEmpty) {
        if (priceText.isNotEmpty) {
          _showSnack('Row #${i + 1} has a price but no product name.');
          return;
        }
        continue;
      }

      double price = 0.0;
      if (priceText.isNotEmpty) {
        final parsed = double.tryParse(priceText);
        if (parsed == null || parsed < 0) {
          _showSnack('Row #${i + 1} ("$name") has an invalid price.');
          return;
        }
        price = parsed;
      }

      final cat = r.categoryController.text.trim().isEmpty
          ? 'General'
          : r.categoryController.text.trim();

      productsToAdd.add(
        Product(
          id: _uuid.v4(),
          name: name,
          category: cat,
          price: price,
          unit: r.unit,
          imageUrl: '',
        ),
      );
    }

    if (productsToAdd.isEmpty) {
      _showSnack('Enter at least one product name to save.');
      return;
    }

    await _commitBulkProducts(productsToAdd);
  }

  Future<void> _savePastedProducts() async {
    FocusScope.of(context).unfocus();
    final productsToAdd = _parsePastedLines();
    if (productsToAdd.isEmpty) {
      _showSnack('Paste or type at least one product line first.');
      return;
    }
    await _commitBulkProducts(productsToAdd);
  }

  Future<void> _enrichBulkImagesInBackground(
    ProductProvider provider,
    List<Product> addedProducts,
  ) async {
    for (final p in addedProducts) {
      if (p.imageUrl.trim().isNotEmpty) continue;
      final url = await ProductImageSearchService.searchProductImageUrl(p.name);
      if (url != null && url.isNotEmpty) {
        await provider.updateProduct(
          Product(
            id: p.id,
            name: p.name,
            category: p.category,
            price: p.price,
            unit: p.unit,
            imageUrl: url,
          ),
        );
      }
    }
  }

  Future<void> _commitBulkProducts(List<Product> productsToAdd) async {
    setState(() => _isSaving = true);
    try {
      final productProvider = context.read<ProductProvider>();
      final autoWeb = context.read<ShopSettingsProvider>().autoWebImageSearch;
      final addedCount = await productProvider.addProductsBulk(productsToAdd);
      if (autoWeb && addedCount > 0) {
        _enrichBulkImagesInBackground(productProvider, productsToAdd);
      }
      if (!mounted) return;
      Navigator.pop(context, addedCount);
    } catch (e) {
      if (mounted) {
        _showSnack('Failed to save products: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pastedProducts = _parsePastedLines();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bulk Add Products'),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFF60A5FA),
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: const [
            Tab(
              icon: Icon(Icons.table_rows_outlined, size: 19),
              text: 'Quick Rows',
            ),
            Tab(
              icon: Icon(Icons.playlist_add_rounded, size: 20),
              text: 'Paste List',
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            // TAB 1: QUICK ROWS
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Enter multiple products below. Leave price empty for custom price at billing.',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$_validRowCount ready',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    itemCount: _rows.length,
                    itemBuilder: (context, index) {
                      final row = _rows[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '#${index + 1}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_rows.length > 1)
                                    IconButton(
                                      onPressed: () => _removeRow(index),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: Colors.redAccent,
                                      ),
                                      tooltip: 'Remove row',
                                      visualDensity: VisualDensity.compact,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: row.nameController,
                                textCapitalization: TextCapitalization.words,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Product Name *',
                                  hintText: 'e.g. Mangalsutra',
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: TextField(
                                      controller: row.categoryController,
                                      textCapitalization:
                                          TextCapitalization.words,
                                      decoration: const InputDecoration(
                                        labelText: 'Category',
                                        hintText: 'General',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: TextField(
                                      controller: row.priceController,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      decoration: const InputDecoration(
                                        labelText: 'Price (₹)',
                                        hintText: '0',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: DropdownButtonFormField<String>(
                                      initialValue: row.unit,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Unit',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 12,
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
                                        if (v != null) {
                                          setState(() => row.unit = v);
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: scheme.outline.withValues(alpha: 0.15),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isSaving ? null : () => _addRows(1),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('+1 Row'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _isSaving ? null : () => _addRows(5),
                        child: const Text('+5 Rows'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _isSaving ? null : _saveQuickRows,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_rounded, size: 19),
                          label: Text(
                            _isSaving
                                ? 'Saving...'
                                : 'Save ($_validRowCount)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // TAB 2: PASTE LIST
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Format (one product per line)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '• Simple: Product Name\n'
                          '• Detailed: Name, Category, Price, Unit\n'
                          'Example:\n'
                          '  Mangalsutra, Jewellery, 250, pcs\n'
                          '  Bindi, Accessories, 10, pack\n'
                          '  Hair Pin',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _defaultCategoryController,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Default Category (when omitted)',
                    hintText: 'General',
                    prefixIcon: Icon(Icons.category_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pasteController,
                  maxLines: 8,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Paste or Type Products List',
                    hintText:
                        'Earrings, Jewellery, 120, pair\nAstar Metre, Sewing, 40, metre\nSafety Pin',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 14),
                if (pastedProducts.isNotEmpty) ...[
                  Text(
                    'Preview (${pastedProducts.length} products)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: pastedProducts.take(20).map((p) {
                      final priceLabel = p.price > 0
                          ? ' • ₹${p.price.toStringAsFixed(p.price % 1 == 0 ? 0 : 2)}'
                          : '';
                      return Chip(
                        label: Text(
                          '${p.name} (${p.category}, ${p.unit}$priceLabel)',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                      );
                    }).toList(),
                  ),
                  if (pastedProducts.length > 20)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '+ ${pastedProducts.length - 20} more items',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
                FilledButton.icon(
                  onPressed: _isSaving ? null : _savePastedProducts,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.playlist_add_check_rounded),
                  label: Text(
                    _isSaving
                        ? 'Importing...'
                        : 'Import ${pastedProducts.length} Products',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
