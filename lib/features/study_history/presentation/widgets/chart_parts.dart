// What the coloured parts of the week chart and the session timelines stand
// for, and the legend explaining them. Tapping a legend entry highlights
// that part in the week chart.

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';

/// Which bars the week chart shows.
enum WeekChartView { time, activities }

/// Parts of the bars that aren't an activity. In the time view a bar is
/// made of [pickedUp], [paused] and [still]; in the activity view of the
/// [StudyActivity]s of the day's reflections and [unassigned] for time
/// without one.
enum ChartPart { pickedUp, paused, still, unassigned }

/// A part of the week chart: a [ChartPart] or a [StudyActivity].
typedef ChartKey = Object;

/// The legend entries of [view].
List<ChartKey> chartKeys(WeekChartView view) => switch (view) {
  WeekChartView.time => const [
    ChartPart.still,
    ChartPart.pickedUp,
    ChartPart.paused,
  ],
  WeekChartView.activities => [...StudyActivity.values, ChartPart.unassigned],
};

/// Fixed colour of each part. Activities use [PaolaColors.activities], the
/// same colours as the time split pie after the timer.
Color chartColor(ChartKey key, PaolaColors colors) => switch (key) {
  ChartPart.still => colors.primary,
  ChartPart.pickedUp => colors.error,
  ChartPart.paused => colors.pause,
  ChartPart.unassigned => colors.track,
  StudyActivity a => colors.activities[a.index],
  _ => colors.track,
};

String chartLabel(BuildContext context, ChartKey key) => switch (key) {
  ChartPart.still => context.t.phoneResting,
  ChartPart.pickedUp => context.t.pickedUp,
  ChartPart.paused => context.t.paused,
  ChartPart.unassigned => context.t.notAssigned,
  StudyActivity a => a.label(context.t),
  _ => '',
};

/// Fills [rect] with the colour of [key]. [ChartPart.unassigned] gets
/// diagonal stripes, so it stands apart from the empty track and from the
/// grey of [StudyActivity.other].
void paintChartPart(
  Canvas canvas,
  Rect rect,
  ChartKey key,
  PaolaColors colors, {
  double opacity = 1,
}) {
  Color fade(Color c) => c.withValues(alpha: c.a * opacity);
  if (key != ChartPart.unassigned) {
    canvas.drawRect(rect, Paint()..color = fade(chartColor(key, colors)));
    return;
  }
  canvas.save();
  canvas.clipRect(rect);
  canvas.drawRect(rect, Paint()..color = fade(colors.track));
  final stripe = Paint()
    ..color = fade(colors.textSecondary.withValues(alpha: 0.6))
    ..strokeWidth = 1.5;
  const gap = 5.0;
  for (var x = rect.left - rect.height; x < rect.right; x += gap) {
    canvas.drawLine(
      Offset(x, rect.bottom),
      Offset(x + rect.height, rect.top),
      stripe,
    );
  }
  canvas.restore();
}

/// The parts of [view] as tappable entries. Tapping an entry selects it
/// (calls [onTap] with it), tapping the selected one again deselects it
/// (calls [onTap] with null).
class ChartLegend extends StatelessWidget {
  final WeekChartView view;
  final ChartKey? selected;
  final ValueChanged<ChartKey?> onTap;

  const ChartLegend({
    super.key,
    required this.view,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 0,
      children: [
        for (final key in chartKeys(view))
          _LegendItem(
            chartKey: key,
            selected: key == selected,
            dimmed: selected != null && key != selected,
            onTap: () => onTap(key == selected ? null : key),
          ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  final ChartKey chartKey;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

  const _LegendItem({
    required this.chartKey,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PaolaRadius.control),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: dimmed ? 0.45 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? colors.surface : null,
            border: Border.all(
              color: selected ? colors.line : Colors.transparent,
            ),
            borderRadius: BorderRadius.circular(PaolaRadius.control),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChartSwatch(chartKey),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  chartLabel(context, chartKey),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? colors.textPrimary : colors.textSecondary,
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

/// Small square in the colour of [chartKey] (striped for
/// [ChartPart.unassigned]), as in the legend.
class ChartSwatch extends StatelessWidget {
  final ChartKey chartKey;
  final double size;

  const ChartSwatch(this.chartKey, {super.key, this.size = 10});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _SwatchPainter(chartKey, context.colors)),
      ),
    );
  }
}

class _SwatchPainter extends CustomPainter {
  final ChartKey chartKey;
  final PaolaColors colors;

  _SwatchPainter(this.chartKey, this.colors);

  @override
  void paint(Canvas canvas, Size size) =>
      paintChartPart(canvas, Offset.zero & size, chartKey, colors);

  @override
  bool shouldRepaint(_SwatchPainter old) =>
      old.chartKey != chartKey || old.colors != colors;
}

/// Switches the week chart between [WeekChartView.time] and
/// [WeekChartView.activities].
class WeekChartViewToggle extends StatelessWidget {
  final WeekChartView view;
  final ValueChanged<WeekChartView> onChanged;

  const WeekChartViewToggle({
    super.key,
    required this.view,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(PaolaRadius.control),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (final v in WeekChartView.values)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  alignment: Alignment.center,
                  color: v == view ? colors.textPrimary : colors.surface,
                  child: Text(
                    switch (v) {
                      WeekChartView.time => context.t.chartStudyTime,
                      WeekChartView.activities => context.t.chartActivities,
                    },
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: v == view ? FontWeight.w500 : FontWeight.w400,
                      color: v == view
                          ? colors.onTextPrimary
                          : colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
