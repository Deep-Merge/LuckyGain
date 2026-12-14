import 'package:flutter/material.dart';

const lgMove = Duration(milliseconds: 220);
const lgSettle = Duration(milliseconds: 180);
const lgTab = Duration(milliseconds: 180);

const _ease = Cubic(0.16, 1, 0.3, 1);
const _easeBack = Cubic(0.4, 0, 0.2, 1);

/// Quiet fade and a short slide for every pushed screen.
class LgPageTransitionsBuilder extends PageTransitionsBuilder {
  const LgPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enter = CurvedAnimation(
      parent: animation,
      curve: _ease,
      reverseCurve: _easeBack,
    );
    final leave = CurvedAnimation(
      parent: secondaryAnimation,
      curve: _ease,
      reverseCurve: _easeBack,
    );
    return FadeTransition(
      opacity: Tween<double>(begin: 1, end: 0.92).animate(leave),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.03, 0),
        ).animate(leave),
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.72, end: 1).animate(enter),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.035, 0),
              end: Offset.zero,
            ).animate(enter),
            child: child,
          ),
        ),
      ),
    );
  }
}

class LgPageRoute<T> extends MaterialPageRoute<T> {
  LgPageRoute({required super.builder});

  @override
  Duration get transitionDuration => lgMove;

  @override
  Duration get reverseTransitionDuration => lgSettle;
}

/// Keeps every tab alive, slides to the chosen one, and follows a sideways drag.
class LgTabStage extends StatefulWidget {
  const LgTabStage({
    super.key,
    required this.index,
    required this.onIndexChanged,
    required this.onVisual,
    required this.children,
  });

  final int index;
  final ValueChanged<int> onIndexChanged;
  final ValueChanged<double> onVisual;
  final List<Widget> children;

  @override
  State<LgTabStage> createState() => _LgTabStageState();
}

class _LgTabStageState extends State<LgTabStage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion;
  late final AnimationController _spring;

  var _settled = 0;
  int? _incoming;
  var _drag = 0.0;
  var _springFrom = 0.0;
  var _soft = false;
  var _width = 1.0;
  var _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _settled = widget.index;
    WidgetsBinding.instance.addObserver(this);
    _motion = AnimationController(vsync: this, duration: lgTab)
      ..addListener(_onMotion)
      ..addStatusListener(_onMotionStatus);
    _spring = AnimationController(vsync: this, duration: lgTab)
      ..addListener(_onSpring);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(LgTabStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index && widget.index != _incoming) {
      _drag = 0;
      _spring.stop();
      final next = widget.index;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _animateTo(next);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    _spring.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _releaseMotion();
    }
  }

  void _releaseMotion() {
    if (!mounted) return;
    if (_drag == 0 && _incoming == null) return;
    _spring.stop();
    _motion.stop();
    _motion.value = 0;
    setState(() {
      _drag = 0;
      _incoming = null;
      _soft = false;
    });
    widget.onVisual(_settled.toDouble());
  }

  void _onMotion() {
    final incoming = _incoming;
    if (incoming == null || !mounted) return;
    setState(() {});
    widget.onVisual(_settled + (incoming - _settled) * _motion.value);
  }

  void _onMotionStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _incoming == null || !mounted) {
      return;
    }
    final dest = _incoming!;
    setState(() {
      _settled = dest;
      _incoming = null;
      _soft = false;
    });
    widget.onVisual(dest.toDouble());
  }

  void _onSpring() {
    final t = _ease.transform(_spring.value);
    setState(() => _drag = _springFrom * (1 - t));
    widget.onVisual(_settled - _drag / _width);
  }

  void _animateTo(int next) {
    if (next == _incoming) return;
    if (_incoming != null) {
      _motion.stop();
      _settled = _motion.value >= 0.5 ? _incoming! : _settled;
      _incoming = null;
      _motion.value = 0;
    }
    if (next == _settled || next < 0 || next >= widget.children.length) {
      widget.onVisual(_settled.toDouble());
      return;
    }
    if (_reduceMotion) {
      setState(() => _settled = next);
      widget.onVisual(next.toDouble());
      return;
    }
    _motion.duration = lgTab;
    setState(() {
      _soft = true;
      _incoming = next;
    });
    _motion.forward(from: 0);
  }

  void _onDrag(double delta) {
    if (_incoming != null) return;
    _spring.stop();
    var next = _drag + delta;
    final atStart = _settled == 0 && next > 0;
    final atEnd = _settled == widget.children.length - 1 && next < 0;
    if (atStart || atEnd) next = _drag + delta * 0.55;
    setState(() => _drag = next);
    widget.onVisual(_settled - _drag / _width);
  }

  void _endDrag(double velocity) {
    if (_incoming != null) return;
    final progress = -_drag / _width;
    final flickNext = velocity < -420;
    final flickPrev = velocity > 420;
    final goNext =
        _settled < widget.children.length - 1 &&
        (flickNext || (progress > 0.16 && !flickPrev));
    final goPrev =
        _settled > 0 && (flickPrev || (progress < -0.16 && !flickNext));
    if (goNext || goPrev) {
      final dest = goNext ? _settled + 1 : _settled - 1;
      final traveled = (goNext ? progress : -progress).clamp(0.0, 1.0);
      _soft = false;
      setState(() {
        _drag = 0;
        _incoming = dest;
      });
      widget.onIndexChanged(dest);
      final remain = (1 - traveled).clamp(0.05, 1.0);
      _motion.value = traveled;
      _motion.animateTo(
        1,
        duration: Duration(
          milliseconds: (160 * remain).round().clamp(90, 160),
        ),
        curve: _ease,
      );
      return;
    }
    _springFrom = _drag;
    _spring.forward(from: 0);
  }

  Offset _offsetFor(int index) {
    final width = _width;
    final incoming = _incoming;
    if (incoming != null && _soft) {
      final t = _motion.value;
      final dir = incoming > _settled ? 1.0 : -1.0;
      const travel = 22.0;
      if (index == _settled) return Offset(-dir * travel * t, 0);
      if (index == incoming) return Offset(dir * travel * (1 - t), 0);
    }
    if (incoming != null) {
      final t = _motion.value;
      final dir = incoming > _settled ? 1.0 : -1.0;
      if (index == _settled) return Offset(-dir * width * t, 0);
      if (index == incoming) return Offset(dir * width * (1 - t), 0);
    }
    if (_drag != 0) {
      if (index == _settled) return Offset(_drag, 0);
      if (index == _settled + 1 && _drag < 0) return Offset(width + _drag, 0);
      if (index == _settled - 1 && _drag > 0) return Offset(-width + _drag, 0);
    }
    return Offset.zero;
  }

  double _opacityFor(int index) {
    if (!_soft || _incoming == null) return 1;
    final t = _motion.value;
    if (index == _settled) return 1 - t;
    if (index == _incoming) return t;
    return 0;
  }

  bool _shown(int index) {
    if (index == _settled || index == _incoming) return true;
    if (_drag < 0 && index == _settled + 1) return true;
    if (_drag > 0 && index == _settled - 1) return true;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth <= 0 ? 1 : constraints.maxWidth;
        final moving = _incoming != null || _drag != 0;
        return _LooseSwipe(
          onUpdate: _onDrag,
          onEnd: _endDrag,
          onCancel: _releaseMotion,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (var i = 0; i < widget.children.length; i++)
                  Offstage(
                    key: ValueKey('tab-$i'),
                    offstage: !_shown(i),
                    child: TickerMode(
                      enabled: _shown(i),
                      child: IgnorePointer(
                        ignoring: moving || i != _settled,
                        child: Opacity(
                          opacity: _opacityFor(i),
                          child: Transform.translate(
                            offset: _offsetFor(i),
                            child: RepaintBoundary(child: widget.children[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Horizontal tab swipe that lets a vertical scroll win, and always lets go
/// if the finger is cancelled (for example when a browser opens).
class _LooseSwipe extends StatefulWidget {
  const _LooseSwipe({
    required this.child,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
  });

  final Widget child;
  final ValueChanged<double> onUpdate;
  final ValueChanged<double> onEnd;
  final VoidCallback onCancel;

  @override
  State<_LooseSwipe> createState() => _LooseSwipeState();
}

class _LooseSwipeState extends State<_LooseSwipe> {
  int? _pointer;
  Offset? _origin;
  Offset? _last;
  Duration? _lastTime;
  var _horizontal = false;
  var _rejected = false;

  void _reset() {
    _pointer = null;
    _origin = null;
    _last = null;
    _lastTime = null;
    _horizontal = false;
    _rejected = false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_pointer != null) return;
        _pointer = event.pointer;
        _origin = event.position;
        _last = event.position;
        _lastTime = event.timeStamp;
      },
      onPointerMove: (event) {
        if (event.pointer != _pointer || _origin == null || _rejected) return;
        final total = event.position - _origin!;
        if (!_horizontal) {
          if (total.distance < 16) {
            _last = event.position;
            _lastTime = event.timeStamp;
            return;
          }
          if (total.dx.abs() < total.dy.abs() * 1.35) {
            _rejected = true;
            return;
          }
          _horizontal = true;
        }
        final delta = event.position.dx - (_last?.dx ?? event.position.dx);
        _last = event.position;
        _lastTime = event.timeStamp;
        if (delta != 0) widget.onUpdate(delta);
      },
      onPointerUp: (event) {
        if (event.pointer != _pointer) return;
        if (_horizontal && _last != null && _lastTime != null) {
          final dt = event.timeStamp - _lastTime!;
          final dx = event.position.dx - _last!.dx;
          final seconds = dt.inMicroseconds / 1000000;
          final velocity = seconds <= 0 ? 0.0 : dx / seconds;
          widget.onEnd(velocity);
        } else if (_horizontal) {
          widget.onEnd(0);
        }
        _reset();
      },
      onPointerCancel: (event) {
        if (event.pointer != _pointer) return;
        if (_horizontal) widget.onCancel();
        _reset();
      },
      child: widget.child,
    );
  }
}
