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

  Future<void> setDarkMode(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDarkMode, value);
  }

  Future<bool> isDarkMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyDarkMode) ?? false;
  }

  Future<void> setBaseCurrency(String currency) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseCurrency, currency.trim().toUpperCase());
  }

  Future<String> getBaseCurrency() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyBaseCurrency) ?? 'USD';
  }

  Future<void> setTargetCurrency(String currency) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyTargetCurrency, currency.trim().toUpperCase());
  }

  Future<String> getTargetCurrency() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyTargetCurrency) ?? 'IDR';
  }

  Future<void> saveUserSession({
    required bool isLoggedIn,
    String? userId,
    String? userEmail,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyIsLoggedIn, isLoggedIn);

    if (userId != null && userId.isNotEmpty) {
      await prefs.setString(_keyUserId, userId);
    } else if (!isLoggedIn) {
      await prefs.remove(_keyUserId);
    }

    if (userEmail != null && userEmail.isNotEmpty) {
      await prefs.setString(_keyUserEmail, userEmail);
    } else if (!isLoggedIn) {
      await prefs.remove(_keyUserEmail);
    }
  }

  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyIsLoggedIn) ?? false;
  }

  Future<String?> getSavedUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserId);
  }

  Future<String?> getSavedUserEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserEmail);
  }

  Future<void> clearUserSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyIsLoggedIn, false);
    await prefs.remove(_keyUserId);
    await prefs.remove(_keyUserEmail);
  }

  Future<AppInitialPreferences> loadInitialPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    return AppInitialPreferences(
      isDarkMode: prefs.getBool(_keyDarkMode) ?? false,
      isLoggedIn: prefs.getBool(_keyIsLoggedIn) ?? false,
      userId: prefs.getString(_keyUserId),
      userEmail: prefs.getString(_keyUserEmail),
      baseCurrency: prefs.getString(_keyBaseCurrency) ?? 'USD',
      targetCurrency: prefs.getString(_keyTargetCurrency) ?? 'IDR',
    );
  }
}