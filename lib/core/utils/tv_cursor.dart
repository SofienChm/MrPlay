import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../presentation/widgets/persistent_webview.dart';
import 'tv_mode.dart';

/// Android TV only: an on-screen pointer for the web pages (YouTube, Kick,
/// DailyMotion, ...), which have no remote-control navigation of their own.
///
/// The remote's arrows move the pointer, OK taps where it points (a real touch,
/// so it works on the web page and on MrPlay's own floating buttons alike) and
/// pushing against the top/bottom edge scrolls the page. It is only active
/// while [active] is true and no other page or dialog is open over the home
/// screen; otherwise the remote keeps its normal button-to-button navigation.
///
/// Never built on phones (see app.dart), so touch behaviour is untouched.
class TvCursorLayer extends StatefulWidget {
  final ValueListenable<bool> active;

  /// The web layer, asked whether a video is in fullscreen: there the remote
  /// works like a TV player (OK = play/pause, left/right = -/+10 s).
  final GlobalKey<PersistentWebViewState> webViewKey;

  /// The app's normal Back handling (same as a phone's back gesture).
  final VoidCallback onBack;

  const TvCursorLayer({
    super.key,
    required this.active,
    required this.webViewKey,
    required this.onBack,
  });

  @override
  State<TvCursorLayer> createState() => _TvCursorLayerState();
}

class _TvCursorLayerState extends State<TvCursorLayer> {
  /// MainActivity hands the remote's arrow / OK keys to this channel while
  /// pointer mode is on, whichever view (Flutter or the web page) has focus.
  /// The on-screen keyboard still gets them first while it is open.
  static const MethodChannel _channel = MethodChannel('com.mrplay/tv');

  Offset? _pos;
  Timer? _hideTimer;
  bool _visible = true;
  bool _modeOn = false;

  /// Synthetic touch pointers use their own id range so they never collide
  /// with real input.
  static int _nextPointer = 900000;

  static const double _edge = 36;

  // android.view.KeyEvent key codes.
  static const int _up = 19, _down = 20, _left = 21, _right = 22;
  static const int _center = 23, _enter = 66, _numpadEnter = 160;
  static const int _buttonA = 96, _pageUp = 92, _pageDown = 93;
  static const int _channelUp = 166, _channelDown = 167;
  static const int _back = 4;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onNativeCall);
    widget.active.addListener(_onActiveChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also re-evaluated when a page / dialog opens over (or closes from) the
    // home screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMode());
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActiveChanged);
    _channel.setMethodCallHandler(null);
    _hideTimer?.cancel();
    if (_modeOn) _channel.invokeMethod('setCursorMode', false);
    super.dispose();
  }

  bool get _routeOnTop => ModalRoute.of(context)?.isCurrent ?? true;

  bool get _isActive => mounted && widget.active.value && _routeOnTop;

  void _onActiveChanged() {
    if (!mounted) return;
    setState(() {});
    _syncMode();
  }

  void _syncMode() {
    if (!mounted) return;
    final on = _isActive;
    debugPrint('[tvCursor] sync on=$on layer=${widget.active.value} top=$_routeOnTop');
    if (on == _modeOn) return;
    _modeOn = on;
    _channel.invokeMethod('setCursorMode', on).catchError((_) => null);
    if (on) _poke();
  }

  /// Shows the pointer and hides it again after a few idle seconds, so it
  /// doesn't sit over the video while watching.
  void _poke() {
    _hideTimer?.cancel();
    if (!_visible) setState(() => _visible = true);
    _hideTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  Future<void> _onNativeCall(MethodCall call) async {
    if (call.method != 'key' || call.arguments is! Map) return;
    final args = call.arguments as Map;
    final code = args['code'] as int? ?? 0;
    final down = args['down'] == true;
    final repeat = args['repeat'] as int? ?? 0;
    debugPrint('[tvCursor] key $code down=$down active=$_isActive');
    if (!down || !_isActive) return;
    final web = widget.webViewKey.currentState;
    if (web != null && await web.tvIsFullscreen()) {
      _onFullscreenKey(web, code, repeat);
      return;
    }
    if (code == _back) {
      if (repeat == 0) widget.onBack();
      return;
    }
    if (mounted) _onKeyDown(code, repeat);
  }

  void _onFullscreenKey(PersistentWebViewState web, int code, int repeat) {
    if (code == _back) {
      if (repeat == 0) web.controlVideo('exitFullscreen');
    } else if (code == _center ||
        code == _enter ||
        code == _numpadEnter ||
        code == _buttonA) {
      if (repeat == 0) web.tvTogglePlay();
    } else if (code == _left) {
      web.tvSeekBy(-10);
    } else if (code == _right) {
      web.tvSeekBy(10);
    }
  }

  void _onKeyDown(int code, int repeat) {
    final size = MediaQuery.sizeOf(context);
    var pos = _pos ?? Offset(size.width / 2, size.height / 2);

    if (code == _center ||
        code == _enter ||
        code == _numpadEnter ||
        code == _buttonA) {
      if (repeat == 0) _tap(pos);
      _poke();
      return;
    }
    if (code == _pageDown || code == _channelDown) {
      _scroll(pos, -size.height * 0.6);
      return;
    }
    if (code == _pageUp || code == _channelUp) {
      _scroll(pos, size.height * 0.6);
      return;
    }

    double dx = 0, dy = 0;
    if (code == _left) dx = -1;
    if (code == _right) dx = 1;
    if (code == _up) dy = -1;
    if (code == _down) dy = 1;
    if (dx == 0 && dy == 0) return;

    // Holding an arrow speeds the pointer up.
    final step = (18.0 + repeat * 5).clamp(18.0, 50.0);

    // Pushing against the top/bottom edge scrolls the page instead.
    if (dy < 0 && pos.dy <= _edge) {
      if (repeat % 3 == 0) _scroll(pos, size.height * 0.35);
    } else if (dy > 0 && pos.dy >= size.height - _edge) {
      if (repeat % 3 == 0) _scroll(pos, -size.height * 0.35);
    } else {
      pos = Offset(
        (pos.dx + dx * step).clamp(4, size.width - 4),
        (pos.dy + dy * step).clamp(4, size.height - 4),
      );
    }
    setState(() => _pos = pos);
    _poke();
  }

  Offset _global(Offset local) {
    final box = context.findRenderObject() as RenderBox?;
    return box == null ? local : box.localToGlobal(local);
  }

  /// A real touch tap (down + up) at [local].
  void _tap(Offset local) {
    final at = _global(local);
    final pointer = _nextPointer++;
    final binding = GestureBinding.instance;
    final t = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
    binding.handlePointerEvent(PointerDownEvent(
      pointer: pointer,
      position: at,
      kind: PointerDeviceKind.touch,
      timeStamp: t,
    ));
    binding.handlePointerEvent(PointerUpEvent(
      pointer: pointer,
      position: at,
      kind: PointerDeviceKind.touch,
      timeStamp: t + const Duration(milliseconds: 60),
    ));
  }

  /// A touch swipe of [distance] (positive = finger moves down = page scrolls
  /// up) starting near the pointer, spread over a few frames so the page sees
  /// a normal drag.
  Future<void> _scroll(Offset local, double distance) async {
    final size = MediaQuery.sizeOf(context);
    final start = _global(Offset(
      local.dx,
      distance > 0 ? size.height * 0.3 : size.height * 0.7,
    ));
    final pointer = _nextPointer++;
    final binding = GestureBinding.instance;
    var t = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
    const steps = 8;
    var at = start;
    binding.handlePointerEvent(PointerDownEvent(
      pointer: pointer,
      position: at,
      kind: PointerDeviceKind.touch,
      timeStamp: t,
    ));
    for (var i = 0; i < steps; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      final delta = Offset(0, distance / steps);
      at += delta;
      t += const Duration(milliseconds: 16);
      binding.handlePointerEvent(PointerMoveEvent(
        pointer: pointer,
        position: at,
        delta: delta,
        kind: PointerDeviceKind.touch,
        timeStamp: t,
      ));
    }
    t += const Duration(milliseconds: 16);
    binding.handlePointerEvent(PointerUpEvent(
      pointer: pointer,
      position: at,
      kind: PointerDeviceKind.touch,
      timeStamp: t,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pos = _pos ?? Offset(size.width / 2, size.height / 2);
    final show = _isActive && _visible;
    return IgnorePointer(
      child: Stack(
        children: [
          if (show)
            Positioned(
              left: pos.dx,
              top: pos.dy,
              child: const CustomPaint(
                size: Size(22, 30),
                painter: _PointerPainter(),
              ),
            ),
        ],
      ),
    );
  }
}

/// TV only: keeps the remote's button-to-button navigation out of [child]
/// while [excluded] is true (the home screen hidden behind an open web page).
class TvExcludeFocus extends StatelessWidget {
  final ValueListenable<bool> excluded;
  final Widget child;

  const TvExcludeFocus({super.key, required this.excluded, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!TvMode.isTv) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: excluded,
      builder: (context, value, child) =>
          ExcludeFocus(excluding: value, child: child!),
      child: child,
    );
  }
}

/// Classic arrow pointer with its tip at the top-left corner (the tap point).
class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(0, size.height * 0.8)
      ..lineTo(size.width * 0.28, size.height * 0.6)
      ..lineTo(size.width * 0.5, size.height)
      ..lineTo(size.width * 0.66, size.height * 0.93)
      ..lineTo(size.width * 0.45, size.height * 0.55)
      ..lineTo(size.width * 0.8, size.height * 0.55)
      ..close();
    canvas.drawShadow(path, Colors.black, 3, false);
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_PointerPainter oldDelegate) => false;
}
