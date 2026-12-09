// Pie chart for splitting a session's time between activities. Every edge
// between two sections has a handle on the rim; dragging it moves time
// between the sections, so the total never changes.

import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';

class TimeSplitPie extends StatefulWidget {
  /// Duration of each section, clockwise from [offset].
  final List<int> seconds;
  final List<Color> colors;

  /// Where the first section starts, in seconds clockwise from 12 o'clock.
  final int offset;

  /// Step the sections snap to while dragging; 0 turns dragging off.
  final int snap;

  /// Asks to move edge [edge] (between section edge - 1 and section edge,
  /// cyclic) by [delta] seconds, clockwise positive. Returns how far the
  /// owner actually moved it, which is less when it hit a limit.
  final int Function(int edge, int delta) onMoveEdge;

  const TimeSplitPie({
    super.key,
    required this.seconds,
    required this.colors,
    required this.offset,
    required this.snap,
    required this.onMoveEdge,
  });

  @override
  State<TimeSplitPie> createState() => _TimeSplitPieState();
}

class _TimeSplitPieState extends State<TimeSplitPie> {
  static const _maxSize = 220.0;
  static const _handleRadius = 11.0;
  static const _hitRadius = 28.0;

  Size _size = Size.zero;

  /// Handles under the finger, nearest first. With more than one (sections
  /// so small that handles overlap) the first movement decides.
  List<int> _candidates = const [];
  int? _edge;
  int _startPrev = 0;

  /// How far the grabbed edge has moved since it was grabbed, in seconds.
  int _applied = 0;
  double _lastAngle = 0;

  /// How far the finger went around the centre since touching down, in
  /// seconds (not wrapped, so going past a limit and back works).
  double _moved = 0;

  int get _n => widget.seconds.length;
  int get _total => widget.seconds.fold(0, (sum, s) => sum + s);
  bool get _enabled => _n > 1 && widget.snap > 0 && _total > 0;
  Offset get _center => _size.center(Offset.zero);
  double get _radius => _size.width / 2 - _handleRadius - 4;

  int _prev(int edge) => widget.seconds[(edge - 1 + _n) % _n];
  int _next(int edge) => widget.seconds[edge];

  double _edgeAngle(int edge) {
    var pos = widget.offset;
    for (var i = 0; i < edge; i++) {
      pos += widget.seconds[i];
    }
    return -pi / 2 + 2 * pi * pos / _total;
  }

  double _angleOf(Offset p) {
    final d = p - _center;
    return atan2(d.dy, d.dx);
  }

  /// Returns whether a handle was hit, which claims the gesture.
  bool _down(Offset p) {
    if (!_enabled || _candidates.isNotEmpty) return false;
    final hits = <(int, double)>[];
    for (var h = 0; h < _n; h++) {
      final a = _edgeAngle(h);
      final handle = _center + Offset(cos(a), sin(a)) * _radius;
      final d = (p - handle).distance;
      if (d <= _hitRadius) hits.add((h, d));
    }
    if (hits.isEmpty) return false;
    hits.sort((x, y) => x.$2.compareTo(y.$2));
    setState(() {
      _candidates = [for (final (h, _) in hits) h];
      _lastAngle = _angleOf(p);
      _moved = 0;
      if (_candidates.length == 1) _grab(_candidates.single);
    });
    return true;
  }

  void _grab(int edge) {
    _edge = edge;
    _startPrev = _prev(edge);
    _applied = 0;
  }

  void _move(Offset p) {
    if (_candidates.isEmpty) return;
    // Too close to the centre for a steady angle.
    if ((p - _center).distance < 8) return;
    final angle = _angleOf(p);
    var delta = angle - _lastAngle;
    if (delta > pi) delta -= 2 * pi;
    if (delta < -pi) delta += 2 * pi;
    _lastAngle = angle;
    _moved += delta / (2 * pi) * _total;
    if (_edge == null) {
      if (_moved == 0) return;
      // Take the nearest handle that can move this way.
      final clockwise = _moved > 0;
      final min = widget.snap;
      setState(
        () => _grab(
          _candidates.firstWhere(
            (h) => clockwise ? _next(h) > min : _prev(h) > min,
            orElse: () => _candidates.first,
          ),
        ),
      );
    }
    final snap = widget.snap;
    final target = ((_startPrev + _moved) / snap).round() * snap - _startPrev;
    final change = target - _applied;
    if (change != 0) _applied += widget.onMoveEdge(_edge!, change);
  }

  void _up() => setState(() {
    _candidates = const [];
    _edge = null;
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = min(constraints.maxWidth, _maxSize);
        _size = Size.square(side);
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            _EdgeDragRecognizer:
                GestureRecognizerFactoryWithHandlers<_EdgeDragRecognizer>(
                  () => _EdgeDragRecognizer(debugOwner: this),
                  (r) => r
                    ..onDown = _down
                    ..onMove = _move
                    ..onEnd = _up,
                ),
          },
          child: CustomPaint(
            size: _size,
            painter: _PiePainter(
              seconds: widget.seconds,
              colors: widget.colors,
              offset: widget.offset,
              radius: _radius,
              handleRadius: _handleRadius,
              active: _edge ?? _candidates.firstOrNull,
              showHandles: _enabled,
              surface: colors.surface,
              track: colors.track,
              handleBorder: colors.textPrimary,
            ),
          ),
        );
      },
    );
  }
}

/// Claims the pointer as soon as it lands on a handle, so the dialog's
/// scroll view doesn't take vertical drags. Touches elsewhere are left
/// alone and still scroll.
class _EdgeDragRecognizer extends OneSequenceGestureRecognizer {
  bool Function(Offset localPosition)? onDown;
  void Function(Offset localPosition)? onMove;
  VoidCallback? onEnd;
  int? _pointer;

  _EdgeDragRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null || !(onDown?.call(event.localPosition) ?? false)) {
      return;
    }
    _pointer = event.pointer;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      onMove?.call(event.localPosition);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _finish();
      stopTrackingPointer(event.pointer);
    }
  }

  void _finish() {
    if (_pointer == null) return;
    _pointer = null;
    onEnd?.call();
  }

  @override
  void rejectGesture(int pointer) {
    _finish();
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'pie edge drag';
}

class _PiePainter extends CustomPainter {
  final List<int> seconds;
  final List<Color> colors;
  final int offset;
  final double radius;
  final double handleRadius;
  final int? active;
  final bool showHandles;
  final Color surface;
  final Color track;
  final Color handleBorder;

  _PiePainter({
    required this.seconds,
    required this.colors,
    required this.offset,
    required this.radius,
    required this.handleRadius,
    required this.active,
    required this.showHandles,
    required this.surface,
    required this.track,
    required this.handleBorder,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final total = seconds.fold(0, (sum, s) => sum + s);
    if (total == 0) {
      canvas.drawCircle(center, radius, Paint()..color = track);
      return;
    }
    final rect = Rect.fromCircle(center: center, radius: radius);
    final angles = <double>[];
    var pos = offset;
    for (final (i, s) in seconds.indexed) {
      final start = -pi / 2 + 2 * pi * pos / total;
      angles.add(start);
      canvas.drawArc(
        rect,
        start,
        2 * pi * s / total,
        true,
        Paint()..color = colors[i],
      );
      pos += s;
    }
    if (seconds.length < 2) return;

    Offset onRim(double a) => center + Offset(cos(a), sin(a)) * radius;
    final divider = Paint()
      ..color = surface
      ..strokeWidth = 2;
    for (final a in angles) {
      canvas.drawLine(center, onRim(a), divider);
    }
    if (!showHandles) return;

    void handle(int edge) {
      final p = onRim(angles[edge]);
      final r = edge == active ? handleRadius + 3 : handleRadius;
      canvas.drawCircle(p, r, Paint()..color = surface);
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..color = handleBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // The active handle last, so it sits on top of overlapping ones.
    for (var h = 0; h < angles.length; h++) {
      if (h != active) handle(h);
    }
    if (active case final a? when a < angles.length) handle(a);
  }

  @override
  bool shouldRepaint(_PiePainter old) => true;
}
