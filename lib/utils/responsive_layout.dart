// =============================================================================
// RESPONSIVE LAYOUT HELPER (`utils/responsive_layout.dart`)
// Kya karta hai: Poori app (HomeScreen, BillScreen, etc.) ke liye single source of truth breakpoints define karta hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';

class ResponsiveLayout {
  ResponsiveLayout._();

  /// Tablets, foldables, desktops aur wide screens (>= 600dp shortestSide ya >= 760dp width).
  static bool isTabletOrDesktop(Size mediaSize, double maxWidth) {
    return mediaSize.shortestSide >= 600 || maxWidth >= 760;
  }

  /// Mobile phone horizontal (landscape) orientation me ho aur width >= 520dp ho.
  static bool isMobileLandscape(Size mediaSize, double maxWidth) {
    return !isTabletOrDesktop(mediaSize, maxWidth) &&
        mediaSize.width > mediaSize.height &&
        maxWidth >= 520;
  }

  /// Split view active hai ya nahi:
  /// - Tablets / Big screens: ALWAYS ON
  /// - Mobile landscape: ON
  /// - Mobile portrait: User Setting (`splitViewOnMobile`) par depend karta hai
  static bool isSplitViewActive(
    Size mediaSize,
    double maxWidth,
    bool splitViewOnMobile,
  ) {
    return isTabletOrDesktop(mediaSize, maxWidth) ||
        isMobileLandscape(mediaSize, maxWidth) ||
        splitViewOnMobile;
  }

  /// Divider draggable/adjustable sirf Big Screens aur Mobile Landscape me hota hai.
  static bool isSplitAdjustable(Size mediaSize, double maxWidth) {
    return isTabletOrDesktop(mediaSize, maxWidth) ||
        isMobileLandscape(mediaSize, maxWidth);
  }
}
