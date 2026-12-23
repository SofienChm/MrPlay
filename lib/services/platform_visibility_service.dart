import 'dart:convert';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/platform_constants.dart';
import '../data/models/platform_model.dart';
import 'firebase_apps.dart';

/// Decides which catalog platforms appear on the hub
/// (Settings → Manage Platforms).
///
/// Priority, per platform:
/// 1. the user's own choice (once they flip its switch), always wins;
/// 2. Remote Config `platform_<id>_enabled` (true = shown for everyone,
///    false = hidden for everyone who hasn't chosen);
/// 3. [PlatformConstants.defaultVisible] when the key isn't set.
///
/// Remote Config `platforms_reset` = true clears, once, the platforms the user
/// hid, so the defaults come back. Platforms the user turned on stay on. To
/// reset again later, set it to false (devices re-arm when they see false),
/// then true again.
class PlatformVisibilityService {
  PlatformVisibilityService._();

  static final PlatformVisibilityService instance =
      PlatformVisibilityService._();

  static const String _overridesKey = 'platform_visibility_overrides';
  static const String _resetDoneKey = 'platform_visibility_reset_done';
  static const String _resetRemoteKey = 'platforms_reset';

  static String remoteKeyOf(PlatformModel p) => 'platform_${p.id}_enabled';

  /// Platform id → the user's choice. Only platforms the user flipped.
  Map<String, bool> _overrides = {};

  /// Platform id → Remote Config value. Only keys set in the console.
  Map<String, bool> _remote = {};

  /// Catalog platforms currently shown on the hub, in catalog order.
  final ValueNotifier<List<PlatformModel>> visible =
      ValueNotifier<List<PlatformModel>>(PlatformConstants.all
          .where((p) => PlatformConstants.defaultVisible.contains(p.id))
          .toList());

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_overridesKey);
      _overrides = raw == null
          ? {}
          : (jsonDecode(raw) as Map<String, dynamic>)
              .map((k, v) => MapEntry(k, v == true));
    } catch (_) {}
    await applyRemoteConfig();
  }

  /// Re-reads the platform keys from the activated Remote Config. Called on
  /// start and after every fetch / real-time update.
  Future<void> applyRemoteConfig() async {
    try {
      final rc = FirebaseApps.remoteConfig;
      final remote = <String, bool>{};
      for (final p in PlatformConstants.all) {
        final value = rc.getValue(remoteKeyOf(p));
        if (value.source == ValueSource.valueRemote) {
          remote[p.id] = value.asBool();
        }
      }
      _remote = remote;
      await _applyReset(rc);
    } catch (_) {}
    _publish();
  }

  Future<void> _applyReset(FirebaseRemoteConfig rc) async {
    final prefs = await SharedPreferences.getInstance();
    final value = rc.getValue(_resetRemoteKey);
    final reset = value.source == ValueSource.valueRemote && value.asBool();
    final done = prefs.getBool(_resetDoneKey) ?? false;
    if (reset && !done) {
      // Keep what the user turned on; forget only what they hid.
      _overrides.removeWhere((_, shown) => !shown);
      await prefs.setString(_overridesKey, jsonEncode(_overrides));
      await prefs.setBool(_resetDoneKey, true);
    } else if (!reset && done) {
      await prefs.setBool(_resetDoneKey, false);
    }
  }

  /// Whether [p] is shown on the hub right now.
  bool isVisible(PlatformModel p) =>
      _overrides[p.id] ??
      _remote[p.id] ??
      PlatformConstants.defaultVisible.contains(p.id);

  /// Saves the user's choice for [p]; it wins over Remote Config.
  Future<void> setVisible(PlatformModel p, bool shown) async {
    _overrides[p.id] = shown;
    _publish();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_overridesKey, jsonEncode(_overrides));
    } catch (_) {}
  }

  void _publish() {
    final next = PlatformConstants.all.where(isVisible).toList();
    if (!listEquals(next, visible.value)) visible.value = next;
  }
}
