// =============================================================================
// ORDER ITEM CARD WIDGET (`widgets/order_item_card.dart`)
// Kya karta hai: Current Bill (cart) me ek single line item ka card dikhata hai jisme product image/icon, naam, unit price, `+`/`-` quantity buttons, subtotal aur delete button hota hai.
// Kaise kaam karta hai: `LayoutBuilder` se available width check karke mobile split-view (< 250px) ke liye stacked 2-row layout aur normal screens ke liye horizontal row layout render karta hai taaki koi overlap ya truncation na ho.
// =============================================================================

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../models/order_item.dart';

class OrderItemCard extends StatelessWidget {
  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );

  final OrderItem item;
  final ValueChanged<int> onQuantityChanged;
  final VoidCallback onRemove;

  const OrderItemCard({
    super.key,
    required this.item,
    required this.onQuantityChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrowSplit = constraints.maxWidth < 250;
        final compact = constraints.maxWidth < 310;

        if (isNarrowSplit) {
          return Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: s.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: s.outline.withValues(alpha: isDark ? 0.22 : 0.14),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Row 1: Small thumbnail + Product Name + Delete Icon (Zero overlap)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _buildThumbnail(s, isDark, size: 30, iconSize: 15),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        item.product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.2,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: onRemove,
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          size: 14,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                // Row 2: Subtotal on left + Compact Stepper on right
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _moneyFormat.format(item.subtotal),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12.8,
                            color: s.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      height: 24,
                      decoration: BoxDecoration(
                        color: s.surfaceContainerHighest.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _qNarrow(
                            Icons.remove_rounded,
                            s.primary,
                            () => onQuantityChanged(item.quantity - 1),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Text(
                              '${item.quantity}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          _qNarrow(
                            Icons.add_rounded,
                            s.primary,
                            () => onQuantityChanged(item.quantity + 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        return Container(
          padding: EdgeInsets.all(compact ? 9 : 12),
          decoration: BoxDecoration(
            color: s.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: s.outline.withValues(alpha: isDark ? 0.22 : 0.12),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.035),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              // 1. Product Thumbnail / Fallback Icon
              _buildThumbnail(
                s,
                isDark,
                size: compact ? 42 : 54,
                iconSize: compact ? 20 : 24,
              ),
              SizedBox(width: compact ? 8 : 12),

              // 2. Product Name, Unit Price & Quantity Stepper
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: compact ? 13 : 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_moneyFormat.format(item.unitPrice)} / ${item.product.unit}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 11 : 12,
                        fontWeight: FontWeight.w500,
                        color: s.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: compact ? 28 : 32,
                      decoration: BoxDecoration(
                        color:
                            s.surfaceContainerHighest.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _q(
                            Icons.remove_rounded,
                            s.primary,
                            compact,
                            () => onQuantityChanged(item.quantity - 1),
                          ),
                          Container(
                            constraints: BoxConstraints(
                              minWidth: compact ? 26 : 34,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            child: Text(
                              '${item.quantity}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: compact ? 12.5 : 13.5,
                              ),
                            ),
                          ),
                          _q(
                            Icons.add_rounded,
                            s.primary,
                            compact,
                            () => onQuantityChanged(item.quantity + 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),

              // 3. Item Subtotal & Delete Button
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _moneyFormat.format(item.subtotal),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: compact ? 13 : 15,
                      color: s.primary,
                    ),
                  ),
                  SizedBox(height: compact ? 8 : 10),
                  InkWell(
                    onTap: onRemove,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: EdgeInsets.all(compact ? 5 : 6),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: compact ? 16 : 18,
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
    );
  }

  Widget _buildThumbnail(
    ColorScheme s,
    bool isDark, {
    required double size,
    required double iconSize,
  }) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size < 36 ? 2 : 4),
      decoration: BoxDecoration(
        color: s.primary.withValues(alpha: isDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(size < 36 ? 8 : 11),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size < 36 ? 6 : 8),
        child: item.product.imageUrl.trim().isEmpty
            ? Icon(
                Icons.inventory_2_outlined,
                color: s.primary,
                size: iconSize,
              )
            : Image.network(
                item.product.imageUrl,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Icon(
                  Icons.inventory_2_outlined,
                  color: s.primary,
                  size: iconSize,
                ),
              ),
      ),
    );
  }

  Widget _qNarrow(IconData icon, Color color, VoidCallback tap) => InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 22,
          height: 24,
          child: Icon(icon, size: 13, color: color),
        ),
      );

  Widget _q(IconData icon, Color color, bool compact, VoidCallback tap) =>
      InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: compact ? 26 : 32,
          height: compact ? 28 : 32,
          child: Icon(icon, size: compact ? 14 : 16, color: color),
        ),
      );
}
