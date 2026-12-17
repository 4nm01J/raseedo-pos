// =============================================================================
// PRICE & QUANTITY ENTRY DIALOG (`widgets/price_entry_dialog.dart`)
// Kya karta hai: Jab user kisi product card par tap karta hai, toh custom calculator keypad ke saath Unit Price aur Quantity enter karne ka popup dialog dikhata hai.
// Kaise kaam karta hai:
// 1. On-screen numeric keypad (`0-9`, `.`, `backspace`) se bina mobile keyboard khole super fast price entry hoti hai.
// 2. Quantity stepper (`-`, editable `TextField`, `+`) se एक साथ multiple pieces add kiye ja sakte hain.
// Core Logic: Real-time me `Subtotal = Entered Price * Quantity` calculate karke button par dikhata hai aur confirm karne par `PriceEntryResult(price, quantity)` return karta hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../models/product.dart';

// ------------------------------------------------------------
// PRICE ENTRY RESULT MODEL (`PriceEntryResult`)
// Kya karta hai: Dialog close hone par user ka chuna hua `price` aur `quantity` wapas caller screen (`HomeScreen` ya `ProductManagementScreen`) ko bhejta hai.
// ------------------------------------------------------------
class PriceEntryResult {
  final double price;
  final int quantity;
  PriceEntryResult({required this.price, required this.quantity});
}

// ------------------------------------------------------------
// SHOW PRICE ENTRY DIALOG HELPER (`showPriceEntryDialog`)
// Kya karta hai: `_PriceDialog` modal popup open karta hai.
// Kaise kaam karta hai: `showDialog<PriceEntryResult>` call karta hai aur user ke confirm/cancel karne ka wait karta hai.
// ------------------------------------------------------------
Future<PriceEntryResult?> showPriceEntryDialog(
  BuildContext context,
  Product product, {
  String? title,
  String? confirmLabel,
}) {
  return showDialog<PriceEntryResult>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .58),
    builder: (_) => _PriceDialog(
      product: product,
      title: title,
      confirmLabel: confirmLabel,
    ),
  );
}

class _PriceDialog extends StatefulWidget {
  final Product product;
  final String? title;
  final String? confirmLabel;

  const _PriceDialog({
    required this.product,
    this.title,
    this.confirmLabel,
  });

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  // Static currency formatter taaki har keypad tap par naya NumberFormat object na bane.
  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );

  // Keypad layout rows constant
  static const List<List<String>> _keypadRows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['.', '0', 'back'],
  ];

  late String value;
  int quantity = 1;
  late final TextEditingController _qtyController =
      TextEditingController(text: '$quantity');
  final _qtyFocusNode = FocusNode();

  // ---------------------------------------------------------------------------
  // INIT & DISPOSE
  // Kya karta hai: Agar product ki default price > 0 hai toh usko initial value me set karta hai, aur focus listener attach karta hai.
  // Kaise kaam karta hai: `dispose()` me controller aur focus node dono ko safely release karta hai.
  // Core Logic: Memory leak se bachata hai aur quantity input field lose focus hone par clean integer value restore karta hai.
  // ---------------------------------------------------------------------------
  @override
  void initState() {
    super.initState();
    value = widget.product.price > 0
        ? (widget.product.price == widget.product.price.roundToDouble()
            ? widget.product.price.toInt().toString()
            : widget.product.price.toString())
        : '';
    _qtyFocusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!_qtyFocusNode.hasFocus && mounted) {
      _setQuantity(quantity);
    }
  }

  @override
  void dispose() {
    _qtyFocusNode.removeListener(_onFocusChange);
    _qtyController.dispose();
    _qtyFocusNode.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // PRICE & QUANTITY CALCULATION LOGIC
  // Kya karta hai: Keypad digits append/delete karta hai, quantity clamp (>= 1) karta hai, aur line total nikalta hai.
  // Kaise kaam karta hai: Multiple decimal points (`.`) aur 8 digits se lamba input hone se rokta hai.
  // Core Logic: Invalid number format ya negative/zero quantity kabhi enter nahi hone deta.
  // ---------------------------------------------------------------------------
  double get _enteredPrice =>
      double.tryParse(value.isEmpty ? '0' : value) ?? 0.0;

  double get _lineTotal => _enteredPrice * quantity;

  void digit(String d) => setState(() {
        if (d == '.') {
          if (value.contains('.')) return;
          if (value.isEmpty) {
            value = '0.';
            return;
          }
          if (value.length < 8) value += '.';
          return;
        }
        if (value.contains('.') && value.split('.').last.length >= 2) return;
        if (value == '0') {
          value = d;
          return;
        }
        if (value.length < 8) value += d;
      });

  void back() {
    if (value.isNotEmpty) {
      setState(() => value = value.substring(0, value.length - 1));
    }
  }

  void _setQuantity(int q) {
    final clamped = q < 1 ? 1 : q;
    setState(() => quantity = clamped);
    _qtyController.text = '$clamped';
    _qtyController.selection =
        TextSelection.collapsed(offset: _qtyController.text.length);
  }

  void _onQuantityTyped(String text) {
    final parsed = int.tryParse(text);
    if (parsed != null) {
      setState(() => quantity = parsed < 1 ? 1 : parsed);
    }
  }

  void done() {
    Navigator.pop(
      context,
      PriceEntryResult(
        price: _enteredPrice,
        quantity: quantity,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // BUILD DIALOG UI
  // Kya karta hai: Product summary banner, Unit Price display box, 4x3 Numeric Keypad, Quantity Stepper aur Confirm Button render karta hai.
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final dialogTitle = widget.title ?? 'Add Item to Bill';
    final buttonPrefix = widget.confirmLabel ?? 'Add to Bill';

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Dialog Header & Close Button
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        dialogTitle,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // 2. Selected Product Info Card
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: s.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: s.primary.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: s.surface,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: widget.product.imageUrl.trim().isEmpty
                              ? Icon(
                                  Icons.inventory_2_outlined,
                                  color: s.primary,
                                )
                              : Image.network(
                                  widget.product.imageUrl,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.inventory_2_outlined,
                                    color: s.primary,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.product.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${widget.product.category} • Unit: ${widget.product.unit}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: s.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Unit Price Label & Clear Button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Unit Price (₹)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: s.onSurfaceVariant,
                      ),
                    ),
                    if (value.isNotEmpty)
                      InkWell(
                        onTap: () => setState(() => value = ''),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            'Clear',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: s.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),

                // 4. Entered Price & Live Subtotal Display (responsive: measures actual width and moves Subtotal to next line whenever it would overflow)
                Container(
                  width: double.infinity,
                  clipBehavior: Clip.hardEdge,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: s.surfaceContainerHighest.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: s.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, boxConstraints) {
                      final priceText = value.isEmpty ? '₹ 0' : '₹ $value';
                      final subtotalText =
                          'Subtotal: ${_moneyFormat.format(_lineTotal)}';
                      const priceStyle = TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      );
                      final subtotalStyle = TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: s.primary,
                      );
                      final textScaler = MediaQuery.textScalerOf(context);
                      final textDir = Directionality.of(context);

                      final pricePainter = TextPainter(
                        text: TextSpan(text: priceText, style: priceStyle),
                        maxLines: 1,
                        textDirection: textDir,
                        textScaler: textScaler,
                      )..layout();

                      final subtotalPainter = TextPainter(
                        text: TextSpan(
                          text: subtotalText,
                          style: subtotalStyle,
                        ),
                        maxLines: 1,
                        textDirection: textDir,
                        textScaler: textScaler,
                      )..layout();

                      // 10px gap + 20px chip horizontal padding + 8px breathing room
                      final double singleLineNeeded =
                          pricePainter.width + subtotalPainter.width + 38.0;
                      final bool stackToNextLine =
                          singleLineNeeded > boxConstraints.maxWidth;

                      final priceWidget = FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          priceText,
                          maxLines: 1,
                          style: priceStyle,
                        ),
                      );

                      final subtotalChip = Container(
                        constraints: BoxConstraints(
                          maxWidth: boxConstraints.maxWidth,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: s.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            subtotalText,
                            maxLines: 1,
                            style: subtotalStyle,
                          ),
                        ),
                      );

                      if (stackToNextLine) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            priceWidget,
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: subtotalChip,
                            ),
                          ],
                        );
                      }

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(child: priceWidget),
                          const SizedBox(width: 10),
                          subtotalChip,
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),

                // 5. On-Screen Calculator Keypad Grid
                for (final row in _keypadRows)
                  Row(
                    children: [
                      for (final k in row)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(3.5),
                            child: Material(
                              color: s.surfaceContainerHighest
                                  .withValues(alpha: .65),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                onTap: k == 'back' ? back : () => digit(k),
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  height: 46,
                                  child: Center(
                                    child: k == 'back'
                                        ? const Icon(
                                            Icons.backspace_outlined,
                                            size: 19,
                                          )
                                        : Text(
                                            k,
                                            style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 10),

                // 6. Quantity Stepper & Direct Number Input
                Text(
                  'Quantity (${widget.product.unit})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: s.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: s.surfaceContainerHighest.withValues(alpha: .4),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: quantity <= 1
                            ? null
                            : () => _setQuantity(quantity - 1),
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      SizedBox(
                        width: 64,
                        child: TextField(
                          controller: _qtyController,
                          focusNode: _qtyFocusNode,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: _onQuantityTyped,
                          onSubmitted: (_) => _setQuantity(quantity),
                        ),
                      ),
                      IconButton(
                        onPressed: () => _setQuantity(quantity + 1),
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 7. Submit / Add to Bill Button
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: done,
                    icon: const Icon(Icons.add_shopping_cart_rounded),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$buttonPrefix • ${_moneyFormat.format(_lineTotal)}',
                        maxLines: 1,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
