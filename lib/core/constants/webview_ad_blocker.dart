import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../services/filter_list_service.dart';

/// Network-level ad blocking for the two WebViews.
///
/// This runs through Android's `shouldInterceptRequest`, i.e. the same layer
/// Brave's Shields operates at: the request is dropped before its bytes are
/// downloaded. Blocked requests get a 204 No Content response, so ad media
/// (video/audio/scripts/iframes) never reaches the page.
///
/// Rules come from the EasyList + EasyPrivacy filter lists
/// ([FilterListService]) and apply to every site. [_blockedHosts] is a small
/// built-in list that also covers the moments before the lists are parsed.
class WebViewAdBlocker {
  static final RegExp _blockedHosts = RegExp(
    r'(doubleclick\.net|'
    r'googlesyndication\.com|'
    r'googleadservices\.com|'
    r'adservice\.google|'
    r'amazon-adsystem\.com|'
    r'adnxs\.com|'
    r'adform\.net|'
    r'taboola\.com|'
    r'outbrain\.com|'
    r'pubmatic\.com|'
    r'criteo\.com|'
    r'rubiconproject\.com|'
    r'adsrvr\.org|'
    r'tremorhub\.com|'
    r'springserve\.com)',
    caseSensitive: false,
  );

  /// Returns a blank 204 response for ad/tracker requests, otherwise null
  /// (meaning: let the request through untouched). [pageUrl] is the page the
  /// WebView is showing, used to never block a site's own (first-party)
  /// requests.
  static WebResourceResponse? intercept(
    WebResourceRequest? request, {
    String? pageUrl,
  }) {
    final req = request;
    if (req == null || req.isForMainFrame == true) return null;
    final url = req.url;
    final scheme = url.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    final host = url.host;
    if (host.isEmpty) return null;
    final pageHost = pageUrl == null ? null : Uri.tryParse(pageUrl)?.host;
    if (!_blockedHosts.hasMatch(host) &&
        !FilterListService.instance.shouldBlock(host, pageHost)) {
      return null;
    }
    return WebResourceResponse(
      contentType: 'text/plain',
      contentEncoding: 'utf-8',
      statusCode: 204,
      reasonPhrase: 'NO CONTENT',
      data: Uint8List(0),
    );
  }
}
