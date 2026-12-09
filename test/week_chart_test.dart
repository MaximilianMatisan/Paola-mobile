import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/activity_breakdown.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/chart_parts.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/week_chart.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/models/timer_mode.dart';

void main() {
  // Today 9:00: 20 min still, 10 min pause, 5 min picked up, 15 min still.
  // Reflection: 25 min exercises, 10 min quizzes, 5 min not assigned.
  final today = DateTime.now();
  final t0 = DateTime(today.year, today.month, today.day, 9);
  DateTime at(int min) => t0.add(Duration(minutes: min));
  final session = FocusSession(
    start: t0,
    mode: TimerMode.pomodoro,
    periods: [
      FocusPeriod(start: at(0), end: at(20), pickedUp: false),
      FocusPeriod(start: at(30), end: at(35), pickedUp: true),
      FocusPeriod(start: at(35), end: at(50), pickedUp: false),
    ],
    reflection: const [
      ActivityReflection(
        activity: StudyActivity.exercises,
        rating: null,
        seconds: 25 * 60,
      ),
      ActivityReflection(
        activity: StudyActivity.quizzes,
        rating: null,
        seconds: 10 * 60,
      ),
    ],
  );

  /// Chart and legend of [view] wired together like in WeekOverview.
  Future<void> pump(WidgetTester t, WeekChartView view) async {
    ChartKey? highlight;
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [PaolaColors.light]),
        home: LanguageScope(
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  WeekChart(
                    sessions: [session],
                    view: view,
                    highlight: highlight,
                  ),
                  ChartLegend(
                    view: view,
                    selected: highlight,
                    onTap: (k) => setState(() => highlight = k),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('time view: total without pauses, tapped part shows its time', (
    t,
  ) async {
    await pump(t, WeekChartView.time);
    expect(find.text('40 min'), findsOneWidget);

    await t.tap(find.text(AppLanguage.t.paused));
    await t.pump();
    expect(find.text('10 min'), findsOneWidget);
    expect(find.text('40 min'), findsNothing);

    await t.tap(find.text(AppLanguage.t.pickedUp));
    await t.pump();
    expect(find.text('5 min'), findsOneWidget);

    // Tapping the selected entry again shows the total again.
    await t.tap(find.text(AppLanguage.t.pickedUp));
    await t.pump();
    expect(find.text('40 min'), findsOneWidget);
  });

  testWidgets('activity view: time per activity and not assigned', (t) async {
    await pump(t, WeekChartView.activities);
    expect(find.text('40 min'), findsOneWidget);

    await t.tap(find.text(StudyActivity.exercises.label(AppLanguage.t)));
    await t.pump();
    expect(find.text('25 min'), findsOneWidget);

    await t.tap(find.text(AppLanguage.t.notAssigned));
    await t.pump();
    expect(find.text('5 min'), findsOneWidget);
  });

  testWidgets('session breakdown lists activities and the rest', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [PaolaColors.light]),
        home: LanguageScope(
          child: Scaffold(body: ActivityBreakdown(session)),
        ),
      ),
    );
    expect(find.text(StudyActivity.exercises.label(AppLanguage.t)), findsOne);
    expect(find.text('25 min'), findsOneWidget);
    expect(find.text('10 min'), findsOneWidget);
    // 40 min studied, 35 min reflected.
    expect(find.text(AppLanguage.t.notAssigned), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);

    await t.tap(find.text(StudyActivity.quizzes.label(AppLanguage.t)));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets('no breakdown without a reflection', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [PaolaColors.light]),
        home: LanguageScope(
          child: Scaffold(
            body: ActivityBreakdown(session.withReflection(null)),
          ),
        ),
      ),
    );
    expect(find.text(AppLanguage.t.notAssigned), findsNothing);
  });
}
