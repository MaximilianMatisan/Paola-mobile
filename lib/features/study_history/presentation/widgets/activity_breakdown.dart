// What was done in one session, shown in its row on the analysis tab: a
// small donut of the activities' time next to a list of the activities with
// their time and mood. The colours are those of the week chart and the time
// split pie. Tapping an activity highlights its slice.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/chart_parts.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/session_list.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/mood.dart';

/// Shows nothing for sessions without a reflection.
class ActivityBreakdown extends StatefulWidget {
  final FocusSession session;

  const ActivityBreakdown(this.session, {super.key});

  @override
  State<ActivityBreakdown> createState() => _ActivityBreakdownState();
}

typedef _Slice = ({ChartKey key, Duration duration, Mood? mood});

class _ActivityBreakdownState extends State<ActivityBreakdown> {
  static const _donutSize = 64.0;

  /// Time without an activity shorter than this gets no slice; it is just
  /// rounding left over from the reflection.
  static const _minUnassigned = Duration(minutes: 1);

  ChartKey? _highlight;

  /// The activities in the order of the reflection (clockwise from
  /// 12 o'clock), then the session's time without one.
  List<_Slice> get _slices {
    final reflection = widget.session.reflection ?? const [];
    final slices = <_Slice>[
      for (final r in reflection)
        if (r.seconds > 0)
          (
            key: r.activity,
            duration: Duration(seconds: r.seconds),
            mood: r.rating,
          ),
    ];
    final assigned = slices.fold(Duration.zero, (sum, s) => sum + s.duration);
    final rest = widget.session.duration - assigned;
    if (slices.isNotEmpty && rest >= _minUnassigned) {
      slices.add((key: ChartPart.unassigned, duration: rest, mood: null));
    }
    return slices;
  }

  @override
  Widget build(BuildContext context) {
    final slices = _slices;
    if (slices.isEmpty) return const SizedBox.shrink();
    if (slices.where((s) => s.key != ChartPart.unassigned).length == 1) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [for (final s in slices) _SliceRow(slice: s)],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox.square(
          dimension: _donutSize,
          child: CustomPaint(
            painter: _DonutPainter(
              slices: slices,
              highlight: _highlight,
              colors: context.colors,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in slices)
                _SliceRow(
                  slice: s,
                  selected: s.key == _highlight,
                  dimmed: _highlight != null && s.key != _highlight,
                  onTap: () => setState(
                    () => _highlight = s.key == _highlight ? null : s.key,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Swatch, activity, time and the mood icon (if rated) at the end, so the
/// times line up.
class _SliceRow extends StatelessWidget {
  static const _iconSize = 18.0;

  final _Slice slice;
  final bool selected;
  final bool dimmed;
  final VoidCallback? onTap;

  const _SliceRow({
    required this.slice,
    this.selected = false,
    this.dimmed = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = TextStyle(
      fontSize: 13,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      color: colors.textPrimary,
    );
    final mood = slice.mood;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PaolaRadius.control),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: dimmed ? 0.45 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              if (onTap != null) ...[
                ChartSwatch(slice.key),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  chartLabel(context, slice.key),
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatSessionDuration(slice.duration),
                style: style.copyWith(
                  color: selected ? colors.textPrimary : colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 6),
              SizedBox.square(
                dimension: _iconSize,
                child: mood == null
                    ? null
                    : Icon(mood.icon, size: _iconSize, color: mood.color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ring of the slices clockwise from 12 o'clock, thin gaps between them. A
/// highlighted slice stays in full colour and the others fade.
class _DonutPainter extends CustomPainter {
  final List<_Slice> slices;
  final ChartKey? highlight;
  final PaolaColors colors;

  _DonutPainter({
    required this.slices,
    required this.highlight,
    required this.colors,
  });

  static const _thickness = 14.0;
  static const _gap = 2.0;
  static const _fadedOpacity = 0.25;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = outer - _thickness;
    final outerRect = Rect.fromCircle(center: center, radius: outer);
    final innerRect = Rect.fromCircle(center: center, radius: inner);
    final total = slices.fold(0, (sum, s) => sum + s.duration.inMilliseconds);
    if (total == 0) return;

    var start = -pi / 2;
    for (final s in slices) {
      final sweep = 2 * pi * s.duration.inMilliseconds / total;
      final path = Path()
        ..arcTo(outerRect, start, sweep, true)
        ..arcTo(innerRect, start + sweep, -sweep, false)
        ..close();
      canvas.save();
      canvas.clipPath(path);
      paintChartPart(
        canvas,
        outerRect,
        s.key,
        colors,
        opacity: highlight == null || highlight == s.key ? 1 : _fadedOpacity,
      );
      canvas.restore();
      start += sweep;
    }

    final divider = Paint()
      ..color = colors.background
      ..strokeWidth = _gap;
    start = -pi / 2;
    for (final s in slices) {
      final dir = Offset(cos(start), sin(start));
      canvas.drawLine(
        center + dir * (inner - 1),
        center + dir * (outer + 1),
        divider,
      );
      start += 2 * pi * s.duration.inMilliseconds / total;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.highlight != highlight ||
      old.colors != colors ||
      old.slices.length != slices.length ||
      [
        for (final (i, s) in slices.indexed)
          s.key != old.slices[i].key || s.duration != old.slices[i].duration,
      ].any((changed) => changed);
}
