// Top of the analysis tab: a switch between study time and activities, the
// week chart with its tappable legend and the week's stats

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/chart_parts.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/session_list.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/week_chart.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';

class WeekOverview extends StatefulWidget {
  /// How many weeks back can be shown: 0 = this week, 1 = last week.
  static const maxWeeksAgo = 1;

  final List<FocusSession> sessions;

  const WeekOverview({super.key, required this.sessions});

  @override
  State<WeekOverview> createState() => _WeekOverviewState();
}

class _WeekOverviewState extends State<WeekOverview> {
  static const _minSwipeVelocity = 200.0;
  static const _animation = Duration(milliseconds: 250);
  static const _dotSize = 6.0;
  static const _dotGap = 6.0;

  int _weeksAgo = 0;

  WeekChartView _view = WeekChartView.time;

  /// Legend entry the user tapped, highlighted in the chart.
  ChartKey? _highlight;

  void _showView(WeekChartView view) {
    if (view == _view) return;
    setState(() {
      _view = view;
      _highlight = null;
    });
  }

  /// Direction of the last switch
  bool _wentBack = true;

  void _show(int weeksAgo) {
    if (weeksAgo < 0 || weeksAgo > WeekOverview.maxWeeksAgo) return;
    if (weeksAgo == _weeksAgo) return;
    setState(() {
      _wentBack = weeksAgo > _weeksAgo;
      _weeksAgo = weeksAgo;
    });
  }

  void _onSwipe(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    if (v > _minSwipeVelocity) _show(_weeksAgo + 1);
    if (v < -_minSwipeVelocity) _show(_weeksAgo - 1);
  }

  List<FocusSession> get _weekSessions {
    final from = WeekChart.monday(_weeksAgo);
    final until = WeekChart.monday(_weeksAgo - 1);
    return widget.sessions
        .where((s) => !s.start.isBefore(from) && s.start.isBefore(until))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final label = _weeksAgo == 0 ? context.t.thisWeek : context.t.lastWeek;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: _onSwipe,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WeekChartViewToggle(view: _view, onChanged: _showView),
          const SizedBox(height: 16),
          _week(context, label),
        ],
      ),
    );
  }

  Widget _week(BuildContext context, String label) {
    return AnimatedSwitcher(
      duration: _animation,
      transitionBuilder: (child, animation) => _slide(child, animation),
      child: Column(
        key: ValueKey(_weeksAgo),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: GroupLabel(label)),
              for (var i = WeekOverview.maxWeeksAgo; i >= 0; i--)
                GestureDetector(
                  onTap: () => _show(i),
                  child: Container(
                    width: _dotSize,
                    height: _dotSize,
                    margin: const EdgeInsets.only(left: _dotGap),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _weeksAgo
                          ? context.colors.textSecondary
                          : context.colors.track,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          WeekChart(
            sessions: widget.sessions,
            weeksAgo: _weeksAgo,
            view: _view,
            highlight: _highlight,
          ),
          const SizedBox(height: 8),
          ChartLegend(
            view: _view,
            selected: _highlight,
            onTap: (key) => setState(() => _highlight = key),
          ),
          const SizedBox(height: 16),
          SessionStatsRow(totalLabel: label, sessions: _weekSessions),
        ],
      ),
    );
  }

  Widget _slide(Widget child, Animation<double> animation) {
    final incoming = child.key == ValueKey(_weeksAgo);
    final fromLeft = incoming == _wentBack;
    final offset = Tween(
      begin: Offset(fromLeft ? -0.3 : 0.3, 0),
      end: Offset.zero,
    ).animate(animation);
    return ClipRect(
      child: SlideTransition(
        position: offset,
        child: FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}
