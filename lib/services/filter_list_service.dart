import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Browser-wide ad & tracker blocking driven by the standard Adblock Plus
/// filter lists: EasyList (ads) + EasyPrivacy (trackers) — the same lists
/// Brave Shields, uBlock Origin and AdBlock Plus ship by default.
///
/// The lists are bundled in `assets/filters/` so blocking works offline from
/// the first launch, then refreshed from easylist.to every [_maxAge] (the
/// lists' own "Expires: 4 days") and cached in the app support directory.
///
/// Supported syntax (everything else is skipped, never misapplied):
/// - network host rules `||host^` / `||host^$third-party,script,...`
///   → the request is dropped in `shouldInterceptRequest`
/// - exceptions `@@||host^`, incl. `$document`, `$elemhide`, `$generichide`
/// - generic cosmetic `##selector` and site cosmetic `a.com,b.org##selector`
/// - cosmetic exceptions `a.com#@#selector`
class FilterListService {
  FilterListService._();

  static final FilterListService instance = FilterListService._();

  static const Map<String, String> _lists = {
    'easylist.txt': 'https://easylist.to/easylist/easylist.txt',
    'easyprivacy.txt': 'https://easylist.to/easylist/easyprivacy.txt',
  };

  static const Duration _maxAge = Duration(days: 4);

  /// Hosts whose generic cosmetic hiding stays off on top of the lists' own
  /// `$generichide` exceptions. YouTube already has dedicated ad handling
  /// (ContentBlockerJS) and its SPA layout must not be touched by generic
  /// selectors written for desktop sites.
  static const Set<String> _builtInGenericHide = {'youtube.com'};

  /// Hosts a site needs for playback that the lists flag as third-party.
  static const Map<String, Set<String>> _siteAllowedHosts = {
    'dailymotion.com': {'dmxleo.com', 'dmcdn.net'},
  };

  _FilterRules? _rules;
  Future<void>? _initFuture;

  /// Fires once the rules are parsed (and again after a list refresh), so
  /// live webviews can pick up the cosmetic stylesheet.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  bool get isReady => _rules != null;

  /// Loads the cached (or bundled) lists, then refreshes stale ones in the
  /// background. Safe to call more than once.
  Future<void> init() => _initFuture ??= _init();

  Future<void> _init() async {
    try {
      await _load();
    } catch (e) {
      debugPrint('[MrPlay] filter lists load failed: $e');
    }
    _refreshIfStale();
  }

  Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/filters');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _load() async {
    final dir = await _cacheDir();
    final texts = <String>[];
    for (final name in _lists.keys) {
      final cached = File('${dir.path}/$name');
      if (await cached.exists()) {
        texts.add(await cached.readAsString());
      } else {
        texts.add(await rootBundle.loadString('assets/filters/$name'));
      }
    }
    final rules = await Isolate.run(() => _FilterRules.parse(texts));
    _rules = rules;
    revision.value++;
    debugPrint('[MrPlay] filter lists ready: ${rules.blockedHosts.length} '
        'hosts, ${rules.genericSelectors.length} generic selectors');
  }

  @visibleForTesting
  Future<void> loadFromTexts(List<String> texts) async {
    _rules = await Isolate.run(() => _FilterRules.parse(texts));
    revision.value++;
  }

  Future<void> _refreshIfStale() async {
    try {
      final dir = await _cacheDir();
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
        responseType: ResponseType.plain,
      ));
      var updated = false;
      for (final entry in _lists.entries) {
        final file = File('${dir.path}/${entry.key}');
        if (await file.exists() &&
            DateTime.now().difference(await file.lastModified()) < _maxAge) {
          continue;
        }
        final res = await dio.get<String>(entry.value);
        final body = res.data ?? '';
        // Only accept a real filter list, never a captive-portal page.
        if (!body.startsWith('[Adblock Plus') || body.length < 100000) {
          continue;
        }
        await file.writeAsString(body, flush: true);
        updated = true;
      }
      if (updated) await _load();
    } catch (e) {
      debugPrint('[MrPlay] filter lists refresh failed: $e');
    }
  }

  /// Whether a sub-resource request to [host] should be dropped, given the
  /// page ([pageHost]) that issued it. First-party requests are never
  /// blocked, so a site can't be broken by blocking its own servers.
  bool shouldBlock(String host, String? pageHost) {
    final rules = _rules;
    if (rules == null) return false;
    host = host.toLowerCase();
    if (pageHost != null && pageHost.isNotEmpty) {
      pageHost = pageHost.toLowerCase();
      if (_sameSite(host, pageHost)) return false;
      if (_matches(rules.documentAllowHosts, pageHost)) return false;
      for (final site in _siteAllowedHosts.entries) {
        if (_under(pageHost, site.key) &&
            site.value.any((h) => _under(host, h))) {
          return false;
        }
      }
    }
    if (_matches(rules.allowedHosts, host)) return false;
    return _matches(rules.blockedHosts, host);
  }

  /// Document-start script that injects the generic cosmetic stylesheet
  /// (one rule per selector, so a selector the WebView can't parse only drops
  /// itself). It skips hosts with a `$generichide`/`$elemhide` exception and
  /// leaves out selectors excepted for the current host. Null until ready.
  String? genericCosmeticScript() {
    final rules = _rules;
    if (rules == null) return null;
    return rules.genericScript ??= _buildGenericScript(rules);
  }

  String _buildGenericScript(_FilterRules rules) {
    final skip = <String>{
      ...rules.genericHideHosts,
      ...rules.elemHideHosts,
      ...rules.documentAllowHosts,
      ..._builtInGenericHide,
    }.toList();
    return '''
(function() {
  try {
    if (window.__mrplayCosmetic) return;
    window.__mrplayCosmetic = true;
    var h = location.hostname.toLowerCase();
    function under(d) { return h === d || h.endsWith('.' + d); }
    var skip = ${jsonEncode(skip)};
    for (var i = 0; i < skip.length; i++) { if (under(skip[i])) return; }
    var exc = ${jsonEncode(rules.genericExceptions)};
    var ex = {};
    for (var d in exc) {
      if (under(d)) { for (var j = 0; j < exc[d].length; j++) ex[exc[d][j]] = 1; }
    }
    var sels = ${jsonEncode(rules.genericSelectors)};
    var css = [];
    for (var k = 0; k < sels.length; k++) {
      if (!ex[sels[k]]) css.push(sels[k] + '{display:none!important}');
    }
    var add = function() {
      if (document.getElementById('mrplay-cosmetic')) return;
      var s = document.createElement('style');
      s.id = 'mrplay-cosmetic';
      s.textContent = css.join('\\n');
      (document.head || document.documentElement).appendChild(s);
    };
    if (document.documentElement) add();
    else document.addEventListener('DOMContentLoaded', add);
  } catch (e) {}
})();
''';
  }

  /// Script that applies the site-specific cosmetic rules for [url]'s host
  /// (replacing any previous ones). Null when nothing applies.
  String? siteCosmeticScript(String? url) {
    final rules = _rules;
    if (rules == null || url == null) return null;
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return null;
    if (_matches(rules.elemHideHosts, host) ||
        _matches(rules.documentAllowHosts, host)) {
      return null;
    }
    final selectors = <String>{};
    final excepted = <String>{};
    for (final d in _suffixes(host)) {
      selectors.addAll(rules.siteSelectors[d] ?? const []);
      excepted.addAll(rules.siteExceptions[d] ?? const []);
    }
    selectors.removeAll(excepted);
    if (selectors.isEmpty) return null;
    final css =
        selectors.map((s) => '$s{display:none!important}').join('\n');
    return '''
(function() {
  try {
    var s = document.getElementById('mrplay-cosmetic-site');
    if (!s) {
      s = document.createElement('style');
      s.id = 'mrplay-cosmetic-site';
      (document.head || document.documentElement).appendChild(s);
    }
    s.textContent = ${jsonEncode(css)};
  } catch (e) {}
})();
''';
  }

  /// `host` itself, then each parent domain down to two labels.
  static Iterable<String> _suffixes(String host) sync* {
    var h = host;
    while (true) {
      yield h;
      final dot = h.indexOf('.');
      if (dot < 0 || h.indexOf('.', dot + 1) < 0) return;
      h = h.substring(dot + 1);
    }
  }

  static bool _matches(Set<String> set, String host) {
    for (final d in _suffixes(host)) {
      if (set.contains(d)) return true;
    }
    return false;
  }

  static bool _under(String host, String domain) =>
      host == domain || host.endsWith('.$domain');

  static const Set<String> _secondLevel = {
    'co', 'com', 'net', 'org', 'gov', 'ac', 'edu', 'ne', 'or', 'go',
  };

  /// Approximate registrable domain (eTLD+1), handling `x.co.uk`-style TLDs.
  static String _site(String host) {
    final parts = host.split('.');
    if (parts.length <= 2) return host;
    final n = parts.length;
    final take = parts[n - 1].length == 2 && _secondLevel.contains(parts[n - 2])
        ? 3
        : 2;
    return parts.sublist(n - take).join('.');
  }

  static bool _sameSite(String a, String b) => _site(a) == _site(b);
}

class _FilterRules {
  _FilterRules();

  final Set<String> blockedHosts = {};
  final Set<String> allowedHosts = {};
  final Set<String> documentAllowHosts = {};
  final Set<String> elemHideHosts = {};
  final Set<String> genericHideHosts = {};
  final List<String> genericSelectors = [];
  final Map<String, List<String>> genericExceptions = {};
  final Map<String, List<String>> siteSelectors = {};
  final Map<String, List<String>> siteExceptions = {};
  String? genericScript;

  static final RegExp _hostRule =
      RegExp(r'^(@@)?\|\|([a-z0-9.\-]+)\^(?:\$(.*))?$');

  /// Block-rule options we can honor at the host level. Anything else
  /// (domain=, popup, document, negated types, redirect, ...) narrows or
  /// changes the rule, so it is skipped rather than over-applied.
  static const Set<String> _okBlockOptions = {
    'third-party', '3p', 'script', 'image', 'stylesheet', 'subdocument',
    'xmlhttprequest', 'media', 'object', 'ping', 'other', 'font',
    'websocket', 'important', 'all',
  };

  /// Procedural / extended selectors a plain stylesheet can't express.
  static final RegExp _unsupportedSelector = RegExp(
      r':-abp-|:has-text\(|:contains\(|:xpath\(|:matches-|:upward\(|'
      r':remove\(|:style\(|:min-text-length|:watch-attr|[{}]');

  static _FilterRules parse(List<String> texts) {
    final r = _FilterRules();
    final genericSeen = <String>{};
    for (final text in texts) {
      for (var line in const LineSplitter().convert(text)) {
        line = line.trim();
        if (line.isEmpty || line.startsWith('!') || line.startsWith('[')) {
          continue;
        }
        if (line.contains('##') || line.contains('#@#')) {
          r._parseCosmetic(line, genericSeen);
        } else if (line.startsWith('||') || line.startsWith('@@||')) {
          r._parseNetwork(line.toLowerCase());
        }
      }
    }
    return r;
  }

  void _parseNetwork(String line) {
    final m = _hostRule.firstMatch(line);
    if (m == null) return;
    final exception = m.group(1) != null;
    final host = m.group(2)!;
    if (host.startsWith('.') || !host.contains('.')) return;
    final options = (m.group(3) ?? '')
        .split(',')
        .map((o) => o.trim())
        .where((o) => o.isNotEmpty)
        .toList();
    if (exception) {
      final names = options.map((o) => o.split('=').first).toSet();
      if (names.contains('document')) {
        documentAllowHosts.add(host);
      } else if (names.contains('elemhide') || names.contains('ehide')) {
        elemHideHosts.add(host);
      } else if (names.contains('generichide') || names.contains('ghide')) {
        genericHideHosts.add(host);
      } else {
        allowedHosts.add(host);
      }
      return;
    }
    if (options.every(_okBlockOptions.contains)) blockedHosts.add(host);
  }

  void _parseCosmetic(String line, Set<String> genericSeen) {
    final isException = line.contains('#@#');
    final sep = isException ? '#@#' : '##';
    final idx = line.indexOf(sep);
    final domainsPart = line.substring(0, idx).toLowerCase();
    final selector = line.substring(idx + sep.length).trim();
    if (selector.isEmpty || _unsupportedSelector.hasMatch(selector)) return;
    final include = <String>[];
    final exclude = <String>[];
    for (final d in domainsPart.split(',')) {
      final t = d.trim();
      if (t.isEmpty) continue;
      // Entity (`example.*`) and regex domains aren't supported.
      if (t.contains('*') || t.contains('/')) return;
      if (t.startsWith('~')) {
        exclude.add(t.substring(1));
      } else {
        include.add(t);
      }
    }
    if (isException) {
      if (include.isEmpty) {
        // Global exception: drop the generic selector everywhere.
        genericSelectors.remove(selector);
        genericSeen.remove(selector);
        return;
      }
      for (final d in include) {
        (genericExceptions[d] ??= []).add(selector);
        (siteExceptions[d] ??= []).add(selector);
      }
      return;
    }
    if (include.isEmpty) {
      // Generic (optionally `~a.com##sel`: generic except on those domains).
      if (genericSeen.add(selector)) genericSelectors.add(selector);
      for (final d in exclude) {
        (genericExceptions[d] ??= []).add(selector);
      }
      return;
    }
    for (final d in include) {
      (siteSelectors[d] ??= []).add(selector);
    }
  }
}
