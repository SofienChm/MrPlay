import 'package:flutter/scheduler.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'; // TEMP-TV-DEBUG
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Android TV / Google TV support. Everything TV-specific is gated on
/// [TvMode.isTv], which is always false on phones and tablets, so the phone
/// app keeps running exactly the same code paths as before.
class TvMode {
  TvMode._();

  static bool _isTv = false;
  static bool get isTv => _isTv;

  /// Asks MainActivity once at startup; any failure keeps phone behaviour.
  static Future<void> init() async {
    try {
      _isTv = await const MethodChannel('com.mrplay/app')
              .invokeMethod<bool>('isTv')
              .timeout(const Duration(seconds: 2)) ??
          false;
    } catch (_) {
      _isTv = false;
    }
    if (_isTv) InAppWebViewController.setWebContentsDebuggingEnabled(true); // TEMP-TV-DEBUG
  }
}

/// Makes a tap-only widget (GestureDetector cards) reachable with the remote's
/// arrows and pressable with OK. Returns [child] untouched when not on a TV.
class TvFocusable extends StatelessWidget {
  final Widget child;
  final VoidCallback? onSelect;
  final bool autofocus;

  const TvFocusable({
    super.key,
    required this.child,
    required this.onSelect,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final onSelect = this.onSelect;
    if (!TvMode.isTv || onSelect == null) return child;
    return FocusableActionDetector(
      autofocus: autofocus,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          onSelect();
          return null;
        }),
      },
      child: child,
    );
  }
}

/// TV only: draws a clear outline around whatever the remote has selected, for
/// every focusable widget in the app (buttons, cards, list rows, text fields),
/// without having to restyle each one.
class TvFocusRing extends StatefulWidget {
  final Widget child;

  const TvFocusRing({super.key, required this.child});

  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  DateTime _trackUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Rect? _rect;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    FocusManager.instance.addListener(_track);
    _track();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_track);
    _ticker.dispose();
    super.dispose();
  }

  /// Follows the focused widget for a moment, so the outline stays on it while
  /// lists scroll it into view or pages animate in.
  void _track() {
    if (!mounted) return;
    _trackUntil = DateTime.now().add(const Duration(milliseconds: 700));
    if (!_ticker.isActive) _ticker.start();
  }

  void _onTick(Duration _) {
    _update();
    if (DateTime.now().isAfter(_trackUntil)) _ticker.stop();
  }

  void _update() {
    Rect? rect;
    final node = FocusManager.instance.primaryFocus;
    if (node != null && node is! FocusScopeNode && node.context != null) {
      try {
        final r = node.rect;
        final screen = MediaQuery.sizeOf(context);
        // Skip whole-screen nodes (the web page itself, route scopes).
        if (r.width * r.height < screen.width * screen.height * 0.6 &&
            r.width > 0 &&
            r.height > 0) {
          rect = r;
        }
      } catch (_) {}
    }
    if (rect != _rect) setState(() => _rect = rect);
  }

  @override
  Widget build(BuildContext context) {
    final rect = _rect;
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        _track();
        return false;
      },
      child: Stack(
        textDirection: TextDirection.ltr,
        children: [
          widget.child,
          if (rect != null)
            Positioned.fromRect(
              rect: rect.inflate(4),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: const Color(0xFFFFFFFF), width: 3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
