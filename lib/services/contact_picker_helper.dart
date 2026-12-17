// =============================================================================
// CONTACT PICKER HELPER (`services/contact_picker_helper.dart`)
// Kya karta hai: Android aur iOS par device contacts se customer ka phone number (aur naam) pick karta hai (flutter_contacts v2 API). Web/Desktop par safe fallback deta hai.
// =============================================================================

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

class PickedContactResult {
  final String phone;
  final String? name;

  const PickedContactResult({
    required this.phone,
    this.name,
  });
}

class ContactPickerHelper {
  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Device contacts open karke user se contact select karwata hai aur clean phone number return karta hai.
  static Future<PickedContactResult?> pickContact() async {
    if (!isSupported) return null;

    var granted = await FlutterContacts.permissions.has(PermissionType.read);
    if (!granted) {
      final status =
          await FlutterContacts.permissions.request(PermissionType.read);
      granted = status == PermissionStatus.granted ||
          await FlutterContacts.permissions.has(PermissionType.read);
    }

    if (!granted) {
      throw Exception(
        'Contacts permission denied. Allow Contacts access in app settings.',
      );
    }

    final contact = await FlutterContacts.native.showPicker(
      properties: {ContactProperty.phone},
    );
    if (contact == null) return null;

    Contact fullContact = contact;
    final contactId = fullContact.id;
    if (fullContact.phones.isEmpty &&
        contactId != null &&
        contactId.isNotEmpty) {
      final fetched = await FlutterContacts.get(
        contactId,
        properties: {ContactProperty.phone, ContactProperty.name},
      );
      if (fetched != null) {
        fullContact = fetched;
      }
    }

    if (fullContact.phones.isEmpty) {
      throw Exception('Selected contact does not have a phone number.');
    }

    final rawPhone = fullContact.phones.first.number.trim();
    final name = (fullContact.displayName ?? '').trim();

    return PickedContactResult(
      phone: rawPhone,
      name: name.isNotEmpty ? name : null,
    );
  }
}
