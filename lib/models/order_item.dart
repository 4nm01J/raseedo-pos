// =============================================================================
// ORDER ITEM MODEL (`models/order_item.dart`)
// Kya karta hai: Current bill (cart) ya saved invoice ke andar ek line item (Product + Quantity + Selling Price) ko represent karta hai.
// Kaise kaam karta hai: Har line item ko ek unique UUID deta hai aur uska `unitPrice` + `quantity` store karke `subtotal` calculate karta hai.
// Core Logic: Ek hi product ko alag-alag price par bechne (price variants) ke liye har `OrderItem` apna khud ka `unitPrice` aur unique `id` rakhta hai taaki do alag price wale same products aapas me merge ya overwrite na hon.
// =============================================================================

import 'package:uuid/uuid.dart';

import 'product.dart';

class OrderItem {
  // Static UUID generator taaki har baar naya Uuid() object memory me na banana pade.
  static const Uuid _uuid = Uuid();

  /// Unique identifier is line item ke liye taaki same product alag-alag prices par bina conflict ke cart me reh sake.
  final String id;

  /// Yeh line item kis product se juda hai uska reference.
  final Product product;

  /// Customer ne is item ki kitni quantity li hai.
  int quantity;

  /// Is specific order me is item ka kya unit price lagaya gaya hai (default catalog price ya manual entered price).
  double unitPrice;

  // ---------------------------------------------------------------------------
  // CONSTRUCTOR
  // Kya karta hai: `OrderItem` create karta hai; agar `id` pass na ki gayi ho toh naya UUID generate karta hai, aur `unitPrice` na dene par `product.price` use karta hai.
  // Kaise kaam karta hai: Initializer list me `unitPrice` aur `id` ko validate karke assign karta hai.
  // Core Logic: Ensure karta hai ki har cart item ke paas hamesha ek valid non-empty ID aur valid price ho.
  // ---------------------------------------------------------------------------
  OrderItem({
    String? id,
    required this.product,
    required this.quantity,
    double? unitPrice,
  })  : unitPrice = unitPrice ?? product.price,
        id = (id != null && id.trim().isNotEmpty) ? id.trim() : _uuid.v4();

  // ---------------------------------------------------------------------------
  // SUBTOTAL GETTER
  // Kya karta hai: Is line item ka total amount (`unitPrice * quantity`) return karta hai.
  // Kaise kaam karta hai: Direct multiplication se instant result deta hai.
  // Core Logic: Bill ka grand total isi `subtotal` ko jod kar banta hai.
  // ---------------------------------------------------------------------------
  double get subtotal => unitPrice * quantity;

  // ---------------------------------------------------------------------------
  // TO JSON (Serialization)
  // Kya karta hai: `OrderItem` ko JSON map me convert karta hai taaki SQLite aur Google Drive backup me save ho sake.
  // Kaise kaam karta hai: `id`, nested `product.toJson()`, `quantity`, aur `unitPrice` ko map me pack karta hai.
  // Core Logic: Nested product details bhi saath me save hoti hain taaki agar baad me catalog se product delete bhi ho jaye, tab bhi purane bills me item ka naam aur unit safe rahe.
  // ---------------------------------------------------------------------------
  Map<String, dynamic> toJson() => {
        'id': id,
        'product': product.toJson(),
        'quantity': quantity,
        'unitPrice': unitPrice,
      };

  // ---------------------------------------------------------------------------
  // FROM JSON (Deserialization)
  // Kya karta hai: SQLite ya Drive JSON se `OrderItem` wapas banata hai.
  // Kaise kaam karta hai: `quantity` aur `unitPrice` ko safely parse karta hai (agar quantity < 1 ho toh 1 kar deta hai).
  // Core Logic: Defensive parsing use ki gayi hai taaki purane ya external JSON data se app kabhi crash na ho.
  // ---------------------------------------------------------------------------
  factory OrderItem.fromJson(Map<String, dynamic> json) {
    final rawQty = json['quantity'];
    final int parsedQty = rawQty is int
        ? rawQty
        : (rawQty is num
            ? rawQty.toInt()
            : int.tryParse(rawQty?.toString() ?? '1') ?? 1);

    final rawPrice = json['unitPrice'];
    final double? parsedPrice = rawPrice is num
        ? rawPrice.toDouble()
        : double.tryParse(rawPrice?.toString() ?? '');
    final double? safePrice = (parsedPrice != null &&
            !parsedPrice.isNaN &&
            !parsedPrice.isInfinite &&
            parsedPrice >= 0)
        ? parsedPrice
        : null;

    final rawId = json['id']?.toString().trim();

    return OrderItem(
      id: (rawId != null && rawId.isNotEmpty) ? rawId : null,
      product: Product.fromJson(
        Map<String, dynamic>.from(json['product'] as Map? ?? {}),
      ),
      quantity: parsedQty < 1 ? 1 : parsedQty,
      unitPrice: safePrice,
    );
  }
}