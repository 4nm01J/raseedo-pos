// =============================================================================
// PRINTER SERVICE (`services/printer_service.dart`)
// Kya karta hai: Bluetooth ESC/POS thermal receipt printer aur Normal System Printer ki settings, connection, auto-detection aur printing manage karta hai.
// Kaise kaam karta hai: `PrintBluetoothThermal` plugin ke zariye RFCOMM Bluetooth channel par connect hota hai aur printer settings (MAC address, printer name, paper roll size 58mm/80mm, printer type) ko SQLite (`DBHelper`) me save rakhta hai.
// Core Logic:
// 1. Single-Shot Continuous Buffer Write: 2048 bytes tak ki receipts ko ek hi baar me write karta hai taaki printer motor beech me na ruke aur items ke beech blank gap na aaye.
// 2. Smart Auto-Reconnect & Auto-Detect: Agar saved printer disconnect ho gaya ho, toh paired Bluetooth devices me se thermal printer keywords ('printer', 'pos', 'mtp', '58', '80' etc.) dhoondh kar automatically connect kar leta hai.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import 'db_helper.dart';

// ------------------------------------------------------------
// RECEIPT PAPER SIZE ENUM (`ReceiptPaperSize`)
// Kya karta hai: Shop ke thermal roll ki width (58mm / 2 inch ya 80mm / 3 inch) define karta hai.
// Kaise kaam karta hai: SQLite storage key (`'mm58'` / `'mm80'`) aur UI display label provide karta hai.
// Core Logic: Receipt builder isi enum ko dekh kar 32 characters ya 48 characters ki line width set karta hai.
// ------------------------------------------------------------
enum ReceiptPaperSize {
  mm58,
  mm80;

  String get storageKey => this == ReceiptPaperSize.mm58 ? 'mm58' : 'mm80';

  static ReceiptPaperSize fromStorage(String? raw) {
    return raw == 'mm80' ? ReceiptPaperSize.mm80 : ReceiptPaperSize.mm58;
  }

  String get label =>
      this == ReceiptPaperSize.mm58 ? '58mm (2 inch)' : '80mm (3 inch)';
}

// ------------------------------------------------------------
// PRINTER SERVICE SINGLETON CLASS (`PrinterService`)
// Kya karta hai: Poore app ke liye ek single printer controller instance (`PrinterService.instance`) deta hai.
// Kaise kaam karta hai: Private constructor `PrinterService._()` ke saath memory me printer state cache rakhta hai aur changes ko SQLite me persist karta hai.
// Core Logic: Singleton hone se har screen (HomeScreen, InvoiceScreen, PrinterSettingsScreen) ko hamesha same connected printer state milti hai.
// ------------------------------------------------------------
class PrinterService {
  PrinterService._();

  static final PrinterService instance = PrinterService._();

  // SQLite settings table ke keys
  static const String _macKey = 'printer_mac';
  static const String _nameKey = 'printer_name';
  static const String _paperKey = 'printer_paper';
  static const String _printerTypeKey = 'printer_type'; // 'bluetooth' or 'normal'

  // Auto-detection ke liye thermal printer ke common Bluetooth naam keywords
  static const List<String> _printerKeywords = [
    'printer',
    'pos',
    'mtp',
    'mpt',
    'rpp',
    'bt',
    'thermal',
    'spp',
    'innerprinter',
    'xp-',
    'qs-',
    '58',
    '80',
  ];

  String? _mac;
  String? _name;
  ReceiptPaperSize _paperSize = ReceiptPaperSize.mm58;
  String _printerType = 'bluetooth';

  bool _loaded = false;
  Future<void>? _loadFuture;
  String? lastPrintError;

  // Current printer state getters
  String? get savedMac => _mac;

  String? get savedName => _name;

  ReceiptPaperSize get paperSize => _paperSize;

  bool get isNormalPrinter => _printerType == 'normal';

  bool get hasSavedPrinter =>
      isNormalPrinter || (_mac != null && _mac!.isNotEmpty);

  /// Check karta hai ki current platform par Bluetooth thermal plugin supported hai ya nahi.
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  // ------------------------------------------------------------
  // LOAD & SAVE PRINTER SETTINGS (SQLite)
  // Kya karta hai: SQLite se printer settings load aur update karta hai.
  // Kaise kaam karta hai: `load()` concurrent calls ko `_loadFuture` se lock karta hai aur charon settings parallel (`Future.wait`) me fetch karta hai.
  // Core Logic:ek baar load hone ke baad `_loaded = true` ho jata hai, jisse subsequent `load()` calls 0ms me return hoti hain.
  // ------------------------------------------------------------
  Future<void> load() async {
    if (_loaded) return;
    _loadFuture ??= _performLoad();
    await _loadFuture;
  }

  Future<void> _performLoad() async {
    try {
      final results = await Future.wait<String?>([
        DBHelper.getStringSetting(_macKey),
        DBHelper.getStringSetting(_nameKey),
        DBHelper.getStringSetting(_printerTypeKey),
        DBHelper.getStringSetting(_paperKey),
      ]);
      _mac = results[0];
      _name = results[1];
      _printerType = results[2] ?? 'bluetooth';
      _paperSize = ReceiptPaperSize.fromStorage(results[3]);
      _loaded = true;
    } catch (e) {
      debugPrint('PRINTER SETTINGS LOAD ERROR: $e');
      _loaded = true;
    }
  }

  /// Printer type ('bluetooth' ya 'normal') set aur save karta hai.
  Future<void> setPrinterType(String type) async {
    _printerType = type;
    try {
      await DBHelper.setStringSetting(_printerTypeKey, type);
    } catch (e) {
      debugPrint('PRINTER TYPE SAVE ERROR: $e');
    }
  }

  /// Selected Bluetooth printer ka MAC address aur naam SQLite me save karta hai.
  Future<void> savePrinter({
    required String mac,
    required String name,
  }) async {
    _mac = mac;
    _name = name;

    try {
      await Future.wait([
        DBHelper.setStringSetting(_macKey, mac),
        DBHelper.setStringSetting(_nameKey, name),
      ]);
    } catch (e) {
      debugPrint('PRINTER SAVE ERROR: $e');
    }
  }

  /// Saved Bluetooth printer ko memory aur SQLite dono se hata deta hai.
  Future<void> clearSavedPrinter() async {
    _mac = null;
    _name = null;

    try {
      await Future.wait([
        DBHelper.removeStringSetting(_macKey),
        DBHelper.removeStringSetting(_nameKey),
      ]);
    } catch (e) {
      debugPrint('PRINTER CLEAR ERROR: $e');
    }
  }

  /// Thermal roll ka paper size (58mm ya 80mm) update aur save karta hai.
  Future<void> setPaperSize(ReceiptPaperSize size) async {
    _paperSize = size;

    try {
      await DBHelper.setStringSetting(_paperKey, size.storageKey);
    } catch (e) {
      debugPrint('PRINTER PAPER SAVE ERROR: $e');
    }
  }

  // ------------------------------------------------------------
  // BLUETOOTH PERMISSIONS & CONNECTION STATUS
  // Kya karta hai: Bluetooth permission, Bluetooth ON/OFF state, active connection status, aur paired devices ki list check karta hai.
  // Kaise kaam karta hai: `PrintBluetoothThermal` ke native methods ko try-catch ke andar call karta hai.
  // Core Logic: Agar kisi device par Bluetooth hardware na ho ya permission deny ho, toh app crash hone ke bajay safely `false` ya empty list return karta hai.
  // ------------------------------------------------------------
  Future<bool> requestPermission() async {
    try {
      return await PrintBluetoothThermal.isPermissionBluetoothGranted;
    } catch (e) {
      debugPrint('PRINTER PERMISSION ERROR: $e');
      return false;
    }
  }

  Future<bool> isBluetoothEnabled() async {
    try {
      return await PrintBluetoothThermal.bluetoothEnabled;
    } catch (e) {
      debugPrint('PRINTER ENABLED CHECK ERROR: $e');
      return false;
    }
  }

  Future<bool> isConnected() async {
    try {
      return await PrintBluetoothThermal.connectionStatus;
    } catch (e) {
      debugPrint('PRINTER STATUS ERROR: $e');
      return false;
    }
  }

  Future<List<BluetoothInfo>> pairedDevices() async {
    try {
      final granted = await requestPermission();
      if (!granted) return [];
      return await PrintBluetoothThermal.pairedBluetooths;
    } catch (e) {
      debugPrint('PRINTER LIST ERROR: $e');
      return [];
    }
  }

  // ------------------------------------------------------------
  // CONNECT & AUTO-DETECT PAIRED THERMAL PRINTER
  // Kya karta hai: Given MAC address wale Bluetooth printer se connect karta hai, ya paired devices me se thermal printer auto-detect karta hai.
  // Kaise kaam karta hai:
  // 1. Pehle check karta hai ki Bluetooth ON hai ya nahi.
  // 2. Agar usi MAC par pehle se connected hai toh turant `true` return karta hai.
  // 3. First attempt fail hone par 350ms baad ek automatic retry karta hai (thermal printers ke RFCOMM socket ko kabhi-kabhi wake up hone me 1 retry lagta hai).
  // Core Logic: Shopkeeper ko baar-baar settings me ja kar reconnect nahi karna padta.
  // ------------------------------------------------------------
  Future<bool> connect(String mac, {String? name}) async {
    try {
      await requestPermission();
      if (!await isBluetoothEnabled()) {
        lastPrintError = 'Bluetooth is turned off. Please turn on Bluetooth.';
        return false;
      }

      if (await isConnected() && mac == _mac) return true;

      if (await isConnected()) {
        try {
          await PrintBluetoothThermal.disconnect;
          await Future.delayed(const Duration(milliseconds: 200));
        } catch (_) {}
      }

      var ok = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      if (!ok) {
        await Future.delayed(const Duration(milliseconds: 350));
        ok = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      }

      if (ok) {
        await savePrinter(mac: mac, name: name ?? mac);
        lastPrintError = null;
      } else {
        lastPrintError =
            'Could not connect to printer "${name ?? mac}". Ensure it is switched ON and in range.';
      }

      return ok;
    } catch (e) {
      lastPrintError = 'Printer connection error: $e';
      debugPrint('PRINTER CONNECT ERROR: $e');
      return false;
    }
  }

  /// Pehle saved printer se connect karne ki koshish karta hai; agar na ho toh paired devices me se thermal printer dhoondh kar connect karta hai.
  Future<bool> connectSavedOrAutoDetect() async {
    await load();

    if (_mac != null && _mac!.isNotEmpty) {
      final connected = await connect(_mac!, name: _name);
      if (connected) return true;
    }

    try {
      final devices = await pairedDevices();
      if (devices.isEmpty) {
        lastPrintError =
            'No paired Bluetooth printer found. Pair your printer in Bluetooth settings.';
        return false;
      }

      BluetoothInfo? candidate;
      for (final d in devices) {
        final lower = d.name.toLowerCase();
        if (_printerKeywords.any((k) => lower.contains(k))) {
          candidate = d;
          break;
        }
      }
      candidate ??= devices.length == 1 ? devices.first : null;

      if (candidate != null) {
        return await connect(candidate.macAdress, name: candidate.name);
      }
    } catch (e) {
      debugPrint('AUTO DETECT PRINTER ERROR: $e');
    }

    return false;
  }

  Future<bool> connectSaved() async {
    return connectSavedOrAutoDetect();
  }

  /// Bluetooth printer ko disconnect karta hai aur optional `clearSaved` hone par saved MAC bhi clear karta hai.
  Future<void> disconnect({bool clearSaved = false}) async {
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (e) {
      debugPrint('PRINTER DISCONNECT ERROR: $e');
    }
    if (clearSaved) {
      await clearSavedPrinter();
    }
  }

  // ------------------------------------------------------------
  // RELIABLE CONTINUOUS ESC/POS PRINTING (NO CHUNK GAPS)
  // Kya karta hai: Raw ESC/POS bytes ko Bluetooth thermal printer par print karta hai.
  // Kaise kaam karta hai:
  // 1. <= 2048 bytes ki standard receipts ko single continuous buffer me write karta hai taaki paper feed bina ruke chale.
  // 2. Bohot lambi receipts (>2KB) ke liye 512-byte newline-aligned chunks (`0x0A`) bhejta hai taaki koi line beech se na kate.
  // 3. Agar pehla write fail ho (jaise printer sleep mode me tha), toh reconnect karke automatically dobara write karta hai.
  // Core Logic: Guaranteed gap-free thermal printing ensure karta hai.
  // ------------------------------------------------------------
  Future<bool> printBytes(List<int> bytes) async {
    lastPrintError = null;
    try {
      await load();
      await requestPermission();

      bool connected = await isConnected();
      if (!connected) {
        connected = await connectSavedOrAutoDetect();
        if (!connected) return false;
      }

      await Future.delayed(const Duration(milliseconds: 120));

      bool success = await _writeContinuousOrLargeChunks(bytes);

      if (!success) {
        await disconnect();
        await Future.delayed(const Duration(milliseconds: 250));
        connected = await connectSavedOrAutoDetect();
        if (connected) {
          await Future.delayed(const Duration(milliseconds: 250));
          success = await _writeContinuousOrLargeChunks(bytes);
        }
      }

      if (!success) {
        lastPrintError ??=
            'Failed to transmit data to the thermal printer. Check paper roll and battery.';
      }
      return success;
    } catch (e) {
      lastPrintError = 'Printer error: $e';
      debugPrint('PRINTER WRITE ERROR: $e');
      return false;
    }
  }

  Future<bool> _writeContinuousOrLargeChunks(List<int> bytes) async {
    try {
      // Standard receipts (~450-900 bytes) ko single shot me bhejta hai taaki chunks ke beech feed gap na aaye.
      if (bytes.length <= 2048) {
        final singleShotOk = await PrintBluetoothThermal.writeBytes(bytes);
        if (singleShotOk) return true;
      }

      // Bahut badi receipts (>2KB) ke liye 512-byte newline-aligned chunks me write karta hai.
      const int targetChunkSize = 512;
      int start = 0;

      while (start < bytes.length) {
        int end = start + targetChunkSize;
        if (end >= bytes.length) {
          end = bytes.length;
        } else {
          int newlineIdx = -1;
          for (int i = end; i > start; i--) {
            if (bytes[i - 1] == 0x0A) {
              newlineIdx = i;
              break;
            }
          }
          if (newlineIdx != -1) {
            end = newlineIdx;
          }
        }

        final chunk = bytes.sublist(start, end);
        final ok = await PrintBluetoothThermal.writeBytes(chunk);
        if (!ok) return false;

        start = end;
        if (start < bytes.length) {
          await Future.delayed(const Duration(milliseconds: 20));
        }
      }

      return true;
    } catch (e) {
      debugPrint('PRINTER WRITE CHUNKS ERROR: $e');
      return false;
    }
  }
}
