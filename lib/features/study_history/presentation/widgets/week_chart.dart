// Horizontal bar per weekday (Monday to Sunday of the current or an earlier
// week). In the time view: red for the time the phone was picked up, yellow
// for pauses, green for the time it lay still. In the activity view: the
// time of each activity from the session reflections in its colour, striped
// for time without a reflection. A highlighted part is drawn in full colour
// and the rest faded; the number on the right is then that part's time
// instead of the day's total.

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/chart_parts.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';

class WeekChart extends StatelessWidget {
  final List<FocusSession> sessions;

  /// 0 = this week, 1 = last week, ...
  final int weeksAgo;

  final WeekChartView view;

  /// Part to highlight (from [chartKeys] of [view]), or null for none.
  final ChartKey? highlight;

  const WeekChart({
    super.key,
    required this.sessions,
    this.weeksAgo = 0,
    this.view = WeekChartView.time,
    this.highlight,
  });

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static DateTime monday(int weeksAgo) {
    final today = _day(DateTime.now());
    final thisMonday = today.subtract(Duration(days: today.weekday - 1));
    return DateTime(
      thisMonday.year,
      thisMonday.month,
      thisMonday.day - 7 * weeksAgo,
    );
  }

  /// Time per part and weekday, index 0 = Monday.
  ///
  /// Time view: periods count on the day they started, pauses (gaps between
  /// a session's periods) on the day they started. Activity view: a
  /// session's activities and its time without one count on the day the
  /// session started.
  List<Map<ChartKey, Duration>> _days() {
    final monday = WeekChart.monday(weeksAgo);
    final days = [for (var i = 0; i < 7; i++) <ChartKey, Duration>{}];
    void add(DateTime at, ChartKey key, Duration d) {
      final i = _day(at).difference(monday).inDays;
      if (i < 0 || i > 6 || d <= Duration.zero) return;
      days[i][key] = (days[i][key] ?? Duration.zero) + d;
    }

    for (final s in sessions) {
      switch (view) {
        case WeekChartView.time:
          FocusPeriod? previous;
          for (final p in s.periods) {
            add(
              p.start,
              p.pickedUp ? ChartPart.pickedUp : ChartPart.still,
              p.duration,
            );
            if (previous != null) {
              add(
                previous.end,
                ChartPart.paused,
                p.start.difference(previous.end),
              );
            }
            previous = p;
          }
        case WeekChartView.activities:
          var assigned = Duration.zero;
          for (final r in s.reflection ?? const []) {
            final d = Duration(seconds: r.seconds);
            add(s.start, r.activity, d);
            assigned += d;
          }
          add(s.start, ChartPart.unassigned, s.duration - assigned);
      }
    }
    return days;
  }

  /// The number on the right without a highlight: the time studied, so
  /// without pauses in the time view.
  Duration _total(Map<ChartKey, Duration> day) => day.entries
      .where((e) => e.key != ChartPart.paused)
      .fold(Duration.zero, (sum, e) => sum + e.value);

  static String _minutes(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60;
    return h > 0 ? '$h h ${m.toString().padLeft(2, '0')}' : '$m min';
  }

  @override
  Widget build(BuildContext context) {
    final days = _days();
    // Pick-ups first, so they line up across days.
    final keys = switch (view) {
      WeekChartView.time => const [
        ChartPart.pickedUp,
        ChartPart.paused,
        ChartPart.still,
      ],
      WeekChartView.activities => chartKeys(view),
    };
    final longest = days.fold(Duration.zero, (max, day) {
      final length = day.values.fold(Duration.zero, (a, b) => a + b);
      return length > max ? length : max;
    });
    final todayIndex = weeksAgo == 0 ? DateTime.now().weekday - 1 : null;

    return Column(
      children: [
        for (var i = 0; i < 7; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _DayRow(
              label: context.t.weekdays[i].substring(0, 2),
              parts: [
                for (final k in keys)
                  if (days[i][k] case final d?) (key: k, duration: d),
              ],
              longest: longest,
              highlight: highlight,
              value: _minutes(
                highlight == null
                    ? _total(days[i])
                    : days[i][highlight] ?? Duration.zero,
              ),
              today: i == todayIndex,
            ),
          ),
      ],
    );
  }
}

typedef _Part = ({ChartKey key, Duration duration});

class _DayRow extends StatelessWidget {
  final String label;
  final List<_Part> parts;
  final Duration longest;
  final ChartKey? highlight;
  final String value;
  final bool today;

  const _DayRow({
    required this.label,
    required this.parts,
    required this.longest,
    required this.highlight,
    required this.value,
    required this.today,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 13,
      fontWeight: today ? FontWeight.w600 : FontWeight.w400,
      color: today ? context.colors.textPrimary : context.colors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        SizedBox(width: 28, child: Text(label, style: style)),
        Expanded(
          child: SizedBox(
            height: 14,
            child: CustomPaint(
              painter: _BarPainter(
                parts: parts,
                longest: longest,
                highlight: highlight,
                colors: context.colors,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: highlight == null
                ? style
                : style.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.colors.textPrimary,
                  ),
          ),
        ),
      ],
    );
  }
}

/// Track over the full width; the day's parts side by side from the left,
/// scaled against the longest day, so in the time view the pick-ups line up
/// across days. Every part gets a minimum width so short ones stay visible.
class _BarPainter extends CustomPainter {
  final List<_Part> parts;
  final Duration longest;
  final ChartKey? highlight;
  final PaolaColors colors;

  _BarPainter({
    required this.parts,
    required this.longest,
    required this.highlight,
    required this.colors,
  });

  static const _minPartWidth = 3.0;
  static const _fadedOpacity = 0.25;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = Radius.circular(3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = colors.track,
    );
    final max = longest.inMilliseconds;
    if (max == 0 || parts.isEmpty) return;

    final widths = [
      for (final p in parts)
        (p.duration.inMilliseconds / max * size.width).clamp(
          _minPartWidth,
          size.width,
        ),
    ];
    final width = widths.fold(0.0, (a, b) => a + b).clamp(0.0, size.width);
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, width, size.height), radius),
    );
    var x = 0.0;
    for (final (i, p) in parts.indexed) {
      paintChartPart(
        canvas,
        Rect.fromLTWH(x, 0, widths[i], size.height),
        p.key,
        colors,
        opacity: highlight == null || highlight == p.key ? 1 : _fadedOpacity,
      );
      x += widths[i];
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.longest != longest ||
      old.highlight != highlight ||
      old.colors != colors ||
      old.parts.length != parts.length ||
      [
        for (final (i, p) in parts.indexed)
          p.key != old.parts[i].key || p.duration != old.parts[i].duration,
      ].any((changed) => changed);
}
