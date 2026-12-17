// =============================================================================
// PRINTER SETTINGS SCREEN (`screens/printer_settings_screen.dart`)
// Kya karta hai: Shopkeeper ko Bluetooth Thermal Printer ya Normal System Printer (A4/PDF) select karne, paper size (58mm / 80mm) set karne, paired Bluetooth devices se connect karne, aur Test Print nikalne ki screen deta hai.
// Kaise kaam karta hai: `PrinterService.instance` ke zariye SQLite se saved printer configuration load karta hai aur Android/iOS ke paired Bluetooth devices list karta hai.
// Core Logic: Har async Bluetooth call ke baad `if (!mounted) return;` check karta hai taaki user ke back jane par `setState` crash na ho.
// =============================================================================

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../providers/shop_settings_provider.dart';
import '../services/printer_service.dart';
import '../services/receipt_builder.dart';

class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  final PrinterService _printer = PrinterService.instance;

  List<BluetoothInfo> _devices = [];
  bool _loading = true;
  bool _busy = false;
  bool _bluetoothOn = true;
  bool _permissionDenied = false;

  // ---------------------------------------------------------------------------
  // INIT STATE & REFRESHPAIRED DEVICES (`_refresh`)
  // Kya karta hai: Screen open hote hi printer settings aur paired Bluetooth devices load karta hai.
  // Kaise kaam karta hai: Bluetooth enabled state aur nearby devices permission check karke `pairedDevices()` fetch karta hai.
  // Core Logic: Agar platform Bluetooth support nahi karta (jaise Web/Linux), toh gracefully Normal Printer note dikha deta hai.
  // ---------------------------------------------------------------------------
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
    });

    await _printer.load();

    if (!mounted) return;

    if (!_printer.isSupported) {
      setState(() {
        _loading = false;
        _bluetoothOn = false;
      });
      return;
    }

    final enabled = await _printer.isBluetoothEnabled();
    final granted = await _printer.requestPermission();
    final devices =
        granted ? await _printer.pairedDevices() : <BluetoothInfo>[];

    if (!mounted) return;

    setState(() {
      _bluetoothOn = enabled;
      _permissionDenied = !granted;
      _devices = devices;
      _loading = false;
    });
  }

  // ---------------------------------------------------------------------------
  // CONNECT, DISCONNECT, PAPER SIZE & TEST PRINT ACTIONS
  // Kya karta hai: Selected Bluetooth device se connect/disconnect karta hai, roll size (58mm/80mm) save karta hai, aur Test Print bhejta hai.
  // Kaise kaam karta hai: `_busy` flag set karke duplicate button taps ko disable rakhta hai jab tak Bluetooth operation poora na ho.
  // Core Logic: Normal printer mode me system print dialog kholta hai aur Bluetooth mode me ESC/POS test receipt print karta hai.
  // ---------------------------------------------------------------------------
  Future<void> _connect(BluetoothInfo device) async {
    setState(() {
      _busy = true;
    });

    final ok = await _printer.connect(device.macAdress, name: device.name);

    if (!mounted) return;

    setState(() {
      _busy = false;
    });

    _message(
      ok
          ? 'Connected to ${device.name}'
          : 'Could not connect to ${device.name}. Make sure the printer is switched on.',
    );
  }

  Future<void> _disconnectAndRemove() async {
    setState(() {
      _busy = true;
    });

    await _printer.disconnect(clearSaved: true);

    if (!mounted) return;

    setState(() {
      _busy = false;
    });

    _message('Saved printer removed');
  }

  Future<void> _testPrint() async {
    if (!_printer.hasSavedPrinter) {
      _message('Select a printer first');
      return;
    }

    setState(() {
      _busy = true;
    });

    try {
      if (_printer.isNormalPrinter) {
        final shopName = context.read<ShopSettingsProvider>().shopName;
        final doc = pw.Document();
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            build: (pw.Context context) {
              return pw.Center(
                child: pw.Text(
                  '$shopName - Test Print',
                  style: const pw.TextStyle(fontSize: 24),
                ),
              );
            },
          ),
        );

        final bytes = await doc.save();
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'Test Print',
        );
        if (!mounted) return;
        _message('System print dialog opened');
      } else {
        final shop = context.read<ShopSettingsProvider>();
        final bytes = await buildTestReceiptBytes(
          _printer.paperSize,
          shopName: shop.shopName,
          shopAddress: shop.shopAddress,
          shopMobile: shop.ownerPhone,
        );
        final ok = await _printer.printBytes(bytes);

        if (!mounted) return;

        _message(
          ok
              ? 'Test print sent'
              : 'Printer not connected. Select the printer again.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      _message('Test print failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _setPaper(ReceiptPaperSize size) async {
    await _printer.setPaperSize(size);

    if (!mounted) return;

    setState(() {});

    _message('Paper size set to ${size.label}');
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // BUILD PRINTER SETTINGS UI
  // Kya karta hai: Printer Type radio card, Current Bluetooth Printer status card, Paper Size selector, Paired Devices list, aur Test Print button render karta hai.
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Printer Settings'),
        actions: [
          IconButton(
            onPressed: _loading || _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  // 1. Printer Type Selection (Bluetooth Thermal vs Normal System Printer)
                  _sectionTitle('PRINTER TYPE', scheme),
                  const SizedBox(height: 8),
                  _card(
                    scheme,
                    child: RadioGroup<String>(
                      groupValue: _printer.isNormalPrinter
                          ? 'normal'
                          : 'bluetooth',
                      onChanged: (v) async {
                        if (_busy || v == null) return;
                        setState(() => _busy = true);
                        await _printer.setPrinterType(v);
                        if (mounted) {
                          setState(() => _busy = false);
                        }
                      },
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    await _printer.setPrinterType('bluetooth');
                                    if (mounted) {
                                      setState(() => _busy = false);
                                    }
                                  },
                            child: const Row(
                              children: [
                                Radio<String>(value: 'bluetooth'),
                                Expanded(
                                  child: Text(
                                    'Bluetooth Thermal Printer',
                                    style: TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    await _printer.setPrinterType('normal');
                                    if (mounted) {
                                      setState(() => _busy = false);
                                    }
                                  },
                            child: const Row(
                              children: [
                                Radio<String>(value: 'normal'),
                                Expanded(
                                  child: Text(
                                    'Normal / System Printer (A4 / PDF)',
                                    style: TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),

                  // 2. Bluetooth Printer Configuration Section
                  if (!_printer.isNormalPrinter) ...[
                    _sectionTitle('CURRENT BLUETOOTH PRINTER', scheme),
                    const SizedBox(height: 8),
                    _card(
                      scheme,
                      child: Row(
                        children: [
                          Icon(
                            _printer.hasSavedPrinter &&
                                    !_printer.isNormalPrinter
                                ? Icons.print_rounded
                                : Icons.print_disabled_rounded,
                            color: _printer.hasSavedPrinter &&
                                    !_printer.isNormalPrinter
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _printer.savedName ?? 'No printer selected',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _printer.savedMac ??
                                      'Pair a printer in Bluetooth settings, then select it below',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_printer.hasSavedPrinter &&
                              !_printer.isNormalPrinter)
                            TextButton(
                              onPressed: _busy ? null : _disconnectAndRemove,
                              child: const Text('Remove'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),

                    // 3. Paper Roll Size Selector (58mm / 80mm)
                    _sectionTitle('PAPER SIZE', scheme),
                    const SizedBox(height: 8),
                    _card(
                      scheme,
                      child: RadioGroup<ReceiptPaperSize>(
                        groupValue: _printer.paperSize,
                        onChanged: (v) {
                          if (!_busy && v != null) _setPaper(v);
                        },
                        child: Column(
                          children: [
                            for (final size in ReceiptPaperSize.values)
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: _busy ? null : () => _setPaper(size),
                                child: Row(
                                  children: [
                                    Radio<ReceiptPaperSize>(value: size),
                                    Expanded(
                                      child: Text(
                                        size.label,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),

                    // 4. Paired Bluetooth Devices List
                    _sectionTitle('PAIRED DEVICES', scheme),
                    const SizedBox(height: 8),
                    if (!_printer.isSupported)
                      _note(
                        scheme,
                        'Bluetooth printing works on Android and iOS. On this platform, use Normal / System Printer instead.',
                      )
                    else if (!_bluetoothOn)
                      _note(
                        scheme,
                        'Bluetooth is switched off. Turn it on and refresh.',
                      )
                    else if (_permissionDenied)
                      _note(
                        scheme,
                        'Bluetooth permission was denied. Allow "Nearby devices" in app settings and refresh.',
                      )
                    else if (_devices.isEmpty)
                      _note(
                        scheme,
                        'No paired devices found. Pair your receipt printer in Android Settings → Bluetooth first, then refresh.',
                      )
                    else
                      for (final device in _devices)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _deviceTile(scheme, device),
                        ),
                    const SizedBox(height: 24),
                  ] else ...[
                    _note(
                      scheme,
                      'Normal System Printer is selected. When you tap "Print Bill", it opens the system print dialog where you can choose any Wi-Fi, USB, or PDF printer.',
                    ),
                    const SizedBox(height: 24),
                  ],

                  // 5. Test Print Button
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _busy || !_printer.hasSavedPrinter
                          ? null
                          : _testPrint,
                      icon: _busy
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.receipt_long_outlined),
                      label: const Text('Test Print'),
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: Text(
                      _printer.isNormalPrinter
                          ? 'This will open the system print dialog.'
                          : 'Switch the printer on before test printing.',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // REUSABLE UI HELPERS (`_sectionTitle`, `_card`, `_note`, `_deviceTile`)
  // Kya karta hai: Section headings, bordered cards, info banners aur Bluetooth device tiles render karta hai.
  // ---------------------------------------------------------------------------
  Widget _sectionTitle(String text, ColorScheme scheme) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.2,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _card(ColorScheme scheme, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline.withValues(alpha: .12)),
      ),
      child: child,
    );
  }

  Widget _note(ColorScheme scheme, String text) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline.withValues(alpha: .12)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _deviceTile(ColorScheme scheme, BluetoothInfo device) {
    final selected = _printer.savedMac == device.macAdress;

    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _busy ? null : () => _connect(device),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? scheme.primary
                  : scheme.outline.withValues(alpha: .12),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.bluetooth_rounded,
                size: 20,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name.isEmpty ? 'Unknown device' : device.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.macAdress,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle,
                  color: scheme.primary,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
