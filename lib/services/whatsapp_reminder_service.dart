// =============================================================================
// WHATSAPP REMINDER SERVICE (`services/whatsapp_reminder_service.dart`)
// Kya karta hai: Pending customer ke liye itemized payment reminder message (saare bill items ke saath) aur invoice PDF generate karke 3 modes me bhejta hai:
// 1. PDF + Message (dono ek saath direct customer ke WhatsApp number par)
// 2. PDF Only (sirf PDF direct customer ke WhatsApp number par)
// 3. Message Only (sirf itemized payment reminder message direct customer ke WhatsApp chat me)
// =============================================================================

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/bill.dart';
import 'invoice_pdf_builder.dart';

enum WhatsAppSendMode {
  imageAndMessage,
  pdfAndMessage,
  pdfOnly,
  messageOnly,
}

class WhatsAppReminderService {
  static const MethodChannel _waChannel =
      MethodChannel('com.example.billing_app/whatsapp');

  static final NumberFormat _moneyFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
  );
  static final DateFormat _dateFormat = DateFormat('dd MMM yyyy');

  /// Indian/international phone number ko WhatsApp-ready digits me normalize karta hai.
  /// Example: "+91 98765 43210" -> "919876543210", "9876543210" -> "919876543210".
  static String normalizePhoneForWhatsApp(String? rawPhone) {
    if (rawPhone == null || rawPhone.trim().isEmpty) return '';
    var digits = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = '91${digits.substring(1)}';
    } else if (digits.length == 10) {
      digits = '91$digits';
    }
    return digits;
  }

  /// Customer ke saare pending bills aur unke har ek item ke saath clean reminder message banata hai.
  static String buildReminderMessage({
    required String customerName,
    required List<Bill> pendingBills,
    required String shopName,
    String ownerPhone = '',
    String upiId = '',
    bool includePdfNote = true,
    String attachmentLabel = 'bill PDF',
  }) {
    final totalDue = pendingBills.fold<double>(0.0, (s, b) => s + b.total);
    final effectiveShop =
        shopName.trim().isNotEmpty ? shopName.trim() : 'Raseedo';

    final buffer = StringBuffer();
    buffer.writeln('Hello $customerName,');
    buffer.writeln();
    buffer.writeln(
      'This is a gentle payment reminder from *$effectiveShop* regarding your pending bill${pendingBills.length > 1 ? 's' : ''}:',
    );
    buffer.writeln();

    for (final bill in pendingBills) {
      buffer.writeln(
        '• *Bill #${bill.id}* (${_dateFormat.format(bill.date)}): ${_moneyFormat.format(bill.total)}',
      );
      for (final item in bill.items) {
        final unitLabel =
            item.product.unit.trim().isNotEmpty ? ' ${item.product.unit}' : '';
        buffer.writeln(
          '   - ${item.product.name} × ${item.quantity}$unitLabel (${_moneyFormat.format(item.subtotal)})',
        );
      }
    }

    buffer.writeln();
    buffer.writeln('*Total Pending Amount: ${_moneyFormat.format(totalDue)}*');

    if (upiId.trim().isNotEmpty) {
      buffer.writeln();
      buffer.writeln('UPI ID: ${upiId.trim()}');
    }
    if (ownerPhone.trim().isNotEmpty) {
      buffer.writeln('Contact: ${ownerPhone.trim()}');
    }

    buffer.writeln();
    if (includePdfNote) {
      buffer.writeln(
        'Please find the $attachmentLabel attached for your reference. Thank you for your business!',
      );
    } else {
      buffer.writeln('Thank you for your business!');
    }
    buffer.writeln('— $effectiveShop');
    return buffer.toString();
  }

  /// Single bill ho toh standard Invoice PDF, aur 2+ pending bills hon toh Combined Pending Statement PDF generate karta hai.
  static Future<File> _generatePendingPdfFile({
    required String customerName,
    required String? customerPhone,
    required List<Bill> pendingBills,
  }) async {
    final sorted = [...pendingBills]..sort((a, b) => b.date.compareTo(a.date));
    final tempDir = await getTemporaryDirectory();
    final safeName =
        customerName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

    if (sorted.length == 1) {
      final bytes = await buildInvoicePdf(sorted.first);
      final file =
          File('${tempDir.path}/Invoice_${sorted.first.id}_$safeName.pdf');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    }

    final bytes = await buildPendingStatementPdf(
      customerName: customerName,
      customerPhone: customerPhone,
      pendingBills: sorted,
    );
    final file = File(
      '${tempDir.path}/Pending_Statement_${safeName}_${sorted.length}_Bills.pdf',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// WhatsApp Reminder bhejta hai 3 modes me:
  /// - `WhatsAppSendMode.pdfAndMessage`: PDF + itemized message dono ek saath direct customer ke WhatsApp number par.
  /// - `WhatsAppSendMode.pdfOnly`: Sirf PDF direct customer ke WhatsApp number par.
  /// - `WhatsAppSendMode.messageOnly`: Sirf itemized reminder message direct customer ke WhatsApp chat me.
  static Future<String> sendReminder({
    required String customerName,
    required String? customerPhone,
    required List<Bill> pendingBills,
    required String shopName,
    String ownerPhone = '',
    String upiId = '',
    WhatsAppSendMode mode = WhatsAppSendMode.imageAndMessage,
    bool openDirectWhatsAppChatOnly = false,
  }) async {
    if (pendingBills.isEmpty) {
      return 'No pending bills to remind.';
    }

    final effectiveMode =
        openDirectWhatsAppChatOnly ? WhatsAppSendMode.messageOnly : mode;
    final digits = normalizePhoneForWhatsApp(customerPhone);

    // 1. MESSAGE ONLY mode
    if (effectiveMode == WhatsAppSendMode.messageOnly) {
      final message = buildReminderMessage(
        customerName: customerName,
        pendingBills: pendingBills,
        shopName: shopName,
        ownerPhone: ownerPhone,
        upiId: upiId,
        includePdfNote: false,
      );
      if (digits.isEmpty) {
        await SharePlus.instance.share(
          ShareParams(
            text: message,
            subject: 'Payment Reminder — $customerName',
          ),
        );
        return 'Shared reminder message. Add phone number for direct WhatsApp.';
      }
      final uri = Uri.parse(
        'https://wa.me/$digits?text=${Uri.encodeComponent(message)}',
      );
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return 'Opened WhatsApp chat for $customerName with itemized reminder.';
      }
      return 'Could not open WhatsApp on this device.';
    }

    // Generate single Invoice PDF (1 bill) or Combined Pending Statement PDF (2+ bills)
    final pdfFile = await _generatePendingPdfFile(
      customerName: customerName,
      customerPhone: customerPhone,
      pendingBills: pendingBills,
    );

    // 2. PDF ONLY mode
    if (effectiveMode == WhatsAppSendMode.pdfOnly) {
      if (!kIsWeb && Platform.isAndroid && digits.isNotEmpty) {
        try {
          final sentDirectly = await _waChannel.invokeMethod<bool>(
            'sendPdfOnly',
            <String, dynamic>{
              'phone': digits,
              'filePath': pdfFile.path,
            },
          );
          if (sentDirectly == true) {
            return 'Opened WhatsApp for $customerName with PDF attached.';
          }
        } catch (e) {
          debugPrint('Direct WhatsApp PDF-only fallback: $e');
        }
      }
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(pdfFile.path, mimeType: 'application/pdf')],
            subject: 'Invoice PDF — $customerName',
          ),
        );
        return digits.isNotEmpty
            ? 'Shared invoice PDF. Select WhatsApp to send.'
            : 'Shared invoice PDF. Add customer phone number for direct WhatsApp.';
      }
      return 'Invoice PDF ready at: ${pdfFile.path}';
    }

    // 3. BILL IMAGE + AUTO-TYPED MESSAGE mode (WhatsApp natively auto-fills caption for images!)
    if (effectiveMode == WhatsAppSendMode.imageAndMessage) {
      final message = buildReminderMessage(
        customerName: customerName,
        pendingBills: pendingBills,
        shopName: shopName,
        ownerPhone: ownerPhone,
        upiId: upiId,
        includePdfNote: true,
        attachmentLabel: 'bill image',
      );

      if (!kIsWeb && Platform.isAndroid && digits.isNotEmpty) {
        try {
          final sentDirectly = await _waChannel.invokeMethod<bool>(
            'sendInvoiceImageWithMessage',
            <String, dynamic>{
              'phone': digits,
              'filePath': pdfFile.path,
              'message': message,
            },
          );
          if (sentDirectly == true) {
            return 'Opened WhatsApp for $customerName with bill image & auto-filled reminder!';
          }
        } catch (e) {
          debugPrint('Direct WhatsApp Image+Message fallback: $e');
        }
      }

      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(pdfFile.path, mimeType: 'application/pdf')],
            text: message,
            subject: 'Payment Reminder — $customerName',
          ),
        );
        return digits.isNotEmpty
            ? 'Shared bill & reminder. Select WhatsApp to send.'
            : 'Shared bill & reminder. Add customer phone number for direct WhatsApp.';
      }
      return 'Invoice PDF ready at: ${pdfFile.path}';
    }

    // 4. PDF + MESSAGE BOTH mode
    final message = buildReminderMessage(
      customerName: customerName,
      pendingBills: pendingBills,
      shopName: shopName,
      ownerPhone: ownerPhone,
      upiId: upiId,
      includePdfNote: true,
      attachmentLabel: 'bill PDF',
    );

    if (!kIsWeb && Platform.isAndroid && digits.isNotEmpty) {
      try {
        final sentDirectly = await _waChannel.invokeMethod<bool>(
          'sendPdfWithMessage',
          <String, dynamic>{
            'phone': digits,
            'filePath': pdfFile.path,
            'message': message,
          },
        );
        if (sentDirectly == true) {
          return 'Opened WhatsApp PDF preview — tap "Add a caption..." and Paste for the itemized message.';
        }
      } catch (e) {
        debugPrint('Direct WhatsApp PDF+Message fallback: $e');
      }
    }

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(pdfFile.path, mimeType: 'application/pdf')],
          text: message,
          subject: 'Payment Reminder — $customerName',
        ),
      );
      return digits.isNotEmpty
          ? 'Shared reminder + PDF. Select WhatsApp to send.'
          : 'Shared reminder + PDF. Add customer phone number for direct WhatsApp.';
    }

    if (digits.isNotEmpty) {
      final uri = Uri.parse(
        'https://wa.me/$digits?text=${Uri.encodeComponent(message)}',
      );
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return 'Opened WhatsApp Web with itemized reminder. PDF saved at: ${pdfFile.path}';
      }
    }

    return 'Invoice PDF ready at: ${pdfFile.path}';
  }
}
