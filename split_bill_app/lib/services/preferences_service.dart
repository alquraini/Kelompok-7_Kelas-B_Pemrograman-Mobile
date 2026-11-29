import 'package:shared_preferences/shared_preferences.dart';

class AppInitialPreferences {
  final bool isDarkMode;
  final bool isLoggedIn;
  final String? userId;
  final String? userEmail;
  final String baseCurrency;
  final String targetCurrency;

  const AppInitialPreferences({
    required this.isDarkMode,
    required this.isLoggedIn,
    this.userId,
    this.userEmail,
    this.baseCurrency = 'USD',
    this.targetCurrency = 'IDR',
  });
}

class PreferencesService {
  PreferencesService._();
  static final PreferencesService instance = PreferencesService._();

  static const String _keyDarkMode = 'pref_dark_mode';
  static const String _keyIsLoggedIn = 'pref_is_logged_in';
  static const String _keyUserId = 'pref_user_id';
  static const String _keyUserEmail = 'pref_user_email';
  static const String _keyBaseCurrency = 'pref_base_currency';
  static const String _keyTargetCurrency = 'pref_target_currency';

  String _sanitizeCurrency(String? raw, String fallback) {
    final clean = raw?.trim().toUpperCase() ?? '';
    return clean.isNotEmpty ? clean : fallback;
  }

  Future<void> setDarkMode(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyDarkMode, value);
    } catch (_) {}
  }

  Future<bool> isDarkMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyDarkMode) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setBaseCurrency(String currency) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyBaseCurrency, _sanitizeCurrency(currency, 'USD'));
    } catch (_) {}
  }

  Future<String> getBaseCurrency() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _sanitizeCurrency(prefs.getString(_keyBaseCurrency), 'USD');
    } catch (_) {
      return 'USD';
    }
  }

  Future<void> setTargetCurrency(String currency) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _keyTargetCurrency,
        _sanitizeCurrency(currency, 'IDR'),
      );
    } catch (_) {}
  }

  Future<String> getTargetCurrency() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _sanitizeCurrency(prefs.getString(_keyTargetCurrency), 'IDR');
    } catch (_) {
      return 'IDR';
    }
  }

  Future<void> saveUserSession({
    required bool isLoggedIn,
    String? userId,
    String? userEmail,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyIsLoggedIn, isLoggedIn);

      final cleanUid = userId?.trim();
      if (cleanUid != null && cleanUid.isNotEmpty) {
        await prefs.setString(_keyUserId, cleanUid);
      } else if (!isLoggedIn) {
        await prefs.remove(_keyUserId);
      }

      final cleanEmail = userEmail?.trim();
      if (cleanEmail != null && cleanEmail.isNotEmpty) {
        await prefs.setString(_keyUserEmail, cleanEmail);
      } else if (!isLoggedIn) {
        await prefs.remove(_keyUserEmail);
      }
    } catch (_) {}
  }

  Future<bool> isLoggedIn() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyIsLoggedIn) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getSavedUserId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = prefs.getString(_keyUserId)?.trim();
      return (uid != null && uid.isNotEmpty) ? uid : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> getSavedUserEmail() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final email = prefs.getString(_keyUserEmail)?.trim();
      return (email != null && email.isNotEmpty) ? email : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearUserSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyIsLoggedIn, false);
      await prefs.remove(_keyUserId);
      await prefs.remove(_keyUserEmail);
    } catch (_) {}
  }

  Future<AppInitialPreferences> loadInitialPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawUid = prefs.getString(_keyUserId)?.trim();
      final rawEmail = prefs.getString(_keyUserEmail)?.trim();

      return AppInitialPreferences(
        isDarkMode: prefs.getBool(_keyDarkMode) ?? false,
        isLoggedIn: prefs.getBool(_keyIsLoggedIn) ?? false,
        userId: (rawUid != null && rawUid.isNotEmpty) ? rawUid : null,
        userEmail: (rawEmail != null && rawEmail.isNotEmpty) ? rawEmail : null,
        baseCurrency: _sanitizeCurrency(prefs.getString(_keyBaseCurrency), 'USD'),
        targetCurrency:
            _sanitizeCurrency(prefs.getString(_keyTargetCurrency), 'IDR'),
      );
    } catch (_) {
      return const AppInitialPreferences(
        isDarkMode: false,
        isLoggedIn: false,
        baseCurrency: 'USD',
        targetCurrency: 'IDR',
      );
    }
  }
}