import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Floating Native Advanced ad shown over the webview (browse page and the
/// expanded video tab), in the old floating banner's spot. Uses the hub's
/// `mrplayNative` layout; each placement (feed, video tab) passes its own
/// Remote Config unit and switch ([unitNotifier] / [enabledNotifier]) like the
/// iOS per-placement units. The user can close it;
/// it comes back after 5 minutes or on a new video tab ([showToken] changes),
/// with a fresh ad at most once a minute. The close button takes the top-right
/// corner (AdChoices is top-left).
class FloatingNativeAdSlot extends StatefulWidget {
  final ValueNotifier<String> unitNotifier;
  final ValueNotifier<bool> enabledNotifier;
  final bool isVisible;
  final Object? showToken;

  const FloatingNativeAdSlot({
    super.key,
    required this.unitNotifier,
    required this.enabledNotifier,
    required this.isVisible,
    this.showToken,
  });

  @override
  State<FloatingNativeAdSlot> createState() => _FloatingNativeAdSlotState();
}

class _FloatingNativeAdSlotState extends State<FloatingNativeAdSlot>
    with WidgetsBindingObserver {
  static const Duration _initialRetryDelay = Duration(seconds: 30);
  static const Duration _maxRetryDelay = Duration(minutes: 5);
  static const Duration _minRefreshInterval = Duration(seconds: 60);
  static const double _adHeight = 112;
  static const double _maxAdWidth = 320;
  // Left gutter + the video tab's right-hand button column (16 + 40 + gap).
  static const double _reservedWidth = 16 + 64 + _closeOverhang;
  static const double _closeSize = 36;
  static const double _closeOverhang = 12;

  NativeAd? _nativeAd;
  NativeAd? _loadingAd;
  DateTime? _loadedAt;
  bool _isDismissed = false;
  bool _isAppBackgrounded = false;
  int _retryCount = 0;
  Timer? _retryTimer;
  // A closed ad comes back after [_dismissDuration].
  Timer? _dismissTimer;
  static const Duration _dismissDuration = Duration(minutes: 5);

  ValueNotifier<String> get _unit => widget.unitNotifier;
  ValueNotifier<bool> get _enabled => widget.enabledNotifier;

  bool get _isActive =>
      widget.isVisible &&
      !_isDismissed &&
      !_isAppBackgrounded &&
      _enabled.value &&
      _unit.value.isNotEmpty;

  bool get _isStale =>
      _loadedAt == null ||
      DateTime.now().difference(_loadedAt!) >= _minRefreshInterval;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unit.addListener(_onConfigChanged);
    _enabled.addListener(_onConfigChanged);
    _loadAd();
  }

  @override
  void didUpdateWidget(FloatingNativeAdSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showToken != null && widget.showToken != oldWidget.showToken) {
      // A new video tab: show the ad again even if it was closed.
      _isDismissed = false;
      _dismissTimer?.cancel();
    }
    if (_isActive) {
      _loadIfNeeded();
    } else {
      _retryTimer?.cancel();
    }
  }

  /// Remote Config delivered a new unit id or flipped the switch: drop the
  /// current ad and reload (or just hide when disabled).
  void _onConfigChanged() {
    if (!mounted) return;
    _retryTimer?.cancel();
    _loadingAd?.dispose();
    _loadingAd = null;
    final old = _nativeAd;
    setState(() {
      _nativeAd = null;
      _loadedAt = null;
    });
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _retryCount = 0;
    _loadAd();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bg = state == AppLifecycleState.paused;
    if (bg == _isAppBackgrounded) return;
    setState(() => _isAppBackgrounded = bg);
    if (bg) {
      _retryTimer?.cancel();
    } else {
      _loadIfNeeded();
    }
  }

  void _loadIfNeeded() {
    if (!_isActive || _loadingAd != null) return;
    if (_nativeAd == null) _retryCount = 0;
    if (_nativeAd == null || _isStale) _loadAd();
  }

  void _loadAd() {
    if (!_isActive || _loadingAd != null) return;
    final unitId = _unit.value;
    _loadingAd = NativeAd(
      adUnitId: unitId,
      request: const AdRequest(),
      factoryId: 'mrplayNativeSmall',
      // AdChoices goes top-left so the close button can take the top-right.
      nativeAdOptions: NativeAdOptions(
        adChoicesPlacement: AdChoicesPlacement.topLeftCorner,
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (!mounted || !identical(_loadingAd, ad)) {
            ad.dispose();
            return;
          }
          final old = _nativeAd;
          _loadingAd = null;
          _retryCount = 0;
          _loadedAt = DateTime.now();
          setState(() => _nativeAd = ad as NativeAd);
          if (old != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
          }
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          debugPrint('MrPlay floating native failed to load ($unitId): '
              'code=${error.code} message=${error.message}');
          if (identical(_loadingAd, ad)) _loadingAd = null;
          if (!mounted) return;
          // A refresh failed: keep showing the current ad.
          if (_nativeAd != null || !_isActive) return;
          _retryTimer?.cancel();
          final delay = _initialRetryDelay * (1 << _retryCount.clamp(0, 4));
          _retryCount++;
          _retryTimer = Timer(
            delay > _maxRetryDelay ? _maxRetryDelay : delay,
            () {
              if (mounted) _loadAd();
            },
          );
        },
      ),
    )..load();
  }

  void _handleDismiss() {
    _retryTimer?.cancel();
    setState(() => _isDismissed = true);
    _dismissTimer?.cancel();
    _dismissTimer = Timer(_dismissDuration, () {
      if (!mounted) return;
      setState(() => _isDismissed = false);
      _loadIfNeeded();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unit.removeListener(_onConfigChanged);
    _enabled.removeListener(_onConfigChanged);
    _retryTimer?.cancel();
    _dismissTimer?.cancel();
    _loadingAd?.dispose();
    _nativeAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _nativeAd;
    if (ad == null || !_isActive) return const SizedBox.shrink();
    final screenWidth = MediaQuery.of(context).size.width;
    final width = (screenWidth - _reservedWidth).clamp(0.0, _maxAdWidth);
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Align(
        alignment: Alignment.centerLeft,
        // The close button sits on the ad's top-right corner, half outside it,
        // so it stays clear of the headline (AdChoices is top-left).
        child: SizedBox(
          width: width + _closeOverhang,
          height: _adHeight + _closeOverhang,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: _adHeight,
                    width: width,
                    child: AdWidget(key: ValueKey(ad.hashCode), ad: ad),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: GestureDetector(
                  onTap: _handleDismiss,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: _closeSize,
                    height: _closeSize,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2D2D2D),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 1,
                      ),
                    ),
                    child: const Icon(
                      Icons.close,
                      size: 22,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
