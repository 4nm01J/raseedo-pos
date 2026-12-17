// =============================================================================
// THERMAL RECEIPT BUILDER (`services/receipt_builder.dart`)
// Kya karta hai: Thermal printer (58mm aur 80mm) aur on-screen Thermal Preview ke liye 100% character-for-character identical receipt lines, ESC/POS bytes, aur Thermal Roll PDF generate karta hai.
// Kaise kaam karta hai:
// 1. `buildFormattedReceiptLines()` har bill ko monospace character grid (32 chars 58mm ke liye, 48 chars 80mm ke liye) me format karta hai.
// 2. `buildReceiptBytes()` unhi lines ko Bluetooth ESC/POS thermal commands me convert karta hai.
// 3. `buildThermalRollPdf()` unhi lines se system printer ke liye roll PDF banata hai.
// Core Logic: Pre-compiled regular expressions, cached DateFormatters, aur cached ESC/POS `CapabilityProfile` use kiye gaye hain taaki lagataar fast billing aur printing ke waqt zero lag rahe.
// =============================================================================

import 'dart:convert' show latin1;
import 'dart:typed_data';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../constants.dart' as app_constants;
import '../models/bill.dart';
import 'printer_service.dart';

// ------------------------------------------------------------
// SHOP DETAILS & PRE-CACHED REGEX / FORMATTERS
// Kya karta hai: Shop constants, DateFormatters, RegExp objects, aur ESC/POS CapabilityProfile ko memory me cache karta hai.
// Kaise kaam karta hai: Static/top-level final variables banata hai jo poore app lifecycle me reuse hote hain.
// Core Logic: Har item line par naya `RegExp` ya `DateFormat` banane aur har print par `CapabilityProfile.load()` disk se padhne ka overhead khatam karta hai.
// ------------------------------------------------------------

const String kReceiptShopName = app_constants.kShopName;
const String kReceiptShopAddress = 'Main Road, Gandhinagar, Kolhapur';
const String kReceiptShopMobile = app_constants.kShopMobile;

final RegExp _multiSpaceRegex = RegExp(r'\s+');
final RegExp _nonPrintableAsciiRegex = RegExp(r'[^\x20-\x7E]');
final DateFormat _receiptDateFormatter = DateFormat('dd/MM/yy');
final DateFormat _receiptTimeFormatter = DateFormat('HH:mm:ss');
final DateFormat _testStampFormatter = DateFormat('dd/MM/yyyy  hh:mm a');

CapabilityProfile? _cachedCapabilityProfile;

/// ESC/POS `CapabilityProfile` ko ek hi baar load karke memory me cache karta hai.
Future<CapabilityProfile> _getCapabilityProfile() async {
  return _cachedCapabilityProfile ??= await CapabilityProfile.load();
}

// ------------------------------------------------------------
// RECEIPT LINE MODEL (`ReceiptLine`)
// Kya karta hai: Thermal receipt ki ek single formatted text line aur uski styling (`bold`, `center`, `isLargeTitle`, `isItemSection`) represent karta hai.
// Kaise kaam karta hai: `InvoiceScreen` preview UI aur `buildReceiptBytes` printer function dono isi model ki list consume karte hain.
// Core Logic: Screen preview aur physical paper printout ko 100% identical rakhne ke liye single data representation use hota hai.
// ------------------------------------------------------------
class ReceiptLine {
  final String text;
  final bool bold;
  final bool center;
  final bool isLargeTitle;
  final bool isItemSection;

  const ReceiptLine(
    this.text, {
    this.bold = false,
    this.center = false,
    this.isLargeTitle = false,
    this.isItemSection = false,
  });
}

// ------------------------------------------------------------
// PAPER WIDTH & STRING PADDING HELPERS
// Kya karta hai: Paper size ke hisaab se character width (58mm = 32 chars, 80mm = 48 chars) aur left/right alignment padding calculate karta hai.
// Kaise kaam karta hai: `_padLeft`, `_padRight`, aur `_twoColumnLine` strings ko exact character columns me fit karte hain.
// Core Logic: Monospace thermal printers me tables banane ke liye character counting aur space padding sabse reliable tarika hai.
// ------------------------------------------------------------
/// Dynamic bill-amount UPI payment URI banata hai QR code ke liye.
String buildUpiPaymentUri({
  required String upiId,
  required String shopName,
  required double amount,
  required String billId,
}) {
  final pa = Uri.encodeComponent(upiId.trim());
  final pn = Uri.encodeComponent(shopName.trim().isEmpty ? kReceiptShopName : shopName.trim());
  final am = amount.toStringAsFixed(2);
  final tn = Uri.encodeComponent('Bill #$billId');
  return 'upi://pay?pa=$pa&pn=$pn&am=$am&cu=INR&tn=$tn';
}

int receiptCharWidthForPaper(ReceiptPaperSize paperSize) {
  return paperSize == ReceiptPaperSize.mm80 ? 48 : 32;
}

String _padLeft(String value, int width) {
  if (value.length >= width) return value;
  return value.padLeft(width);
}

String _padRight(String value, int width) {
  if (value.length >= width) return value.substring(0, width);
  return value.padRight(width);
}

String _twoColumnLine(String left, String right, int totalWidth) {
  final maxLeft = totalWidth - right.length - 1;
  if (maxLeft <= 0) {
    final combined = '$left $right';
    return combined.length > totalWidth
        ? combined.substring(0, totalWidth)
        : combined;
  }
  final cleanLeft = left.length > maxLeft
      ? left.substring(0, maxLeft)
      : left.padRight(maxLeft);
  return '$cleanLeft $right';
}

// ------------------------------------------------------------
// WORD-WRAP ITEM NAME HELPER (`_wrapItemNameByWords`)
// Kya karta hai: Lambe product names (jaise "ASTAR PIECES") ko space boundaries par tod kar multi-line list banata hai.
// Kaise kaam karta hai: Pre-compiled `_multiSpaceRegex` se extra spaces clean karta hai aur words ko `maxWidth` ke andar fit karta hai.
// Core Logic: Kisi word ko beech se adhoora katne ("ASTAR PIECE" / "S") se bachata hai taaki receipt padhne me saaf lage.
// ------------------------------------------------------------
List<String> _wrapItemNameByWords(String name, int maxWidth) {
  final cleaned = name.trim().replaceAll(_multiSpaceRegex, ' ');
  if (cleaned.isEmpty) return [''];
  if (cleaned.length <= maxWidth) return [cleaned];

  final words = cleaned.split(' ');
  final lines = <String>[];
  var currentLine = '';

  for (final word in words) {
    if (currentLine.isEmpty) {
      if (word.length <= maxWidth) {
        currentLine = word;
      } else {
        var rem = word;
        while (rem.length > maxWidth) {
          lines.add(rem.substring(0, maxWidth));
          rem = rem.substring(maxWidth);
        }
        currentLine = rem;
      }
    } else if (currentLine.length + 1 + word.length <= maxWidth) {
      currentLine = '$currentLine $word';
    } else {
      lines.add(currentLine);
      if (word.length <= maxWidth) {
        currentLine = word;
      } else {
        var rem = word;
        while (rem.length > maxWidth) {
          lines.add(rem.substring(0, maxWidth));
          rem = rem.substring(maxWidth);
        }
        currentLine = rem;
      }
    }
  }

  if (currentLine.isNotEmpty) {
    lines.add(currentLine);
  }

  return lines;
}

// ------------------------------------------------------------
// FORMAT MONEY CELL (`_formatMoneyCell`)
// Kya karta hai: Price ya subtotal ko given character width me right-align karta hai bina aakhri digit kaate.
// Kaise kaam karta hai: Pehle `.toStringAsFixed(2)` try karta hai; agar number bohot bada ho toh `.toStringAsFixed(0)` fallback use karta hai.
// Core Logic: Bade amounts hone par bhi price ya total ki digits truncate nahi hoti.
// ------------------------------------------------------------
String _formatMoneyCell(double value, int width) {
  final fixed2 = value.toStringAsFixed(2);
  if (fixed2.length <= width) {
    return fixed2.padLeft(width);
  }
  final fixed0 = value.toStringAsFixed(0);
  if (fixed0.length <= width) {
    return fixed0.padLeft(width);
  }
  return fixed0;
}

// ------------------------------------------------------------
// BUILD FORMATTED RECEIPT LINES (`buildFormattedReceiptLines`)
// Kya karta hai: Ek `Bill` ke liye saari monospace `ReceiptLine` objects ki list तैयार karta hai.
// Kaise kaam karta hai:
// 1. Shop Header (Shop Name, Address, Phone) center-align karta hai.
// 2. Bill No, Date/Time, Customer Name (agar ho), Payment Mode aur Status add karta hai.
// 3. Items table header Font A me aur items rows Font B (4:3 dot ratio) me align karta hai.
// 4. Neeche Total Items, Total Qty, Grand Total aur Thank You footer lagata hai.
// Core Logic: Font A aur Font B ke exact dot-width calculation se har column (SR, ITEM, QTY, PRICE, AMOUNT) paper par 100% seedha align hota hai.
// ------------------------------------------------------------
List<ReceiptLine> buildFormattedReceiptLines(
  Bill bill,
  ReceiptPaperSize paperSize, {
  String? shopName,
  String? shopAddress,
  String? shopMobile,
}) {
  final effectiveShopName = (shopName != null && shopName.trim().isNotEmpty) ? shopName.trim() : kReceiptShopName;
  final effectiveShopAddress = (shopAddress != null && shopAddress.trim().isNotEmpty) ? shopAddress.trim() : app_constants.kShopAddress;
  final int width = receiptCharWidthForPaper(paperSize);
  final String dashed = '-' * width;
  final lines = <ReceiptLine>[];

  final date = _receiptDateFormatter.format(bill.date);
  final time = _receiptTimeFormatter.format(bill.date);
  final status = Bill.normalizePaymentStatus(bill.paymentStatus).toUpperCase();

  // ----------------------------------------------------------
  // HEADER SECTION (Shop Name -> Full Address -> Phone Number)
  // ----------------------------------------------------------
  lines.add(
    ReceiptLine(
      effectiveShopName.toUpperCase(),
      bold: true,
      center: true,
      isLargeTitle: true,
    ),
  );
  lines.add(
    ReceiptLine(
      effectiveShopAddress.toUpperCase(),
      center: true,
    ),
  );
  lines.add(ReceiptLine(dashed));

  // Bill Number aur Date/Time ek hi two-column line me
  lines.add(
    ReceiptLine(
      _twoColumnLine('BILL NO: ${bill.id}', '$date $time', width),
      bold: true,
    ),
  );

  // Customer line sirf tab print hoti hai jab customer ka naam enter kiya gaya ho
  if (bill.hasCustomerName) {
    lines.add(
      ReceiptLine(
        'CUSTOMER: ${bill.customerName!.trim().toUpperCase()}',
        bold: true,
      ),
    );
  }

  // Payment Mode aur Payment Status line
  lines.add(
    ReceiptLine(
      _twoColumnLine(
        'MODE: ${bill.paymentMode.toUpperCase()}',
        'STATUS: $status',
        width,
      ),
      bold: true,
    ),
  );
  lines.add(ReceiptLine(dashed));

  // ----------------------------------------------------------
  // TABLE HEADER COLUMNS (Standard Font A Width)
  // 58mm (32 chars): SR(2) + ITEM(9) + QTY(3) + PRICE(7) + AMOUNT(7) + 4 spaces = 32
  // 80mm (48 chars): SR(3) + ITEM(20) + QTY(4) + PRICE(8) + AMOUNT(9) + 4 spaces = 48
  // ----------------------------------------------------------
  final bool is80 = paperSize == ReceiptPaperSize.mm80;
  final int srW = is80 ? 3 : 2;
  final int qtyW = is80 ? 4 : 3;
  final int priceW = is80 ? 8 : 7;
  final int amtW = is80 ? 9 : 7;
  final int itemW = width - (srW + qtyW + priceW + amtW + 4);

  final String headerRow = [
    _padRight('SR', srW),
    _padRight('ITEM', itemW),
    _padLeft('QTY', qtyW),
    _padLeft('PRICE', priceW),
    _padLeft('AMOUNT', amtW),
  ].join(' ');

  lines.add(ReceiptLine(headerRow, bold: true));
  lines.add(ReceiptLine(dashed));

  // ----------------------------------------------------------
  // ITEMS SECTION (Font B on thermal printer & scaled-down font in preview/PDF)
  // 58mm par Font B me 42 chars/line hote hain aur 80mm par 64 chars/line (exact 4:3 ratio).
  // ----------------------------------------------------------
  final int itemSrW = is80 ? 4 : 3;
  final int itemNameW = is80 ? 28 : 13;
  final int itemQtyW = is80 ? 5 : 3;
  final int itemPriceW = is80 ? 11 : 10;
  final int itemAmtW = is80 ? 12 : 9;

  for (int i = 0; i < bill.items.length; i++) {
    final item = bill.items[i];
    final srStr = _padRight('${i + 1}', itemSrW);
    final nameUpper = item.product.name.trim().toUpperCase();
    final wrappedName = _wrapItemNameByWords(nameUpper, itemNameW);

    final qtyStr = _padLeft('${item.quantity}', itemQtyW);
    final priceStr = _formatMoneyCell(item.unitPrice, itemPriceW);
    final amtStr = _formatMoneyCell(item.subtotal, itemAmtW);

    final firstLineName = _padRight(wrappedName.first, itemNameW);

    final rowText = [
      srStr,
      firstLineName,
      qtyStr,
      priceStr,
      amtStr,
    ].join(' ');
    lines.add(ReceiptLine(rowText, isItemSection: true));

    // Agar item ka naam lamba hai, toh baaki words agli line(s) me indent karke add karta hai
    for (int w = 1; w < wrappedName.length; w++) {
      lines.add(
        ReceiptLine(
          '${' ' * (itemSrW + 1)}${_padRight(wrappedName[w], itemNameW)}',
          isItemSection: true,
        ),
      );
    }
  }

  lines.add(ReceiptLine(dashed));

  // ----------------------------------------------------------
  // TOTALS & FOOTER SECTION
  // Left side par `ITEMS: <count>` aur `QTY` column ke exact neeche `QTY: <totalQuantity>` align karta hai.
  // ----------------------------------------------------------
  final int qtyColEnd = srW + 1 + itemW + 1 + qtyW;
  final String leftTotalLabel = 'ITEMS: ${bill.items.length}';
  final String rightQtyLabelAndValue =
      'QTY:${_padLeft('${bill.totalQuantity}', qtyW)}';
  final String totalsRow = _twoColumnLine(
    leftTotalLabel,
    rightQtyLabelAndValue,
    qtyColEnd,
  );

  lines.add(ReceiptLine(totalsRow, bold: true));
  lines.add(ReceiptLine(dashed));

  lines.add(
    ReceiptLine(
      _twoColumnLine(
        'GRAND TOTAL',
        'Rs. ${bill.total.toStringAsFixed(2)}',
        width,
      ),
      bold: true,
      isLargeTitle: true,
    ),
  );
  lines.add(ReceiptLine(dashed));

  lines.add(
    const ReceiptLine(
      'THANK YOU... VISIT AGAIN',
      center: true,
      bold: true,
    ),
  );
  lines.add(
    const ReceiptLine(
      'NO RETURN... NO EXCHANGE',
      center: true,
    ),
  );

  return lines;
}

// ------------------------------------------------------------
// BUILD ESC/POS RECEIPT BYTES (`buildReceiptBytes`)
// Kya karta hai: Bluetooth thermal printer ke liye raw ESC/POS command bytes generate karta hai.
// Kaise kaam karta hai: Cached `CapabilityProfile` aur `Generator` use karke har `ReceiptLine` ko ASCII text + Font A/B styles me encode karta hai.
// Core Logic: Tight line spacing (`ESC 2` = `[0x1B, 0x32]`) set karta hai aur `₹` ko `'Rs.'` me replace karta hai taaki thermal printer par garbage characters kabhi print na hon.
// ------------------------------------------------------------
Future<List<int>> buildReceiptBytes(
  Bill bill,
  ReceiptPaperSize paperSize, {
  String? shopName,
  String? shopAddress,
  String? shopMobile,
  String? upiId,
}) async {
  final profile = await _getCapabilityProfile();

  final generator = Generator(
    paperSize == ReceiptPaperSize.mm58 ? PaperSize.mm58 : PaperSize.mm80,
    profile,
    codec: latin1,
  );

  final lines = buildFormattedReceiptLines(
    bill,
    paperSize,
    shopName: shopName,
    shopAddress: shopAddress,
    shopMobile: shopMobile,
  );
  var bytes = <int>[];

  bytes += generator.reset();

  // Standard tight line spacing command (ESC 2)
  bytes += const [0x1B, 0x32];

  for (final line in lines) {
    if (line.text.isEmpty) {
      bytes += generator.emptyLines(1);
      continue;
    }

    final align = line.center ? PosAlign.center : PosAlign.left;
    final styles = PosStyles(
      align: align,
      bold: line.bold,
      fontType: line.isItemSection ? PosFontType.fontB : PosFontType.fontA,
      height: PosTextSize.size1,
      width: PosTextSize.size1,
    );

    final safeAscii = line.text
        .replaceAll('₹', 'Rs.')
        .replaceAll(_nonPrintableAsciiRegex, '');
    bytes += generator.text(safeAscii, styles: styles);
  }

  final cleanUpi = upiId?.trim() ?? '';
  if (cleanUpi.isNotEmpty && bill.total > 0) {
    final width = receiptCharWidthForPaper(paperSize);
    final dashed = '-' * width;
    final effectiveName =
        (shopName != null && shopName.trim().isNotEmpty)
            ? shopName.trim()
            : kReceiptShopName;
    final upiUri = buildUpiPaymentUri(
      upiId: cleanUpi,
      shopName: effectiveName,
      amount: bill.total,
      billId: bill.id,
    );
    bytes += generator.text(dashed);
    bytes += generator.text(
      'SCAN & PAY VIA UPI',
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    bytes += generator.qrcode(
      upiUri,
      size: QRSize.size5,
      cor: QRCorrection.M,
    );
    bytes += generator.text(
      'UPI: $cleanUpi',
      styles: const PosStyles(align: PosAlign.center),
    );
    bytes += generator.text(
      'AMT: Rs. ${bill.total.toStringAsFixed(2)}',
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
  }

  bytes += generator.feed(3);
  bytes += generator.cut();

  return bytes;
}

// ------------------------------------------------------------
// BUILD THERMAL ROLL PDF (`buildThermalRollPdf`)
// Kya karta hai: System print dialog / Wi-Fi / USB printer ke liye 58mm ya 80mm roll-size PDF generate karta hai.
// Kaise kaam karta hai: `buildFormattedReceiptLines` ki exact lines ko Courier monospace font me `PdfPageFormat.roll57` ya `roll80` par render karta hai.
// Core Logic: Agar Bluetooth printer na ho, tab bhi system spooler se 100% same thermal receipt format print ho jata hai.
// ------------------------------------------------------------
Future<Uint8List> buildThermalRollPdf(
  Bill bill,
  ReceiptPaperSize paperSize, {
  String? shopName,
  String? shopAddress,
  String? shopMobile,
  String? upiId,
}) async {
  final doc = pw.Document();
  final lines = buildFormattedReceiptLines(
    bill,
    paperSize,
    shopName: shopName,
    shopAddress: shopAddress,
    shopMobile: shopMobile,
  );
  final rollFormat = paperSize == ReceiptPaperSize.mm80
      ? PdfPageFormat.roll80
      : PdfPageFormat.roll57;

  final double baseFontSize = paperSize == ReceiptPaperSize.mm80 ? 8.5 : 7.5;
  final double itemFontSize =
      paperSize == ReceiptPaperSize.mm80 ? (8.5 * 48 / 64) : (7.5 * 32 / 42);

  final courierRegular = pw.Font.courier();
  final courierBold = pw.Font.courierBold();

  doc.addPage(
    pw.Page(
      pageFormat: rollFormat,
      margin: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      build: (context) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            for (final line in lines)
              line.text.isEmpty
                  ? pw.SizedBox(height: 6)
                  : pw.Padding(
                      padding: pw.EdgeInsets.symmetric(
                        vertical: line.isItemSection ? 0.5 : 0.8,
                      ),
                      child: pw.Text(
                        line.text,
                        textAlign: line.center
                            ? pw.TextAlign.center
                            : pw.TextAlign.left,
                        style: pw.TextStyle(
                          font: line.bold ? courierBold : courierRegular,
                          fontSize:
                              line.isItemSection ? itemFontSize : baseFontSize,
                        ),
                      ),
                    ),
            if ((upiId?.trim().isNotEmpty ?? false) && bill.total > 0) ...[
              pw.SizedBox(height: 6),
              pw.Text(
                '-' * receiptCharWidthForPaper(paperSize),
                style: pw.TextStyle(font: courierRegular, fontSize: baseFontSize),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'SCAN & PAY VIA UPI',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: courierBold, fontSize: baseFontSize),
              ),
              pw.SizedBox(height: 6),
              pw.Center(
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: buildUpiPaymentUri(
                    upiId: upiId!.trim(),
                    shopName: (shopName != null && shopName.trim().isNotEmpty)
                        ? shopName.trim()
                        : kReceiptShopName,
                    amount: bill.total,
                    billId: bill.id,
                  ),
                  width: 88,
                  height: 88,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'UPI: ${upiId.trim()}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: courierRegular, fontSize: baseFontSize),
              ),
              pw.Text(
                'AMT: Rs. ${bill.total.toStringAsFixed(2)}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: courierBold, fontSize: baseFontSize),
              ),
            ],
          ],
        );
      },
    ),
  );

  return doc.save();
}

// ------------------------------------------------------------
// BUILD TEST RECEIPT BYTES (`buildTestReceiptBytes`)
// Kya karta hai: Printer Settings screen ke "Test Print" button ke liye sample ESC/POS receipt bytes banata hai.
// Kaise kaam karta hai: Shop header, paper size, aur current timestamp ke saath short test receipt generate karta hai.
// Core Logic: User ko billing shuru karne se pehle verify karne deta hai ki printer sahi se connect aur print kar raha hai.
// ------------------------------------------------------------
Future<List<int>> buildTestReceiptBytes(
  ReceiptPaperSize paperSize, {
  String? shopName,
  String? shopAddress,
  String? shopMobile,
}) async {
  final effectiveShopName = (shopName != null && shopName.trim().isNotEmpty)
      ? shopName.trim()
      : kReceiptShopName;
  final effectiveShopAddress =
      (shopAddress != null && shopAddress.trim().isNotEmpty)
          ? shopAddress.trim()
          : app_constants.kShopAddress;
  final profile = await _getCapabilityProfile();

  final generator = Generator(
    paperSize == ReceiptPaperSize.mm58 ? PaperSize.mm58 : PaperSize.mm80,
    profile,
    codec: latin1,
  );

  final stamp = _testStampFormatter.format(DateTime.now());
  final width = receiptCharWidthForPaper(paperSize);
  final dashed = '-' * width;

  var bytes = <int>[];
  bytes += generator.reset();
  bytes += const [0x1B, 0x32];
  bytes += generator.text(
    effectiveShopName.toUpperCase(),
    styles: const PosStyles(align: PosAlign.center, bold: true),
  );
  bytes += generator.text(
    effectiveShopAddress.toUpperCase(),
    styles: const PosStyles(align: PosAlign.center),
  );
  bytes += generator.text(dashed);
  bytes += generator.text('TEST PRINT', styles: const PosStyles(bold: true));
  bytes += generator.text('Paper   : ${paperSize.label}');
  bytes += generator.text('Printer : OK');
  bytes += generator.text('Time    : $stamp');
  bytes += generator.text(dashed);
  bytes += generator.text(
    'If you can read this clearly,',
    styles: const PosStyles(align: PosAlign.center),
  );
  bytes += generator.text(
    'the printer is ready.',
    styles: const PosStyles(align: PosAlign.center),
  );
  bytes += generator.feed(3);
  bytes += generator.cut();

  return bytes;
}
