// =============================================================================
// THEME PROVIDER (`providers/theme_provider.dart`)
// Kya karta hai: App ka Dark Mode, AMOLED Pure-Black Dark Mode, aur Material You Dynamic Color state manage karta hai aur SQLite me persist rakhta hai.
// =============================================================================

import 'package:material_ui/material_ui.dart';
import '../services/db_helper.dart';

class ThemeProvider extends ChangeNotifier {
  static const String _keyAmoledDark = 'theme_amoled_dark';
  static const String _keyDynamicColor = 'theme_dynamic_color';

  bool _isDarkMode = false;
  bool _isAmoledDark = false;
  bool _useDynamicColor = false;
  bool _isLoading = true;

  bool get isDarkMode => _isDarkMode;
  bool get isAmoledDark => _isAmoledDark;
  bool get useDynamicColor => _useDynamicColor;
  bool get isLoading => _isLoading;

  ThemeMode get themeMode => _isDarkMode ? ThemeMode.dark : ThemeMode.light;

  ThemeProvider() {
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      _isDarkMode = await DBHelper.isDarkMode();
      final amoledRaw = await DBHelper.getStringSetting(_keyAmoledDark);
      final dynamicRaw = await DBHelper.getStringSetting(_keyDynamicColor);
      _isAmoledDark = amoledRaw == '1';
      _useDynamicColor = dynamicRaw == '1';
    } catch (e) {
      debugPrint('Theme load error: $e');
      _isDarkMode = false;
      _isAmoledDark = false;
      _useDynamicColor = false;
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<void> toggleTheme() => setDarkMode(!_isDarkMode);

  Future<void> setDarkMode(bool enabled) async {
    _isDarkMode = enabled;
    notifyListeners();
    try {
      await DBHelper.setDarkMode(_isDarkMode);
    } catch (e) {
      debugPrint('Theme save error: $e');
    }
  }

  Future<void> setAmoledDark(bool enabled) async {
    _isAmoledDark = enabled;
    if (enabled && !_isDarkMode) {
      _isDarkMode = true;
    }
    notifyListeners();
    try {
      await DBHelper.setStringSetting(_keyAmoledDark, enabled ? '1' : '0');
      if (enabled) {
        await DBHelper.setDarkMode(true);
      }
    } catch (e) {
      debugPrint('AMOLED theme save error: $e');
    }
  }

  Future<void> setDynamicColor(bool enabled) async {
    _useDynamicColor = enabled;
    notifyListeners();
    try {
      await DBHelper.setStringSetting(_keyDynamicColor, enabled ? '1' : '0');
    } catch (e) {
      debugPrint('Dynamic color save error: $e');
    }
  }
}
