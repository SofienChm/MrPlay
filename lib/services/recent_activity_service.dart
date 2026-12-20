import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/video.dart';
import '../data/repositories/settings_repository.dart';

class RecentActivityService {
  RecentActivityService._();

  static final RecentActivityService instance = RecentActivityService._();

  static const String _prefsKey = 'recent_videos';
  static const String _appGroupId = 'group.com.mrplay.shared';
  static const String _widgetKind = 'MrPlayRecentWidget';
  static const String _widgetDataKey = 'recent';
  static const int _maxEntries = 50;

  bool _groupConfigured = false;

  Future<void> _configureWidget() async {
    if (_groupConfigured) return;
    await HomeWidget.setAppGroupId(_appGroupId);
    _groupConfigured = true;
  }

  /// Returns the stored entries, newest first. Always returns a fresh
  /// modifiable list (never a const/unmodifiable one) so callers can mutate
  /// the result.
  Future<List<Map<String, dynamic>>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const [];
      return decoded.map((dynamic item) {
        if (item is! Map) return <String, dynamic>{};
        return <String, dynamic>{
          'title': item['title'] as String?,
          'url': item['url'] as String?,
          'platform': item['platform'] as String?,
          'date': item['date'] as int? ?? 0,
        };
      }).where((e) => (e['url'] as String?)?.isNotEmpty ?? false).toList()
        ..sort((a, b) => b['date'].compareTo(a['date']));
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  // Placeholder titles used until the page reports the real one.
  static const Set<String> _placeholderTitles = {
    'YouTube video',
    'Playing video',
  };

  // Runs history writes one at a time so a title update never reads the
  // list before the entry it updates has been saved.
  Future<void> _pending = Future.value();

  Future<void> _serial(Future<void> Function() op) =>
      _pending = _pending.then((_) => op()).catchError(
          (Object e) => debugPrint('[MrPlay] history write failed: $e'));

  Future<void> recordVideo(Video video) => _serial(() => _recordVideo(video));

  Future<void> _recordVideo(Video video) async {
    // "Enable Watch History" off means nothing is recorded.
    if (!await SettingsRepository.getHistoryEnabled()) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = <String, dynamic>{
      'title': video.title,
      'url': video.videoUrl,
      'platform': video.platform.isEmpty ? 'Web' : video.platform,
      'date': now,
    };
    final entries = List<Map<String, dynamic>>.of(await load());
    entries.removeWhere((e) => e['url'] == video.videoUrl);
    entries.insert(0, entry);
    // Keep only entries from last 15 days (15 * 24 * 60 * 60 * 1000 = 1,296,000,000 ms)
    final fifteenDaysMs = 15 * 24 * 60 * 60 * 1000;
    entries.removeWhere((e) => now - e['date'] > fifteenDaysMs);
    if (entries.length > _maxEntries) {
      entries.removeRange(_maxEntries, entries.length);
    }
    await _persist(entries);
  }

  /// Replaces the placeholder title ("YouTube video") recorded when the
  /// video opened with the real one once the page reports it.
  Future<void> updateVideo(String previousUrl, Video video) =>
      _serial(() => _updateVideo(previousUrl, video));

  Future<void> _updateVideo(String previousUrl, Video video) async {
    if (video.title.isEmpty || _placeholderTitles.contains(video.title)) {
      return;
    }
    final entries = List<Map<String, dynamic>>.of(await load());
    final i = entries.indexWhere(
        (e) => e['url'] == previousUrl || e['url'] == video.videoUrl);
    if (i < 0 || entries[i]['title'] == video.title) return;
    entries[i]['title'] = video.title;
    if (video.videoUrl.isNotEmpty) entries[i]['url'] = video.videoUrl;
    await _persist(entries);
  }

  Future<void> clear() async {
    await _persist(const []);
  }

  Future<void> _persist(List<Map<String, dynamic>> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(entries));
    try {
      await _configureWidget();
      await HomeWidget.saveWidgetData(_widgetDataKey, jsonEncode(entries));
      await HomeWidget.updateWidget(iOSName: _widgetKind);
    } catch (e) { debugPrint('[MrPlay] home widget update failed: $e'); }
  }
}
