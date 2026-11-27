// Analysis tab: the chart of this week's study time and its totals, then all
// recorded sessions grouped by day. Sessions show the course the user picked
// after the timer, if any; courses don't filter anything here.

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/core/widgets/page_help.dart';
import 'package:paola_mobile/features/courses/data/course_repository.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/session_list.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/week_chart.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';

class HistoryScreen extends StatefulWidget {
  /// Called by the back button in the top left corner.
  final VoidCallback? onBack;

  const HistoryScreen({super.key, this.onBack});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<FocusSession> _sessions = [];
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    LocalDatabase.instance.sessionsChanged.addListener(_loadSessions);
    // Course names on the sessions.
    CourseRepository.instance.courses.addListener(_coursesChanged);
    _loadSessions();
  }

  @override
  void dispose() {
    LocalDatabase.instance.sessionsChanged.removeListener(_loadSessions);
    CourseRepository.instance.courses.removeListener(_coursesChanged);
    super.dispose();
  }

  void _coursesChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    await Future.wait([_loadSessions(), CourseRepository.instance.refresh()]);
  }

  Future<void> _loadSessions() async {
    try {
      final sessions = await LocalDatabase.instance.sessions();
      if (mounted) {
        setState(() {
          _sessions = sessions;
          _error = null;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  List<FocusSession> get _thisWeek {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    return _sessions.where((s) => !s.start.isBefore(monday)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      floatingActionButton: PageHelpButton(
        help: PageHelpContent(
          title: context.t.helpHistoryTitle,
          intro: context.t.helpHistoryIntro,
          bullets: context.t.helpHistoryBullets,
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: context.colors.primary,
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              24,
              24,
              24,
              PageHelpButton.bottomSpace,
            ),
            children: [
              ScreenTitle(context.t.history, onBack: widget.onBack),
              const SizedBox(height: 20),
              GroupLabel(context.t.thisWeek),
              const SizedBox(height: 8),
              WeekChart(sessions: _sessions),
              const SizedBox(height: 20),
              SessionStatsRow(
                totalLabel: context.t.thisWeek,
                sessions: _thisWeek,
              ),
              const SizedBox(height: 16),
              const Hairline(),
              const SizedBox(height: 20),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: context.colors.primary,
                    ),
                  ),
                )
              else ...[
                const SessionLegend(),
                SessionDayList(
                  sessions: _sessions,
                  empty: _error != null
                      ? context.t.loadSessionsFailed(_error!)
                      : context.t.noSessions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
