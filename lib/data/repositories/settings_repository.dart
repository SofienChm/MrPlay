import 'package:shared_preferences/shared_preferences.dart';

class SettingsRepository {
  static const String _themeKey = 'theme_mode';
  static const String _defaultPlatformKey = 'default_platform';
  static const String _lastPlatformUrlKey = 'last_platform_url';
  static const String _lastActiveAtKey = 'last_active_at';
  static const String _platformChosenAtKey = 'platform_chosen_at';
  static const String _accentColorKey = 'accent_color';
  static const String _hubBackgroundKey = 'hub_background';
  static const String _adBlockKey = 'ad_block_enabled';
  static const String _backgroundAudioKey = 'background_audio_enabled';
  static const String _historyKey = 'history_enabled';
  static const String _fullscreenOnRotationKey = 'fullscreen_on_rotation';

  /// Hub platform shown first until the user picks another in Settings.
  static const String defaultPlatform = 'DailyMotion';

  /// Default accent color (red), matches the first choice in the picker.
  static const int defaultAccentColor = 0xFFF44336;

  /// Default hub background palette index (8 = "Totally Dark", index in
  /// HubBackgrounds.palettes).
  static const int defaultHubBackground = 8;

  static Future<SharedPreferences> get _prefs =>
      SharedPreferences.getInstance();

  static Future<String> getThemeMode() async {
    final prefs = await _prefs;
    return prefs.getString(_themeKey) ?? 'system';
  }

  static Future<void> setThemeMode(String mode) async {
    final prefs = await _prefs;
    await prefs.setString(_themeKey, mode);
  }

  static Future<String> getDefaultPlatform() async {
    final prefs = await _prefs;
    return prefs.getString(_defaultPlatformKey) ?? defaultPlatform;
  }

  static Future<void> setDefaultPlatform(String name) async {
    final prefs = await _prefs;
    await prefs.setString(_defaultPlatformKey, name);
  }

  static Future<String?> getLastPlatformUrl() async {
    final prefs = await _prefs;
    return prefs.getString(_lastPlatformUrlKey);
  }

  /// How long the platform chosen on the hub is reopened at launch, counted
  /// from the first choice (leaving or reopening the app does not extend it).
  static const Duration platformSessionWindow = Duration(hours: 25);

  /// Saves the platform chosen on the hub. The session window starts on the
  /// first choice only: picking again while it is still open keeps its start.
  static Future<void> setLastPlatformUrl(String url) async {
    final prefs = await _prefs;
    await prefs.setString(_lastPlatformUrlKey, url);
    if (!await isPlatformSessionActive()) {
      await prefs.setInt(
          _platformChosenAtKey, DateTime.now().millisecondsSinceEpoch);
    }
  }

  /// When the current session window started (first platform choice).
  /// Falls back to the legacy "last active" time for installs that predate
  /// the window key.
  static Future<DateTime?> getPlatformChosenAt() async {
    final prefs = await _prefs;
    final ms = prefs.getInt(_platformChosenAtKey) ??
        prefs.getInt(_lastActiveAtKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Whether the platform chosen on the hub is still within its window.
  static Future<bool> isPlatformSessionActive() async {
    final chosenAt = await getPlatformChosenAt();
    return chosenAt != null &&
        DateTime.now().difference(chosenAt) < platformSessionWindow;
  }

  static Future<int> getAccentColor() async {
    final prefs = await _prefs;
    return prefs.getInt(_accentColorKey) ?? defaultAccentColor;
  }

  static Future<void> setAccentColor(int value) async {
    final prefs = await _prefs;
    await prefs.setInt(_accentColorKey, value);
  }

  static Future<int> getHubBackground() async {
    final prefs = await _prefs;
    return prefs.getInt(_hubBackgroundKey) ?? defaultHubBackground;
  }

  static Future<void> setHubBackground(int index) async {
    final prefs = await _prefs;
    await prefs.setInt(_hubBackgroundKey, index);
  }

  /// "Block ads & trackers" toggle. Off by default: the user opts in from
  /// Settings → Toggles.
  static Future<bool> getAdBlockEnabled() async {
    final prefs = await _prefs;
    return prefs.getBool(_adBlockKey) ?? false;
  }

  static Future<void> setAdBlockEnabled(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_adBlockKey, enabled);
  }

  /// "Background play" toggle. Off by default: the user opts in to keep
  /// audio playing when the app is backgrounded.
  static Future<bool> getBackgroundAudioEnabled() async {
    final prefs = await _prefs;
    return prefs.getBool(_backgroundAudioKey) ?? false;
  }

  static Future<void> setBackgroundAudioEnabled(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_backgroundAudioKey, enabled);
  }

  /// "Watch history" toggle. On by default.
  static Future<bool> getHistoryEnabled() async {
    final prefs = await _prefs;
    return prefs.getBool(_historyKey) ?? true;
  }

  static Future<void> setHistoryEnabled(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_historyKey, enabled);
  }

  /// "Enter fullscreen on device rotation" toggle. On by default.
  static Future<bool> getFullscreenOnRotation() async {
    final prefs = await _prefs;
    return prefs.getBool(_fullscreenOnRotationKey) ?? true;
  }

  static Future<void> setFullscreenOnRotation(bool enabled) async {
    final prefs = await _prefs;
    await prefs.setBool(_fullscreenOnRotationKey, enabled);
  }

  static Future<void> clearCache() async {
    final prefs = await _prefs;
    await prefs.remove(_themeKey);
    await prefs.remove(_defaultPlatformKey);
    await prefs.remove(_lastPlatformUrlKey);
    await prefs.remove(_lastActiveAtKey);
    await prefs.remove(_platformChosenAtKey);
    await prefs.remove(_accentColorKey);
    await prefs.remove(_hubBackgroundKey);
    await prefs.remove(_adBlockKey);
    await prefs.remove(_backgroundAudioKey);
    await prefs.remove(_historyKey);
    await prefs.remove(_fullscreenOnRotationKey);
  }

  static Future<bool> getBannerDismissed(String key) async {
    final prefs = await _prefs;
    return prefs.getBool(key) ?? false;
  }

  static Future<void> setBannerDismissed(String key, bool value) async {
    final prefs = await _prefs;
    if (value) {
      await prefs.setBool(key, true);
    } else {
      await prefs.remove(key);
    }
  }
}
