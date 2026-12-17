// =============================================================================
// INTERACTIVE APP GUIDE & ANIMATED WALKTHROUGH (`screens/app_guide_screen.dart`)
// Kya karta hai: App ke saare features ka step-by-step animated demo (8 slides) + live button-by-button spotlight tour dikhata hai.
// =============================================================================

import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

enum AppGuideResult {
  completed,
  startLiveTour,
}

class AppGuideScreen extends StatefulWidget {
  final bool isFirstLaunch;

  const AppGuideScreen({
    super.key,
    this.isFirstLaunch = false,
  });

  @override
  State<AppGuideScreen> createState() => _AppGuideScreenState();
}

class _AppGuideScreenState extends State<AppGuideScreen>
    with TickerProviderStateMixin {
  final PageController _pageController = PageController();
  late final AnimationController _demoController;
  late final AnimationController _arrowController;

  int _currentPage = 0;
  bool _isPlaying = true;

  static const List<_GuideStepData> _steps = [
    _GuideStepData(
      badge: '1 OF 8 • SHOP BRANDING',
      title: 'Customize Shop Logo, Details & UPI',
      description:
          'Open Settings -> Business Details anytime to update your Shop Name, Address, Owner Phone, UPI ID, and upload your own Shop Logo from Gallery.',
      highlights: [
        'Logo & Shop Name update across Header, Splash, PDFs & Receipts',
        'UPI ID automatically enables dynamic bill-amount QR codes',
        'Switch between Light Mode and Black/Dark Blue Dark Mode',
      ],
      demoType: _DemoType.settingsSetup,
    ),
    _GuideStepData(
      badge: '2 OF 8 • PRODUCT IMAGES',
      title: 'Add Products with Auto Web & Gallery Photos',
      description:
          'Adding a product image is optional. Turn ON Auto Web Image Search in Settings to fetch product photos automatically, pick from a Web Grid, or upload from Gallery.',
      highlights: [
        'Tap Products -> Add Product -> Web or Gallery button',
        'Auto Web Image Search can be toggled ON/OFF in Settings',
        'Web image links are saved inside your .db backup too',
      ],
      demoType: _DemoType.webImageSearch,
    ),
    _GuideStepData(
      badge: '3 OF 8 • BULK ADD',
      title: 'Bulk Add Many Products at Once',
      description:
          'Start from 0 products and populate your entire shop in minutes using Bulk Add with Quick Rows or Paste List.',
      highlights: [
        'Quick Rows: Fill Name, Category, Price & Unit row-by-row',
        'Paste List: Paste lines like "Name, Category, Price, Unit"',
        'Saves all products together in one atomic database batch',
      ],
      demoType: _DemoType.bulkAddProducts,
    ),
    _GuideStepData(
      badge: '4 OF 8 • FAST POS BILLING',
      title: 'Quick Billing, Search & Instant Quick-Add',
      description:
          'Filter by category or search any product. Tap a card to enter price & quantity, or type a new item name in Search to quick-add it to both catalog and bill.',
      highlights: [
        'Tap any product card -> keypad opens for price & qty',
        'Search a missing item -> tap "Add as New Product" instantly',
        'Choose Cash/UPI/Card and Paid or Pending bill status',
      ],
      demoType: _DemoType.fastBilling,
    ),
    _GuideStepData(
      badge: '5 OF 8 • BILL EDITING & HISTORY',
      title: 'Edit Bills Anytime & Track Pending Dues',
      description:
          'Edit quantities, prices, or add more products even on the Invoice screen before printing. Search, sort, and mark Pending bills as Paid in Bill History.',
      highlights: [
        'Tap "Edit Items" or "Add Product" right inside Thermal Preview',
        'Filter History by Paid / Pending and sort by Newest or Amount',
        'Mark Pending customer bills as Paid in 1 tap',
      ],
      demoType: _DemoType.billHistoryEdit,
    ),
    _GuideStepData(
      badge: '6 OF 8 • PRINTING & UPI QR',
      title: 'Thermal Print, A4 PDF & Dynamic UPI QR',
      description:
          'Print on 58mm/80mm Bluetooth thermal printers or any System/Wi-Fi printer. Your UPI QR code prints with the exact bill total pre-filled.',
      highlights: [
        'Configure Bluetooth or System printer in Settings -> Printer',
        'Dynamic UPI QR prints on both Thermal Receipts & A4 PDFs',
        'Share crisp A4 Invoice PDFs directly to WhatsApp',
      ],
      demoType: _DemoType.thermalUpiQr,
    ),
    _GuideStepData(
      badge: '7 OF 8 • SALES DASHBOARD',
      title: 'Live Sales Analytics & Top Products',
      description:
          'Check Today, Weekly, and Monthly sales revenue, pending dues, and top-selling items at a glance from the Dashboard.',
      highlights: [
        'Real-time totals for Today, Weekly, Monthly & Pending',
        'See top-performing products ranked by sales & quantity',
        'Open from bottom bar or top-right Dashboard chart icon',
      ],
      demoType: _DemoType.dashboardSync,
    ),
    _GuideStepData(
      badge: '8 OF 8 • LOCAL & CLOUD DB BACKUP',
      title: 'Full Database Backup, Export & Restore',
      description:
          'Back up your entire SQLite .db file (products, web image links, bill history & settings) to Local Storage or Google Drive, and import/restore anytime.',
      highlights: [
        'Settings -> Database Backup & Restore',
        'Save .db locally (Downloads/Raseedo_Backups) or Share/Export',
        'One-tap Cloud Backup & Restore with Google Drive',
      ],
      demoType: _DemoType.dbBackupRestore,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _demoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();

    _arrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _demoController.dispose();
    _arrowController.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    setState(() {
      _isPlaying = !_isPlaying;
      if (_isPlaying) {
        _demoController.repeat();
        _arrowController.repeat(reverse: true);
      } else {
        _demoController.stop();
        _arrowController.stop();
      }
    });
  }

  void _nextPage() {
    if (_currentPage < _steps.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } else {
      Navigator.pop(context, AppGuideResult.completed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLast = _currentPage == _steps.length - 1;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF060A13) : const Color(0xFFF3F6FB),
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isFirstLaunch,
        title: const Text('Complete Feature Guide'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, AppGuideResult.completed),
            child: const Text(
              'Skip',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Progress bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: List.generate(_steps.length, (i) {
                  final active = i <= _currentPage;
                  return Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 4,
                      margin: EdgeInsets.only(right: i == _steps.length - 1 ? 0 : 4),
                      decoration: BoxDecoration(
                        color: active
                            ? const Color(0xFF2563EB)
                            : scheme.outline.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  );
                }),
              ),
            ),

            // Animated Walkthrough Slides
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _steps.length,
                onPageChanged: (idx) => setState(() => _currentPage = idx),
                itemBuilder: (context, index) {
                  final step = _steps[index];
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _AnimatedDemoStage(
                          demoType: step.demoType,
                          demoAnimation: _demoController,
                          arrowAnimation: _arrowController,
                          isPlaying: _isPlaying,
                          onTogglePlay: _togglePlayPause,
                        ),
                        const SizedBox(height: 16),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              step.badge,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: Color(0xFF3B82F6),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          step.title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          step.description,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              children: [
                                for (int i = 0; i < step.highlights.length; i++) ...[
                                  if (i > 0) const SizedBox(height: 8),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 17,
                                        color: Color(0xFF3B82F6),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          step.highlights[i],
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Bottom Navigation Controls
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  top: BorderSide(
                    color: scheme.outline.withValues(alpha: 0.15),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (_currentPage > 0)
                        OutlinedButton.icon(
                          onPressed: () {
                            _pageController.previousPage(
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                            );
                          },
                          icon: const Icon(Icons.arrow_back_rounded, size: 18),
                          label: const Text('Back'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: () => Navigator.pop(
                            context,
                            AppGuideResult.startLiveTour,
                          ),
                          icon: const Icon(Icons.touch_app_rounded, size: 18),
                          label: const Text('Live Tour'),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _nextPage,
                          icon: Icon(
                            isLast
                                ? Icons.check_circle_outline_rounded
                                : Icons.arrow_forward_rounded,
                            size: 19,
                          ),
                          label: Text(isLast ? 'Finish Guide' : 'Next Step'),
                        ),
                      ),
                    ],
                  ),
                  if (isLast) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(
                          context,
                          AppGuideResult.startLiveTour,
                        ),
                        icon: const Icon(Icons.my_location_rounded, size: 18),
                        label: const Text(
                          'Start Live Button-by-Button Tour on Home',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _DemoType {
  settingsSetup,
  webImageSearch,
  bulkAddProducts,
  fastBilling,
  billHistoryEdit,
  thermalUpiQr,
  dashboardSync,
  dbBackupRestore,
}

class _GuideStepData {
  final String badge;
  final String title;
  final String description;
  final List<String> highlights;
  final _DemoType demoType;

  const _GuideStepData({
    required this.badge,
    required this.title,
    required this.description,
    required this.highlights,
    required this.demoType,
  });
}

class _AnimatedDemoStage extends StatelessWidget {
  final _DemoType demoType;
  final Animation<double> demoAnimation;
  final Animation<double> arrowAnimation;
  final bool isPlaying;
  final VoidCallback onTogglePlay;

  const _AnimatedDemoStage({
    required this.demoType,
    required this.demoAnimation,
    required this.arrowAnimation,
    required this.isPlaying,
    required this.onTogglePlay,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 218,
      decoration: BoxDecoration(
        color: const Color(0xFF071124),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF1E3A5F)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: Listenable.merge([demoAnimation, arrowAnimation]),
                builder: (context, _) {
                  final t = demoAnimation.value;
                  final bounce = arrowAnimation.value * 8.0;
                  return _buildScene(t, bounce);
                },
              ),
            ),
            Positioned(
              top: 10,
              left: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF2563EB)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: isPlaying
                            ? const Color(0xFF10B981)
                            : Colors.amber,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isPlaying ? 'ANIMATED DEMO' : 'PAUSED',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              bottom: 10,
              right: 10,
              child: Material(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  onTap: onTogglePlay,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.all(7),
                    child: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: demoAnimation,
                builder: (_, _) => LinearProgressIndicator(
                  value: demoAnimation.value,
                  minHeight: 3,
                  backgroundColor: Colors.white10,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF3B82F6),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScene(double t, double bounce) {
    switch (demoType) {
      case _DemoType.settingsSetup:
        final highlightUpi = t > 0.5;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _mockTile(
                icon: Icons.photo_library_outlined,
                title: 'Shop Logo',
                subtitle: 'Upload from Gallery',
                active: !highlightUpi,
              ),
              const SizedBox(height: 10),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  _mockTile(
                    icon: Icons.storefront_outlined,
                    title: 'Business Details',
                    subtitle: 'Name • Address • Phone • UPI ID',
                    active: highlightUpi,
                  ),
                  Positioned(
                    right: 10 + bounce,
                    top: 12,
                    child: const Icon(
                      Icons.arrow_back_rounded,
                      color: Color(0xFF60A5FA),
                      size: 26,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

      case _DemoType.webImageSearch:
        final found = t > 0.45;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _mockTile(
                      icon: Icons.image_search_rounded,
                      title: 'Web Search',
                      subtitle: found ? 'Image Found!' : 'Searching...',
                      active: true,
                    ),
                    const SizedBox(height: 8),
                    _mockTile(
                      icon: Icons.photo_library_outlined,
                      title: 'Gallery Photo',
                      subtitle: 'Optional Custom Image',
                      active: false,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Transform.translate(
                  offset: Offset(bounce * 0.5, 0),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFF60A5FA),
                    size: 24,
                  ),
                ),
              ),
              Container(
                width: 96,
                height: 112,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF101C33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: found
                        ? const Color(0xFF10B981)
                        : const Color(0xFF2563EB),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      found ? Icons.check_circle_rounded : Icons.public_rounded,
                      color: found
                          ? const Color(0xFF10B981)
                          : const Color(0xFF60A5FA),
                      size: 32,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      found ? 'Saved Link' : 'Fetching...',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case _DemoType.bulkAddProducts:
        final visibleRows = (t * 4).floor().clamp(1, 3);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.playlist_add_rounded,
                    color: Color(0xFF60A5FA),
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Bulk Add • Quick Rows & Paste List',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                  const Spacer(),
                  Transform.translate(
                    offset: Offset(0, -bounce * 0.4),
                    child: const Icon(
                      Icons.arrow_downward_rounded,
                      color: Color(0xFF10B981),
                      size: 18,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (int i = 0; i < visibleRows; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101C33),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF2563EB)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '#${i + 1}',
                        style: const TextStyle(
                          color: Color(0xFF60A5FA),
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          ['Item A • ₹120', 'Item B • ₹250', 'Item C • ₹80'][i],
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xFF10B981),
                        size: 16,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );

      case _DemoType.fastBilling:
        final pulse = 1.0 + 0.08 * math.sin(t * math.pi * 4);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Transform.scale(
                  scale: pulse,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101C33),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF3B82F6),
                        width: 1.5,
                      ),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          color: Color(0xFF60A5FA),
                          size: 32,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Tap Product',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Enter Price & Qty',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Transform.translate(
                  offset: Offset(bounce * 0.6, 0),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFF60A5FA),
                    size: 28,
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C1526),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF1E3A5F)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.shopping_cart_checkout_rounded,
                        color: Color(0xFF10B981),
                        size: 30,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'View Bill',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          t > 0.5 ? '2 items • ₹370' : '1 item • ₹120',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

      case _DemoType.billHistoryEdit:
        final isPaid = t > 0.5;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _mockTile(
                icon: Icons.edit_note_rounded,
                title: 'Edit Bill #104',
                subtitle: 'Add/remove items or change qty before print',
                active: !isPaid,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF101C33),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isPaid
                        ? const Color(0xFF10B981)
                        : Colors.orange.shade700,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isPaid
                          ? Icons.check_circle_rounded
                          : Icons.pending_actions_rounded,
                      color: isPaid
                          ? const Color(0xFF10B981)
                          : Colors.orange.shade400,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isPaid ? 'Status: PAID' : 'Status: PENDING',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(-bounce * 0.4, 0),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Color(0xFF60A5FA),
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case _DemoType.thermalUpiQr:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 135,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'THERMAL RECEIPT',
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Divider(height: 8, color: Colors.black54),
                    const Text(
                      'TOTAL: Rs. 450.00',
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Icon(
                      Icons.qr_code_2_rounded,
                      size: 56,
                      color: t > 0.4 ? Colors.black : const Color(0xFF2563EB),
                    ),
                    const Text(
                      'SCAN & PAY UPI',
                      style: TextStyle(
                        color: Colors.black87,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Transform.translate(
                      offset: Offset(-bounce * 0.5, 0),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.arrow_back_rounded,
                            color: Color(0xFF60A5FA),
                            size: 20,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Dynamic QR',
                            style: TextStyle(
                              color: Color(0xFF60A5FA),
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Auto-fills exact bill amount on GPay, PhonePe & Paytm.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case _DemoType.dashboardSync:
        final bar1 = 30.0 + 35.0 * ((t * 1.4).clamp(0.0, 1.0));
        final bar2 = 45.0 + 40.0 * ((t * 1.2).clamp(0.0, 1.0));
        final bar3 = 25.0 + 55.0 * t;
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 36, 18, 16),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _miniBar('Today', bar1, const Color(0xFF3B82F6)),
                    _miniBar('Week', bar2, const Color(0xFF10B981)),
                    _miniBar('Month', bar3, const Color(0xFF60A5FA)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF101C33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF1E3A5F)),
                ),
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.bar_chart_rounded,
                      color: Color(0xFF60A5FA),
                      size: 30,
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Analytics',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      'Live Totals',
                      style: TextStyle(color: Colors.white60, fontSize: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case _DemoType.dbBackupRestore:
        final cloudPhase = t > 0.5;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 36, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101C33),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: !cloudPhase
                          ? const Color(0xFF3B82F6)
                          : const Color(0xFF1E3A5F),
                    ),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.sd_storage_outlined,
                        color: Color(0xFF60A5FA),
                        size: 28,
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Local .db',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Import / Export',
                        style: TextStyle(color: Colors.white70, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Transform.translate(
                  offset: Offset(0, -bounce * 0.4),
                  child: const Icon(
                    Icons.sync_rounded,
                    color: Color(0xFF10B981),
                    size: 26,
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101C33),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cloudPhase
                          ? const Color(0xFF10B981)
                          : const Color(0xFF1E3A5F),
                    ),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.cloud_done_rounded,
                        color: Color(0xFF10B981),
                        size: 28,
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Google Drive',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Cloud Backup',
                        style: TextStyle(color: Colors.white70, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _mockTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool active,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF102446) : const Color(0xFF0C1526),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? const Color(0xFF3B82F6) : const Color(0xFF1B2B48),
          width: active ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF60A5FA), size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white70, fontSize: 10.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniBar(String label, double height, Color color) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          width: 24,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// LIVE SPOTLIGHT COACH-MARK TOUR OVERLAY (`HomeSpotlightTourOverlay`)
// =============================================================================

class SpotlightStep {
  final GlobalKey targetKey;
  final String title;
  final String description;

  const SpotlightStep({
    required this.targetKey,
    required this.title,
    required this.description,
  });
}

class HomeSpotlightTourOverlay extends StatefulWidget {
  final List<SpotlightStep> steps;
  final VoidCallback onFinish;

  const HomeSpotlightTourOverlay({
    super.key,
    required this.steps,
    required this.onFinish,
  });

  @override
  State<HomeSpotlightTourOverlay> createState() =>
      _HomeSpotlightTourOverlayState();
}

class _HomeSpotlightTourOverlayState extends State<HomeSpotlightTourOverlay>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Rect? _getTargetRect(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null) return null;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final offset = box.localToGlobal(Offset.zero);
    return offset & box.size;
  }

  void _next() {
    if (_index < widget.steps.length - 1) {
      setState(() => _index++);
    } else {
      widget.onFinish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final step = widget.steps[_index];
    final rect = _getTargetRect(step.targetKey);
    final isTopHalf = rect != null && rect.center.dy < screen.height * 0.5;
    final isLast = _index == widget.steps.length - 1;

    final double? cardTop = isTopHalf
        ? (rect.bottom + 56).clamp(100.0, screen.height - 230)
        : null;
    final double? cardBottom = isTopHalf
        ? null
        : ((screen.height - (rect?.top ?? screen.height - 100)) + 56)
            .clamp(100.0, screen.height - 230);

    return Material(
      color: Colors.black.withValues(alpha: 0.72),
      child: Stack(
        children: [
          if (rect != null)
            AnimatedBuilder(
              animation: _pulseController,
              builder: (_, _) {
                final pad = 6.0 + _pulseController.value * 5.0;
                return Positioned(
                  left: (rect.left - pad).clamp(4.0, screen.width - 20),
                  top: (rect.top - pad).clamp(4.0, screen.height - 20),
                  width: rect.width + pad * 2,
                  height: rect.height + pad * 2,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFF3B82F6),
                        width: 2.5,
                      ),
                      color: const Color(0xFF2563EB).withValues(alpha: 0.14),
                    ),
                  ),
                );
              },
            ),
          if (rect != null)
            AnimatedBuilder(
              animation: _pulseController,
              builder: (_, _) {
                final shift = _pulseController.value * 10.0;
                final arrowTop = isTopHalf
                    ? rect.bottom + 12 + shift
                    : rect.top - 48 - shift;
                final arrowLeft =
                    (rect.center.dx - 18).clamp(16.0, screen.width - 52);
                return Positioned(
                  left: arrowLeft,
                  top: arrowTop.clamp(24.0, screen.height - 60),
                  child: Icon(
                    isTopHalf
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: const Color(0xFF60A5FA),
                    size: 36,
                  ),
                );
              },
            ),
          Positioned(
            left: 18,
            right: 18,
            top: cardTop,
            bottom: cardBottom,
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1428),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF2563EB), width: 1.4),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${_index + 1} / ${widget.steps.length}',
                          style: const TextStyle(
                            color: Color(0xFF60A5FA),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: widget.onFinish,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: Colors.white70,
                        ),
                        child: const Text('Skip Tour'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    step.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    step.description,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (_index > 0)
                        TextButton(
                          onPressed: () => setState(() => _index--),
                          child: const Text(
                            'Back',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _next,
                        child: Text(isLast ? 'Got It!' : 'Next'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
