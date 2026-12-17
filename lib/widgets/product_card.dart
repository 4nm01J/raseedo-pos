// =============================================================================
// PRODUCT CARD WIDGET (`widgets/product_card.dart`)
// Kya karta hai: HomeScreen ke Product Catalog grid/list me ek single product ka visual card render karta hai.
// Kaise kaam karta hai: Standard grid card aur narrow mobile Split View ke liye compact horizontal card support karta hai; Inventory Management ON hone par 0-stock items ko visually disable ("Out of Stock") karta hai.
// =============================================================================

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/product.dart';
import '../providers/shop_settings_provider.dart';

class ProductCard extends StatelessWidget {
  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );

  final Product product;
  final VoidCallback onTap;
  final bool compact;

  const ProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.compact = false,
  });

  IconData _categoryIcon(String categoryLower) {
    switch (categoryLower) {
      case 'jewellery':
        return Icons.diamond_outlined;
      case 'accessories':
        return Icons.auto_awesome_outlined;
      case 'sewing':
        return Icons.content_cut_rounded;
      default:
        return Icons.inventory_2_outlined;
    }
  }

  Widget _buildProductVisual(ColorScheme s, bool isDark, {double iconSize = 36}) {
    final img = product.imageUrl.trim();
    final fallbackIcon = Icon(
      _categoryIcon(product.categoryLower),
      size: iconSize,
      color: isDark ? const Color(0xFF60A5FA) : s.primary,
    );

    if (img.isEmpty) {
      return fallbackIcon;
    }

    if (img.startsWith('http://') || img.startsWith('https://')) {
      return Image.network(
        img,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => fallbackIcon,
      );
    }

    if (!kIsWeb) {
      final file = File(img);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => fallbackIcon,
        );
      }
    }

    return fallbackIcon;
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasFixedPrice = product.price > 0;
    final showStock =
        context.watch<ShopSettingsProvider>().inventoryManagementEnabled;
    final int stock = product.stockQuantity ?? 0;
    final bool isOutOfStock = showStock && stock <= 0;

    if (compact) {
      return Opacity(
        opacity: isOutOfStock ? 0.55 : 1.0,
        child: Material(
          color: s.surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isOutOfStock
                      ? Colors.redAccent.withValues(alpha: 0.45)
                      : s.outline.withValues(alpha: isDark ? 0.25 : 0.14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Full-width clear image header so photo is never squished
                  SizedBox(
                    height: 86,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF101C33)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: _buildProductVisual(s, isDark, iconSize: 32),
                          ),
                        ),
                        if (showStock)
                          Positioned(
                            top: 5,
                            right: 5,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isOutOfStock
                                    ? Colors.redAccent.withValues(alpha: 0.92)
                                    : Colors.black.withValues(alpha: 0.68),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isOutOfStock ? 'Out' : 'Qty: $stock',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 7),
                  // Full-width 2-line product name so long names read cleanly
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isOutOfStock
                              ? 'Out of Stock'
                              : (hasFixedPrice
                                  ? '${_moneyFormat.format(product.price)} / ${product.unit}'
                                  : 'Enter price'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isOutOfStock
                                ? Colors.redAccent
                                : (hasFixedPrice
                                    ? (isDark
                                        ? const Color(0xFF60A5FA)
                                        : s.primary)
                                    : s.onSurfaceVariant),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: isOutOfStock
                              ? s.outline.withValues(alpha: 0.35)
                              : s.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          isOutOfStock
                              ? Icons.block_rounded
                              : Icons.add_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Opacity(
      opacity: isOutOfStock ? 0.58 : 1.0,
      child: Material(
        color: s.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isOutOfStock
                    ? Colors.redAccent.withValues(alpha: 0.5)
                    : s.outline.withValues(alpha: isDark ? 0.25 : 0.12),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF101C33)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Stack(
                      children: [
                        Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: _buildProductVisual(s, isDark),
                          ),
                        ),
                        Positioned(
                          top: 2,
                          left: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: s.surface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              product.category,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: s.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        if (showStock)
                          Positioned(
                            bottom: 2,
                            left: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isOutOfStock
                                    ? Colors.redAccent
                                    : s.surface.withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isOutOfStock ? 'Out of Stock' : 'Qty: $stock',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: isOutOfStock
                                      ? Colors.white
                                      : Colors.green.shade600,
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          bottom: 2,
                          right: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: s.surface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              product.unit,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFF60A5FA)
                                    : s.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isOutOfStock
                            ? 'Out of stock'
                            : (hasFixedPrice
                                ? _moneyFormat.format(product.price)
                                : 'Enter price'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: hasFixedPrice ? 13 : 11.5,
                          fontWeight: hasFixedPrice || isOutOfStock
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: isOutOfStock
                              ? Colors.redAccent
                              : (hasFixedPrice
                                  ? (isDark
                                      ? const Color(0xFF60A5FA)
                                      : s.primary)
                                  : s.onSurfaceVariant),
                        ),
                      ),
                    ),
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: isOutOfStock
                            ? s.outline.withValues(alpha: 0.35)
                            : s.primary,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: isOutOfStock
                            ? null
                            : [
                                BoxShadow(
                                  color: s.primary.withValues(alpha: 0.28),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                      ),
                      child: Icon(
                        isOutOfStock ? Icons.block_rounded : Icons.add_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
