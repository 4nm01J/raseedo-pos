// =============================================================================
// PRODUCT MODEL (`models/product.dart`)
// Kya karta hai: Ek single product item ka data structure define karta hai (optional stockQuantity ke saath).
// =============================================================================

class Product {
  final String id;
  final String name;
  final String category;
  final double price;
  final String unit;
  final String imageUrl;
  final int? stockQuantity;

  final String nameLower;
  final String categoryLower;
  final String unitLower;

  Product({
    required this.id,
    required this.name,
    this.category = 'General',
    required this.price,
    this.unit = 'pcs',
    this.imageUrl = '',
    this.stockQuantity,
  })  : nameLower = name.trim().toLowerCase(),
        categoryLower = category.trim().toLowerCase(),
        unitLower = unit.trim().toLowerCase();

  Product copyWith({
    String? id,
    String? name,
    String? category,
    double? price,
    String? unit,
    String? imageUrl,
    int? stockQuantity,
    bool clearStockQuantity = false,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      price: price ?? this.price,
      unit: unit ?? this.unit,
      imageUrl: imageUrl ?? this.imageUrl,
      stockQuantity:
          clearStockQuantity ? null : (stockQuantity ?? this.stockQuantity),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'price': price,
        'unit': unit,
        'imageUrl': imageUrl,
        'stock_quantity': stockQuantity,
      };

  factory Product.fromJson(Map<String, dynamic> json) {
    final rawPrice = json['price'];
    final double parsedPrice = rawPrice is num
        ? rawPrice.toDouble()
        : (double.tryParse(rawPrice?.toString() ?? '0') ?? 0.0);
    final double safePrice =
        (parsedPrice.isNaN || parsedPrice.isInfinite || parsedPrice < 0)
            ? 0.0
            : parsedPrice;

    final rawCategory = (json['category'] as String?)?.trim();
    final rawUnit = (json['unit'] as String?)?.trim();
    final rawStock = json['stock_quantity'] ?? json['stockQuantity'];
    int? parsedStock;
    if (rawStock is int) {
      parsedStock = rawStock < 0 ? 0 : rawStock;
    } else if (rawStock is num) {
      parsedStock = rawStock.toInt() < 0 ? 0 : rawStock.toInt();
    } else if (rawStock != null) {
      final s = int.tryParse(rawStock.toString().trim());
      if (s != null) parsedStock = s < 0 ? 0 : s;
    }

    return Product(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Unknown Product',
      category: (rawCategory != null && rawCategory.isNotEmpty)
          ? rawCategory
          : 'General',
      price: safePrice,
      unit: (rawUnit != null && rawUnit.isNotEmpty) ? rawUnit : 'pcs',
      imageUrl: (json['imageUrl'] as String?) ?? '',
      stockQuantity: parsedStock,
    );
  }
}
