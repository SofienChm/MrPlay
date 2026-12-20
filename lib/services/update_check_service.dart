import 'dart:ui' show ImageFilter;

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants/app_constants.dart';

/// Shows a small "new version available" popup when the App Store version set
/// in Firebase Remote Config (`latest_ios_version`) is newer than the
/// installed one. "Later" hides it for that version for [_snooze].
class UpdateCheckService {
  UpdateCheckService._();

  static const String _latestVersionKey = 'latest_ios_version';
  static const String _messageKey = 'update_message';
  static const String _defaultMessage =
      'A new version of MrPlay is available with new features and fixes.';
  static const String _snoozedVersionPref = 'update_snoozed_version';
  static const String _snoozedAtPref = 'update_snoozed_at';
  static const Duration _snooze = Duration(days: 3);

  static bool _shownThisSession = false;

  static Future<void> checkAndPrompt(BuildContext context) async {
    if (_shownThisSession) return;
    try {
      final config = FirebaseRemoteConfig.instance;
      await config.setConfigSettings(RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: const Duration(hours: 1),
      ));
      await config.setDefaults(const {
        _latestVersionKey: '',
        _messageKey: _defaultMessage,
      });
      await config.fetchAndActivate();

      final latest = config.getString(_latestVersionKey).trim();
      if (latest.isEmpty) return;
      final installed = (await PackageInfo.fromPlatform()).version;
      if (!_isNewer(latest, installed)) return;

      final prefs = await SharedPreferences.getInstance();
      final snoozedAt = prefs.getInt(_snoozedAtPref);
      if (prefs.getString(_snoozedVersionPref) == latest &&
          snoozedAt != null &&
          DateTime.now().difference(
                  DateTime.fromMillisecondsSinceEpoch(snoozedAt)) <
              _snooze) {
        return;
      }

      if (!context.mounted || _shownThisSession) return;
      _shownThisSession = true;
      final message = config.getString(_messageKey).trim();
      final update = await showDialog<bool>(
        context: context,
        barrierColor: Colors.black45,
        builder: (_) => _UpdateDialog(
          message: message.isEmpty ? _defaultMessage : message,
        ),
      );
      if (update == true) {
        // Straight into the App Store app on MrPlay's page; web link as
        // fallback.
        final opened = await launchUrl(
            Uri.parse(
                'itms-apps://apps.apple.com/app/id${AppConstants.appStoreAppId}'),
            mode: LaunchMode.externalApplication);
        if (!opened) {
          await launchUrl(Uri.parse(AppConstants.appStoreUrl),
              mode: LaunchMode.externalApplication);
        }
      } else {
        await prefs.setString(_snoozedVersionPref, latest);
        await prefs.setInt(
            _snoozedAtPref, DateTime.now().millisecondsSinceEpoch);
      }
    } catch (e) {
      debugPrint('[MrPlay] update check failed: $e');
    }
  }

  /// True when [latest] (e.g. "2.0.3") is above [installed] (e.g. "2.0.2").
  static bool _isNewer(String latest, String installed) {
    List<int> parts(String v) =>
        v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final a = parts(latest);
    final b = parts(installed);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Material(
          type: MaterialType.transparency,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF3A3A3C).withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(24),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.12)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.system_update_rounded,
                        color: Colors.white, size: 34),
                    const SizedBox(height: 12),
                    const Text(
                      'Update available',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 14, height: 1.35),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Update',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Later',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 15)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
