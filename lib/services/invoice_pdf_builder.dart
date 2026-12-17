// =============================================================================
// INVOICE PDF BUILDER (`services/invoice_pdf_builder.dart`)
// Kya karta hai: Kisi bhi `Bill` object se A4 size ka clean, professional PDF bill generate karta hai (Share PDF aur Google Drive upload ke liye).
// Kaise kaam karta hai: `pdf` package (`pw.MultiPage`) ka use karke Shop Header, Bill To / Invoice Details, 5-column Items Table, aur Bottom Summary (Total, Amount in Words, Received, Balance) draw karta hai.
// Core Logic:
// 1. top title heading ko PDF bills se completely hata diya gaya hai (jaisa user ne request kiya hai).
// 2. Offline vector Indian Rupee symbol (`₹`) custom `PdfGraphics` se draw kiya jata hai taaki bina external font ke har mobile/PC aur Google Drive viewer par `₹` symbol ekdam crisp dikhe.
// 3. Logo image aur DateFormatters ko memory me cache kiya gaya hai taaki lagataar bohot saare bills ke PDF banate waqt memory ya CPU lag na ho.
// =============================================================================

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../constants.dart' as app_constants;
import 'db_helper.dart';
import 'receipt_builder.dart';
import '../models/bill.dart';

// ------------------------------------------------------------
// SHOP DETAILS & CACHED FORMATTERS
// Kya karta hai: Shop ke constants aur DateFormat objects ko ek baar initialize karke reuse karta hai.
// Kaise kaam karta hai: `static`/`final` formatters har PDF generation par naya formatter object banane ka kharcha bachate hain.
// Core Logic: Batch Google Drive sync ke dauran jab kai bills ke PDFs bante hain, toh cached logo aur formatters speed badhate hain.
// ------------------------------------------------------------

const String kShopName = app_constants.kShopName;
const String kShopAddress = 'Main Road, Gandhinagar, Kolhapur';
const String kShopMobile = app_constants.kShopMobile;

final DateFormat _pdfDateFormatter = DateFormat('dd-MM-yyyy');
final DateFormat _pdfTimeFormatter = DateFormat('hh:mm a');

// ------------------------------------------------------------
// LOAD & CACHE SHOP LOGO (`_getLogoImage`)
// Kya karta hai: `assets/logo.png` ko sirf ek baar asset bundle se load karke `_cachedLogoImage` me save kar leta hai.
// Kaise kaam karta hai: Pehli call par `rootBundle.load` chalta hai; agli har call par seedha memory se `_cachedLogoImage` return hota hai.
// Core Logic: Disk I/O ko har bill PDF generation par repeat hone se rokta hai.
// ------------------------------------------------------------
/// Sirf tabhi PDF logo load karta hai jab user ne Business Details me apna custom Shop Logo upload kiya ho.
/// Agar custom logo upload nahi hua hai, toh `null` return karta hai taaki PDF header me koi empty/placeholder logo box na dikhe.
Future<pw.MemoryImage?> _getLogoImage({String? customLogoPath}) async {
  if (!kIsWeb && customLogoPath != null && customLogoPath.trim().isNotEmpty) {
    try {
      final file = File(customLogoPath);
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        return pw.MemoryImage(bytes);
      }
    } catch (_) {}
  }
  return null;
}

// ------------------------------------------------------------
// VECTOR INDIAN RUPEE SYMBOL (₹) FOR OFFLINE PDF RENDERING
// Kya karta hai: PDF canvas par vector lines aur curves se Indian Rupee symbol (`₹`) draw karta hai.
// Kaise kaam karta hai: `pw.CustomPaint` aur `PdfGraphics` ke `moveTo`, `lineTo`, aur `curveTo` methods se top bar, middle bar, loop aur diagonal leg draw karta hai.
// Core Logic: Standard Helvetica PDF font me `₹` glyph nahi hota (box ban jata hai), isliye vector drawing se 100% offline aur crisp `₹` symbol milta hai.
// ------------------------------------------------------------
pw.Widget _rupeeSymbol({
  double size = 9.5,
  bool bold = false,
  PdfColor color = PdfColors.black,
}) {
  final double w = size * 0.68;
  final double h = size * 0.86;
  final double stroke = bold ? (size * 0.125) : (size * 0.095);

  return pw.Padding(
    padding: pw.EdgeInsets.only(right: size * 0.12, bottom: size * 0.04),
    child: pw.CustomPaint(
      size: PdfPoint(w, h),
      painter: (PdfGraphics canvas, PdfPoint s) {
        canvas
          ..setStrokeColor(color)
          ..setLineWidth(stroke)
          ..setLineCap(PdfLineCap.round)
          ..setLineJoin(PdfLineJoin.round);

        // Top horizontal bar draw karta hai
        canvas
          ..moveTo(s.x * 0.08, s.y * 0.90)
          ..lineTo(s.x * 0.92, s.y * 0.90)
          ..strokePath();

        // Middle horizontal bar draw karta hai
        canvas
          ..moveTo(s.x * 0.08, s.y * 0.64)
          ..lineTo(s.x * 0.92, s.y * 0.64)
          ..strokePath();

        // Curved loop aur neeche ka diagonal leg draw karta hai
        canvas
          ..moveTo(s.x * 0.16, s.y * 0.90)
          ..lineTo(s.x * 0.48, s.y * 0.90)
          ..curveTo(
            s.x * 0.84,
            s.y * 0.90,
            s.x * 0.84,
            s.y * 0.40,
            s.x * 0.44,
            s.y * 0.40,
          )
          ..lineTo(s.x * 0.16, s.y * 0.40)
          ..lineTo(s.x * 0.84, s.y * 0.04)
          ..strokePath();
      },
    ),
  );
}

// ------------------------------------------------------------
// MONEY WITH RUPEE WIDGET (`_moneyWithRupee`)
// Kya karta hai: Vector `₹` symbol ke aage formatted amount (`0.00`) lagata hai.
// Kaise kaam karta hai: `pw.Row` me `_rupeeSymbol` aur `pw.Text(amount.toStringAsFixed(2))` ko এক साथ align karta hai.
// Core Logic: Table cells aur total rows me right-aligned currency amount dikhane ke liye use hota hai.
// ------------------------------------------------------------
pw.Widget _moneyWithRupee(
  double amount, {
  double fontSize = 9.5,
  bool bold = false,
  pw.MainAxisAlignment alignment = pw.MainAxisAlignment.end,
}) {
  return pw.Row(
    mainAxisSize: pw.MainAxisSize.min,
    mainAxisAlignment: alignment,
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      _rupeeSymbol(size: fontSize, bold: bold),
      pw.Text(
        amount.toStringAsFixed(2),
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: PdfColors.black,
        ),
      ),
    ],
  );
}

// ------------------------------------------------------------
// AMOUNT IN WORDS (INDIAN NUMBERING SYSTEM: CRORE, LAKH, THOUSAND)
// Kya karta hai: Numeric bill total (jaise `1250.50`) ko Indian English words (`One Thousand Two Hundred Fifty Rupees and Fifty Paise only`) me convert karta hai.
// Kaise kaam karta hai: Number ko Crore, Lakh, Thousand, Hundred aur Tens/Ones me tod kar recursive helper `convertInt` se words me join karta hai.
// Core Logic: Indian billing standard ke hisaab se Rupees aur Paise dono ko accurately words me badalta hai.
// ------------------------------------------------------------
String _numberToIndianWords(double amount) {
  final int rupees = amount.floor();
  final int paise = ((amount - rupees) * 100).round();

  if (rupees == 0 && paise == 0) {
    return 'Zero Rupees only';
  }

  const List<String> ones = [
    '',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];

  const List<String> tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];

  // 1 se 99 tak ke 2-digit number ko words me convert karne ka inner helper.
  String twoDigits(int n) {
    if (n == 0) return '';
    if (n < 20) return ones[n];
    final int t = n ~/ 10;
    final int o = n % 10;
    return o == 0 ? tens[t] : '${tens[t]} ${ones[o]}';
  }

  // Poore integer part ko Crore -> Lakh -> Thousand -> Hundred me break karke words banata hai.
  String convertInt(int n) {
    if (n == 0) return '';
    final List<String> parts = [];

    final int crore = n ~/ 10000000;
    int rem = n % 10000000;
    if (crore > 0) {
      parts.add('${convertInt(crore)} Crore');
    }

    final int lakh = rem ~/ 100000;
    rem %= 100000;
    if (lakh > 0) {
      parts.add('${twoDigits(lakh)} Lakh');
    }

    final int thousand = rem ~/ 1000;
    rem %= 1000;
    if (thousand > 0) {
      parts.add('${twoDigits(thousand)} Thousand');
    }

    final int hundred = rem ~/ 100;
    rem %= 100;
    if (hundred > 0) {
      parts.add('${ones[hundred]} Hundred');
    }

    if (rem > 0) {
      parts.add(twoDigits(rem));
    }

    return parts.join(' ').trim();
  }

  final String rupeeWords =
      rupees > 0 ? '${convertInt(rupees)} Rupees' : '';
  final String paiseWords =
      paise > 0 ? '${twoDigits(paise)} Paise' : '';

  if (rupeeWords.isNotEmpty && paiseWords.isNotEmpty) {
    return '$rupeeWords and $paiseWords only';
  } else if (rupeeWords.isNotEmpty) {
    return '$rupeeWords only';
  } else {
    return '$paiseWords only';
  }
}

// ------------------------------------------------------------
// BUILD INVOICE PDF (WITHOUT "INVOICE" TITLE)
// Kya karta hai: Given `Bill` ke liye complete A4 PDF document bytes (`Uint8List`) generate karta hai.
// Kaise kaam karta hai:
// 1. Upar se top title text hata diya gaya hai taaki bill seedha clean Shop Header box se start ho.
// 2. Column flex widths (`col0W`..`col4W`) aisi rakhi gayi hain ki upar ka "Bill To | Invoice Details" divider, beech ka Items table divider, aur neeche ka Summary divider 100% straight vertical line me align hon.
// 3. Agar bill me bohot saare items hon, toh `pw.MultiPage` automatically multi-page pagination handle kar leta hai bina overflow error ke.
// Core Logic: Clean layout, fast rendering, aur multi-page support ensure karta hai.
// ------------------------------------------------------------
Future<Uint8List> buildInvoicePdf(Bill bill) async {
  final doc = pw.Document();

  final shopName = (await DBHelper.getStringSetting('shop_name'))?.trim();
  final shopAddress = (await DBHelper.getStringSetting('shop_address'))?.trim();
  final shopMobile = (await DBHelper.getStringSetting('owner_phone'))?.trim();
  final upiId = (await DBHelper.getStringSetting('shop_upi_id'))?.trim() ?? '';
  final customLogoPath = await DBHelper.getStringSetting('shop_logo_path');

  final effectiveShopName = (shopName != null && shopName.isNotEmpty) ? shopName : kShopName;
  final effectiveShopAddress = (shopAddress != null && shopAddress.isNotEmpty) ? shopAddress : app_constants.kShopAddress;
  final effectiveShopMobile = (shopMobile != null && shopMobile.isNotEmpty) ? shopMobile : kShopMobile;

  final logoImage = await _getLogoImage(customLogoPath: customLogoPath);

  // Cached DateFormatters se date aur time string banata hai.
  final billingDate = _pdfDateFormatter.format(bill.date);
  final billingTime = _pdfTimeFormatter.format(bill.date);
  final isPaid = bill.isPaid;
  final statusText = isPaid ? 'Paid' : 'Pending';

  // Bill totals aur amount-in-words calculate karta hai.
  final double totalAmount = bill.total;
  final double receivedAmount = isPaid ? totalAmount : 0.0;
  final double balanceAmount = isPaid ? 0.0 : totalAmount;
  final String amountInWords = _numberToIndianWords(totalAmount);

  const PdfColor headerFill = PdfColor.fromInt(0xFFE6E6E6);
  const pw.BorderSide solidBorder = pw.BorderSide(
    color: PdfColors.black,
    width: 0.9,
  );

  // 5-Column Items Table ke exact flex proportions:
  // - col0W + col1W = 0.50 + 3.30 = 3.80 (Left half: # + Item Name)
  // - col2W + col3W + col4W = 1.10 + 1.35 + 1.35 = 3.80 (Right half: Qty + Price + Amount)
  // Isse upar ke 2-column table aur neeche ke summary table ki vertical borders 100% pixel-perfect match hoti hain.
  const double col0W = 0.50; // #
  const double col1W = 3.30; // Item Name
  const double col2W = 1.10; // Quantity
  const double col3W = 1.35; // Price/ Unit (₹)
  const double col4W = 1.35; // Amount(₹)

  const double billToLeftFlex = col0W + col1W; // 3.80
  const double invoiceDetailsRightFlex = col2W + col3W + col4W; // 3.80

  const double leftSummaryFlex = col0W + col1W + col2W; // 4.90
  const double rightSummaryFlex = col3W + col4W; // 2.70

  // Chhote bills me table ki minimum height clean rakhne ke liye blank filler rows add karta hai.
  const int minTableRows = 6;
  final int fillerCount =
      bill.items.length < minTableRows ? (minTableRows - bill.items.length) : 0;

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 28),
      build: (context) {
        return [
          // NOTE: User ke instruction ke mutabiq upar se top title word hata diya gaya hai.
          // Ab PDF seedha main bordered invoice box se start hota hai.

          // ------------------------------------------------
          // MAIN OUTER BORDERED BOX
          // Kya karta hai: Shop Header, Customer/Invoice Details, Items Table, aur Summary ko ek clean outer border me wrap karta hai.
          // ------------------------------------------------
          pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.black, width: 0.9),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // 1. SHOP HEADER (LOGO + SHOP NAME / ADDRESS / PHONE)
                // Kya karta hai: Left side par shop ka logo aur right side par Raseedo ka naam, address aur phone number dikhata hai.
                pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(bottom: solidBorder),
                  ),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      if (logoImage != null) ...[
                        pw.Container(
                          width: 78,
                          height: 78,
                          padding: const pw.EdgeInsets.all(4),
                          child: pw.Image(
                            logoImage,
                            fit: pw.BoxFit.contain,
                          ),
                        ),
                        pw.SizedBox(width: 14),
                      ],
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          mainAxisAlignment: pw.MainAxisAlignment.center,
                          children: [
                            pw.Text(
                              effectiveShopName,
                              style: pw.TextStyle(
                                fontSize: 18,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColors.black,
                              ),
                            ),
                            pw.SizedBox(height: 4),
                            pw.Text(
                              effectiveShopAddress,
                              style: const pw.TextStyle(
                                fontSize: 10.5,
                                color: PdfColors.black,
                              ),
                            ),
                            pw.SizedBox(height: 3),
                            pw.Text(
                              'Phone: $effectiveShopMobile',
                              style: const pw.TextStyle(
                                fontSize: 10.5,
                                color: PdfColors.black,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. BILL TO & INVOICE DETAILS TABLE
                // Kya karta hai: Left column me Customer Name ('Walk-in Customer' agar naam na ho) aur Right column me Bill No, Date/Time, aur Payment Status dikhata hai.
                pw.Table(
                  columnWidths: const {
                    0: pw.FlexColumnWidth(billToLeftFlex),
                    1: pw.FlexColumnWidth(invoiceDetailsRightFlex),
                  },
                  border: const pw.TableBorder(
                    verticalInside: solidBorder,
                    horizontalInside: solidBorder,
                    bottom: solidBorder,
                  ),
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: headerFill),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          child: pw.Text(
                            'Bill To:',
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          child: pw.Text(
                            'Invoice Details:',
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.fromLTRB(8, 7, 8, 8),
                          child: pw.Text(
                            bill.hasCustomerName
                                ? bill.customerName!.trim()
                                : 'Walk-in Customer',
                            style: pw.TextStyle(
                              fontSize: 10.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.fromLTRB(8, 6, 8, 7),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                'No: ${bill.id}',
                                style: const pw.TextStyle(fontSize: 10),
                              ),
                              pw.SizedBox(height: 2.5),
                              pw.Text(
                                'Date: $billingDate, $billingTime',
                                style: const pw.TextStyle(fontSize: 10),
                              ),
                              pw.SizedBox(height: 2.5),
                              pw.Text(
                                'Payment Status: $statusText',
                                style: const pw.TextStyle(fontSize: 10),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // 3. ITEMS TABLE (#, Item Name, Quantity, Price/ Unit (₹), Amount(₹))
                // Kya karta hai: Bill ke saare purchased items ko serial number, quantity, unit price aur subtotal ke saath table me dikhata hai.
                pw.Table(
                  columnWidths: const {
                    0: pw.FlexColumnWidth(col0W),
                    1: pw.FlexColumnWidth(col1W),
                    2: pw.FlexColumnWidth(col2W),
                    3: pw.FlexColumnWidth(col3W),
                    4: pw.FlexColumnWidth(col4W),
                  },
                  border: const pw.TableBorder(
                    verticalInside: solidBorder,
                    bottom: solidBorder,
                  ),
                  children: [
                    // Table Header Row
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(
                        color: headerFill,
                        border: pw.Border(bottom: solidBorder),
                      ),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(
                            '#',
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(
                            'Item Name',
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(
                            'Quantity',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.end,
                            children: [
                              pw.Text(
                                'Price/ Unit',
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.Row(
                                mainAxisSize: pw.MainAxisSize.min,
                                mainAxisAlignment: pw.MainAxisAlignment.end,
                                children: [
                                  pw.Text(
                                    '(',
                                    style: pw.TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                  _rupeeSymbol(size: 8.5, bold: true),
                                  pw.Text(
                                    ')',
                                    style: pw.TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Row(
                            mainAxisSize: pw.MainAxisSize.min,
                            mainAxisAlignment: pw.MainAxisAlignment.end,
                            children: [
                              pw.Text(
                                'Amount(',
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              _rupeeSymbol(size: 8.5, bold: true),
                              pw.Text(
                                ')',
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    // Item Rows: Har order item ke liye ek row generate karta hai
                    for (int i = 0; i < bill.items.length; i++)
                      pw.TableRow(
                        children: [
                          _itemCell('${i + 1}'),
                          _itemCell(bill.items[i].product.name),
                          _itemCell(
                            '${bill.items[i].quantity}',
                            align: pw.TextAlign.right,
                          ),
                          _itemCell(
                            bill.items[i].unitPrice.toStringAsFixed(2),
                            align: pw.TextAlign.right,
                          ),
                          _itemCell(
                            bill.items[i].subtotal.toStringAsFixed(2),
                            align: pw.TextAlign.right,
                          ),
                        ],
                      ),

                    // Blank filler rows taaki kam items hone par bhi table ka look balanced rahe
                    for (int f = 0; f < fillerCount; f++)
                      pw.TableRow(
                        children: [
                          pw.SizedBox(height: 18),
                          pw.SizedBox(height: 18),
                          pw.SizedBox(height: 18),
                          pw.SizedBox(height: 18),
                          pw.SizedBox(height: 18),
                        ],
                      ),

                    // Table Footer Row ("Total" Quantity aur Total Amount)
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(
                        border: pw.Border(top: solidBorder),
                      ),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(''),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(
                            'Total',
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(
                            '${bill.totalQuantity}',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: pw.Text(''),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: _moneyWithRupee(
                            totalAmount,
                            fontSize: 10,
                            bold: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                // 4. BOTTOM SUMMARY SECTION (Total, Invoice Amount In Words, Received, Balance)
                // Kya karta hai: Right side ke box me Grand Total, Amount in Words, Received amount aur Balance due dikhata hai.
                pw.Table(
                  columnWidths: const {
                    0: pw.FlexColumnWidth(leftSummaryFlex),
                    1: pw.FlexColumnWidth(rightSummaryFlex),
                  },
                  border: const pw.TableBorder(
                    verticalInside: solidBorder,
                  ),
                  children: [
                    pw.TableRow(
                      children: [
                        pw.SizedBox(),
                        pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                            // Total : ₹ ...
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                              decoration: const pw.BoxDecoration(
                                border: pw.Border(bottom: solidBorder),
                              ),
                              child: pw.Row(
                                children: [
                                  pw.Expanded(
                                    child: pw.Text(
                                      'Total',
                                      style: pw.TextStyle(
                                        fontSize: 10,
                                        fontWeight: pw.FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  pw.Text(
                                    ':   ',
                                    style: pw.TextStyle(
                                      fontSize: 10,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                  _moneyWithRupee(
                                    totalAmount,
                                    fontSize: 10,
                                    bold: true,
                                  ),
                                ],
                              ),
                            ),

                            // Invoice Amount In Words Heading
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 5,
                              ),
                              decoration: const pw.BoxDecoration(
                                border: pw.Border(bottom: solidBorder),
                              ),
                              child: pw.Text(
                                'Invoice Amount In Words:',
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                            ),

                            // Amount in words value text
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 5,
                              ),
                              decoration: const pw.BoxDecoration(
                                border: pw.Border(bottom: solidBorder),
                              ),
                              child: pw.Text(
                                amountInWords,
                                style: const pw.TextStyle(fontSize: 9.5),
                              ),
                            ),

                            // Received & Balance rows
                            pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                              child: pw.Column(
                                children: [
                                  pw.Row(
                                    children: [
                                      pw.Expanded(
                                        child: pw.Text(
                                          'Received',
                                          style: const pw.TextStyle(
                                            fontSize: 9.5,
                                          ),
                                        ),
                                      ),
                                      pw.Text(
                                        ':   ',
                                        style: const pw.TextStyle(
                                          fontSize: 9.5,
                                        ),
                                      ),
                                      _moneyWithRupee(
                                        receivedAmount,
                                        fontSize: 9.5,
                                        bold: false,
                                      ),
                                    ],
                                  ),
                                  pw.SizedBox(height: 5),
                                  pw.Row(
                                    children: [
                                      pw.Expanded(
                                        child: pw.Text(
                                          'Balance',
                                          style: const pw.TextStyle(
                                            fontSize: 9.5,
                                          ),
                                        ),
                                      ),
                                      pw.Text(
                                        ':   ',
                                        style: const pw.TextStyle(
                                          fontSize: 9.5,
                                        ),
                                      ),
                                      _moneyWithRupee(
                                        balanceAmount,
                                        fontSize: 9.5,
                                        bold: false,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),

                // 5. UPI QR PAYMENT SECTION (when UPI ID is configured & total > 0)
                if (upiId.isNotEmpty && totalAmount > 0)
                  pw.Container(
                    padding: const pw.EdgeInsets.all(10),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(top: solidBorder),
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                'Scan & Pay via UPI',
                                style: pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.black,
                                ),
                              ),
                              pw.SizedBox(height: 3),
                              pw.Text(
                                'UPI ID: $upiId',
                                style: const pw.TextStyle(
                                  fontSize: 9.5,
                                  color: PdfColors.black,
                                ),
                              ),
                              pw.SizedBox(height: 3),
                              pw.Row(
                                children: [
                                  pw.Text(
                                    'Amount: ',
                                    style: pw.TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                  _moneyWithRupee(
                                    totalAmount,
                                    fontSize: 9.5,
                                    bold: true,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        pw.SizedBox(width: 12),
                        pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          data: buildUpiPaymentUri(
                            upiId: upiId,
                            shopName: effectiveShopName,
                            amount: totalAmount,
                            billId: bill.id,
                          ),
                          width: 72,
                          height: 72,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ];
      },
    ),
  );

  // Document ko byte array me serialize karke return karta hai.
  return doc.save();
}

// ------------------------------------------------------------
// TABLE ITEM CELL HELPER (`_itemCell`)
// Kya karta hai: Items table ke har cell ke text ko consistent padding aur font size ke saath render karta hai.
// Kaise kaam karta hai: `pw.Padding` ke andar `pw.Text` return karta hai.
// Core Logic: Code repetition kam karta hai aur table rows ki height uniform rakhta hai.
// ------------------------------------------------------------
pw.Widget _itemCell(
  String text, {
  pw.TextAlign align = pw.TextAlign.left,
}) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(
      horizontal: 6,
      vertical: 4.5,
    ),
    child: pw.Text(
      text,
      textAlign: align,
      style: const pw.TextStyle(
        fontSize: 9.5,
      ),
    ),
  );
}


// ------------------------------------------------------------
// BUILD COMBINED PENDING STATEMENT PDF (`buildPendingStatementPdf`)
// Kya karta hai: Jab ek customer ke 2 ya zyada pending bills hon, toh un sabhi bills + har bill ke items + Grand Total Pending + dynamic UPI QR ka ek single A4 Statement PDF banata hai.
// ------------------------------------------------------------
Future<Uint8List> buildPendingStatementPdf({
  required String customerName,
  String? customerPhone,
  required List<Bill> pendingBills,
}) async {
  final sorted = [...pendingBills]..sort((a, b) => b.date.compareTo(a.date));
  if (sorted.isEmpty) {
    return pw.Document().save();
  }
  if (sorted.length == 1) {
    return buildInvoicePdf(sorted.first);
  }

  final doc = pw.Document();

  final shopName = (await DBHelper.getStringSetting('shop_name'))?.trim();
  final shopAddress = (await DBHelper.getStringSetting('shop_address'))?.trim();
  final shopMobile = (await DBHelper.getStringSetting('owner_phone'))?.trim();
  final upiId = (await DBHelper.getStringSetting('shop_upi_id'))?.trim() ?? '';
  final customLogoPath = await DBHelper.getStringSetting('shop_logo_path');

  final effectiveShopName =
      (shopName != null && shopName.isNotEmpty) ? shopName : kShopName;
  final effectiveShopAddress = (shopAddress != null && shopAddress.isNotEmpty)
      ? shopAddress
      : app_constants.kShopAddress;
  final effectiveShopMobile =
      (shopMobile != null && shopMobile.isNotEmpty) ? shopMobile : kShopMobile;

  final logoImage = await _getLogoImage(customLogoPath: customLogoPath);
  final double grandTotal = sorted.fold<double>(0.0, (s, b) => s + b.total);
  final String amountInWords = _numberToIndianWords(grandTotal);
  final String generatedOn =
      '${_pdfDateFormatter.format(DateTime.now())} ${_pdfTimeFormatter.format(DateTime.now())}';

  const PdfColor headerFill = PdfColor.fromInt(0xFFE6E6E6);
  const PdfColor subHeaderFill = PdfColor.fromInt(0xFFF5F5F5);
  const pw.BorderSide solidBorder = pw.BorderSide(
    color: PdfColors.black,
    width: 0.9,
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (context) => [
        // Shop Header
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 1.0),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (logoImage != null) ...[
                pw.Image(logoImage, width: 46, height: 46),
                pw.SizedBox(width: 12),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      effectiveShopName,
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (effectiveShopAddress.trim().isNotEmpty)
                      pw.Text(
                        effectiveShopAddress,
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                    if (effectiveShopMobile.trim().isNotEmpty)
                      pw.Text(
                        'Phone: $effectiveShopMobile',
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'PENDING STATEMENT',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    '${sorted.length} Pending Bills',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                  pw.Text(
                    'Date: $generatedOn',
                    style: const pw.TextStyle(fontSize: 8.5),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),

        // Customer Info
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: pw.BoxDecoration(
            color: subHeaderFill,
            border: pw.Border.all(color: PdfColors.black, width: 0.9),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Bill To: $customerName',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (customerPhone != null && customerPhone.trim().isNotEmpty)
                    pw.Text(
                      'Phone: ${customerPhone.trim()}',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                ],
              ),
              pw.Text(
                'Total Due: Rs. ${grandTotal.toStringAsFixed(2)}',
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 12),

        // Individual Pending Bills Breakdown
        for (final bill in sorted) ...[
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: const pw.BoxDecoration(
              color: headerFill,
              border: pw.Border(
                top: solidBorder,
                left: solidBorder,
                right: solidBorder,
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Bill #${bill.id}  |  ${_pdfDateFormatter.format(bill.date)} ${_pdfTimeFormatter.format(bill.date)}',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Bill Total: Rs. ${bill.total.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.black, width: 0.8),
            columnWidths: const {
              0: pw.FlexColumnWidth(0.55),
              1: pw.FlexColumnWidth(3.35),
              2: pw.FlexColumnWidth(1.0),
              3: pw.FlexColumnWidth(1.3),
              4: pw.FlexColumnWidth(1.3),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: subHeaderFill),
                children: [
                  _itemCell('#', align: pw.TextAlign.center),
                  _itemCell('Item'),
                  _itemCell('Qty', align: pw.TextAlign.center),
                  _itemCell('Rate (Rs.)', align: pw.TextAlign.right),
                  _itemCell('Amount (Rs.)', align: pw.TextAlign.right),
                ],
              ),
              for (int idx = 0; idx < bill.items.length; idx++)
                pw.TableRow(
                  children: [
                    _itemCell('${idx + 1}', align: pw.TextAlign.center),
                    _itemCell(bill.items[idx].product.name),
                    _itemCell(
                      '${bill.items[idx].quantity} ${bill.items[idx].product.unit}',
                      align: pw.TextAlign.center,
                    ),
                    _itemCell(
                      bill.items[idx].unitPrice.toStringAsFixed(2),
                      align: pw.TextAlign.right,
                    ),
                    _itemCell(
                      bill.items[idx].subtotal.toStringAsFixed(2),
                      align: pw.TextAlign.right,
                    ),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 10),
        ],

        // Grand Total Summary + Optional UPI QR
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 1.0),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'GRAND TOTAL PENDING: Rs. ${grandTotal.toStringAsFixed(2)}',
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'In Words: $amountInWords',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                    if (upiId.isNotEmpty) ...[
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Scan QR or Pay via UPI: $upiId',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (upiId.isNotEmpty) ...[
                pw.SizedBox(width: 12),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: buildUpiPaymentUri(
                    upiId: upiId,
                    shopName: effectiveShopName,
                    amount: grandTotal,
                    billId: sorted.first.id,
                  ),
                  width: 72,
                  height: 72,
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  return doc.save();
}
