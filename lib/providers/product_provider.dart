// =============================================================================
// PRODUCT PROVIDER (`providers/product_provider.dart`)
// Kya karta hai: Shop ke product catalog ko SQLite se load, add, bulk-add, edit, delete aur search karta hai.
// Kaise kaam karta hai:
// 1. Products list (`_products`) aur unique categories list (`_cachedCategories`) ko memory me cache rakhta hai.
// 2. First time app install/open hone par default products 0 rehte hain — user apni shop ke hisaab se single ya bulk add kar sakta hai.
// 3. Pre-computed `nameLower` aur `categoryLower` fields ka use karke instant search filter karta hai.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/product.dart';
import '../services/db_helper.dart';

class ProductProvider extends ChangeNotifier {
  static const Uuid _uuid = Uuid();

  List<Product> _products = [];
  List<String>? _cachedCategories;
  bool _isLoading = true;
  Future<void>? _loadFuture;

  List<Product> get products => List.unmodifiable(_products);
  bool get isLoading => _isLoading;

  List<String> get categories {
    if (_cachedCategories != null) return _cachedCategories!;
    final set = <String>{'All'};
    for (int i = 0; i < _products.length; i++) {
      final cat = _products[i].category.trim();
      if (cat.isNotEmpty) {
        set.add(cat);
      }
    }
    _cachedCategories = set.toList(growable: false);
    return _cachedCategories!;
  }

  ProductProvider() {
    loadProducts();
  }

  Future<void> loadProducts() async {
    if (_loadFuture != null) {
      return _loadFuture!;
    }
    _loadFuture = _performLoadProducts();
    try {
      await _loadFuture!;
    } finally {
      _loadFuture = null;
    }
  }

  Future<void> _performLoadProducts() async {
    if (_products.isEmpty) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      _products = await DBHelper.getProducts();
      _cachedCategories = null;
    } catch (e) {
      debugPrint('Error loading products: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addProduct(Product product) async {
    final existingById = getById(product.id);
    if (existingById != null) {
      final distinctProduct = Product(
        id: _uuid.v4(),
        name: product.name,
        category: product.category,
        price: product.price,
        unit: product.unit,
        imageUrl: product.imageUrl,
        stockQuantity: product.stockQuantity,
      );
      await DBHelper.insertProduct(distinctProduct);
    } else {
      await DBHelper.insertProduct(product);
    }
    await loadProducts();
  }

  /// Ek saath multiple products ko atomic SQLite batch transaction me add karta hai.
  Future<int> addProductsBulk(List<Product> newProducts) async {
    if (newProducts.isEmpty) return 0;
    final sanitized = <Product>[];
    for (final p in newProducts) {
      final cleanName = p.name.trim();
      if (cleanName.isEmpty) continue;
      sanitized.add(
        Product(
          id: p.id.trim().isEmpty ? _uuid.v4() : p.id.trim(),
          name: cleanName,
          category: p.category.trim().isEmpty ? 'General' : p.category.trim(),
          price: p.price < 0 ? 0.0 : p.price,
          unit: p.unit.trim().isEmpty ? 'pcs' : p.unit.trim(),
          imageUrl: p.imageUrl,
          stockQuantity: p.stockQuantity,
        ),
      );
    }
    if (sanitized.isEmpty) return 0;
    await DBHelper.insertProductsBatch(sanitized);
    await loadProducts();
    return sanitized.length;
  }

  Future<void> updateProduct(Product product) async {
    await DBHelper.updateProduct(product);
    await loadProducts();
  }

  /// Inventory Management ON hone par stock delta apply karta hai:
  /// - Positive delta (+N): N units stock se minus karta hai (min 0).
  /// - Negative delta (-N): N units stock me wapas restore karta hai (e.g. bill edit me qty kam karne ya item hatane par).
  /// Variant IDs (`<baseId>__price_...`) ko automatically catalog baseId me normalize karta hai.
  Future<void> adjustStockDelta(Map<String, int> productIdToDelta) async {
    if (productIdToDelta.isEmpty) return;
    final aggregated = <String, int>{};
    for (final entry in productIdToDelta.entries) {
      if (entry.value == 0) continue;
      final baseId = entry.key.split('__price_').first;
      aggregated[baseId] = (aggregated[baseId] ?? 0) + entry.value;
    }

    bool changed = false;
    for (final entry in aggregated.entries) {
      if (entry.value == 0) continue;
      final existing = getById(entry.key);
      if (existing == null || existing.stockQuantity == null) continue;
      final newStock = (existing.stockQuantity! - entry.value).clamp(0, 1000000);
      if (newStock != existing.stockQuantity) {
        await DBHelper.updateProduct(existing.copyWith(stockQuantity: newStock));
        changed = true;
      }
    }
    if (changed) {
      await loadProducts();
    }
  }

  /// Convenience wrapper for pure stock deduction on new bills.
  Future<void> decrementStockForItems(Map<String, int> productIdToQty) {
    return adjustStockDelta(productIdToQty);
  }

  Future<void> deleteProduct(String id) async {
    await DBHelper.deleteProduct(id);
    await loadProducts();
  }

  List<Product> searchProducts(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return products;
    return _products
        .where((p) => p.nameLower.contains(q) || p.categoryLower.contains(q))
        .toList();
  }

  Product? getById(String id) {
    for (int i = 0; i < _products.length; i++) {
      if (_products[i].id == id) return _products[i];
    }
    return null;
  }
}
