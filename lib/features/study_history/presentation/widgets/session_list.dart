// Building blocks for showing recorded timer sessions on the analysis tab:
// stats row and the sessions grouped by day, each with its timeline, a
// donut of its activities (activity_breakdown.dart) and, if one was picked,
// its course. The
// colour legend is under the week chart (chart_parts.dart).

import 'package:flutter/material.dart';
import 'package:paola_mobile/core/data/local_database.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/l10n/translations.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/courses/data/course_repository.dart';
import 'package:paola_mobile/core/widgets/delete_confirmation.dart';
import 'package:paola_mobile/features/study_history/data/session_sync.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/activity_breakdown.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/edit_session_dialog.dart';
import 'package:paola_mobile/features/study_history/presentation/widgets/sync_data_button.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

String formatSessionDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return h > 0 ? '$h h ${_two(m)} min' : '$m min';
}

/// Today, yesterday, the weekday within the last week, otherwise the date.
String formatSessionDay(Translations t, DateTime day) {
  final now = DateTime.now();
  // Compared as UTC dates: local midnights are 23 or 25 hours apart on the
  // days the clocks change, which would throw off inDays.
  final diff = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (diff == 0) return t.today;
  if (diff == 1) return t.yesterday;
  if (diff > 0 && diff < 7) return t.weekdays[day.weekday - 1];
  return '${day.day}.${day.month}.${day.year}';
}

extension SessionStats on FocusSession {
  int get pickUps => periods.where((p) => p.pickedUp).length;

  Duration get pickedUpTime => periods
      .where((p) => p.pickedUp)
      .fold(Duration.zero, (sum, p) => sum + p.duration);
}

/// Asks, then deletes [s] from the local database; returns whether it was
/// deleted. The screens reload via [LocalDatabase.sessionsChanged].
Future<bool> deleteSessionWithConfirmation(
  BuildContext context,
  FocusSession s,
) async {
  final mode = s.pomodoro ? context.t.pomodoro : context.t.stopwatch;
  final confirmed = await confirmDelete(
    context,
    title: context.t.discardTitle,
    message: context.t.deleteSessionMessage(
      formatSessionDuration(s.duration),
      mode,
    ),
  );
  if (!confirmed || !context.mounted) return false;
  try {
    await LocalDatabase.instance.deleteSession(s);
    return true;
  } catch (e) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.t.deletingFailed(e))));
    return false;
  }
}

/// Opens the dialog to edit [s]'s reflection (mood ratings, aha moment, and
/// time split) and saves the new reflection and aha moment. [onDelete] is
/// called from the dialog's delete button.
Future<void> editSessionWithDialog(BuildContext context, FocusSession s) async {
  final result = await showEditSessionDialog(
    context,
    s,
    () => deleteSessionWithConfirmation(context, s),
  );
  if (result == null || !context.mounted) return;
  try {
    await LocalDatabase.instance.saveSession(
      s.withReflection(
        result.reflection,
        hadAhaMoment: result.hadAhaMoment,
        ahaMomentDescription: result.ahaMomentDescription,
      ),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.t.saveSessionFailed(e))));
  }
}

/// Total time, number of sessions and pick-ups of [sessions].
class SessionStatsRow extends StatelessWidget {
  final String totalLabel;
  final List<FocusSession> sessions;

  const SessionStatsRow({
    super.key,
    required this.totalLabel,
    required this.sessions,
  });

  @override
  Widget build(BuildContext context) {
    final total = sessions.fold(Duration.zero, (sum, s) => sum + s.duration);
    final pickUps = sessions.fold(0, (sum, s) => sum + s.pickUps);
    return Row(
      children: [
        _Stat(totalLabel, formatSessionDuration(total)),
        const SizedBox(width: 32),
        _Stat(context.t.sessions, '${sessions.length}'),
        const SizedBox(width: 32),
        _Stat(context.t.pickedUp, '$pickUps×'),
        const Spacer(),
        const SyncDataButton(),
      ],
    );
  }
}

/// Small grey label with a number below it.
class _Stat extends StatelessWidget {
  final String label;
  final String value;

  const _Stat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: context.colors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: context.colors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// [sessions] newest first, under a label per calendar day. Shows [empty]
/// if there are none.
class SessionDayList extends StatefulWidget {
  final List<FocusSession> sessions;
  final String empty;

  const SessionDayList({
    super.key,
    required this.sessions,
    required this.empty,
  });

  @override
  State<SessionDayList> createState() => _SessionDayListState();
}

class _SessionDayListState extends State<SessionDayList> {
  final _toggled = <DateTime, bool>{};

  @override
  Widget build(BuildContext context) {
    if (widget.sessions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          widget.empty,
          style: TextStyle(fontSize: 15, color: context.colors.textSecondary),
        ),
      );
    }
    final sorted = [...widget.sessions]
      ..sort((a, b) => b.start.compareTo(a.start));
    final groups = <DateTime, List<FocusSession>>{};
    for (final s in sorted) {
      groups.putIfAbsent(_day(s.start), () => []).add(s);
    }
    final newest = groups.keys.first;
    final newestSession = sorted.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: day, value: daySessions) in groups.entries)
          _DayGroup(
            label: formatSessionDay(context.t, day),
            sessions: daySessions,
            newest: newestSession,
            open: _toggled[day] ?? day == newest,
            onToggle: (open) => setState(() => _toggled[day] = open),
          ),
      ],
    );
  }
}

class _DayGroup extends StatelessWidget {
  static const _gapAbove = 12.0;
  static const _headerPadding = 8.0;
  static const _chevronSize = 20.0;
  static const _animation = Duration(milliseconds: 200);

  final String label;
  final List<FocusSession> sessions;
  final FocusSession newest;
  final bool open;
  final ValueChanged<bool> onToggle;

  const _DayGroup({
    required this.label,
    required this.sessions,
    required this.newest,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final total = sessions.fold(Duration.zero, (sum, s) => sum + s.duration);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: _gapAbove),
        InkWell(
          onTap: () => onToggle(!open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: _headerPadding),
            child: Row(
              children: [
                Expanded(child: GroupLabel(label)),
                Text(
                  formatSessionDuration(total),
                  style: TextStyle(
                    fontSize: 13,
                    color: context.colors.textSecondary,
                  ),
                ),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: _animation,
                  child: Icon(
                    Icons.expand_more,
                    size: _chevronSize,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: _animation,
          alignment: Alignment.topCenter,
          child: open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final s in sessions)
                      _SessionRow(
                        title: formatSessionDuration(s.duration),
                        meta: [
                          s.pomodoro ? context.t.pomodoro : context.t.stopwatch,
                          _clock(s.start),
                          ?CourseRepository.instance.find(s.courseId)?.title,
                        ].join(', '),
                        session: s,
                        isNewest: s == newest,
                      ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// One session: duration and mode, an edit button if it is the newest
/// session, the activities (if reflected), the timeline and below it start
/// time, pick-ups and end time. Separated by a line underneath.
class _SessionRow extends StatelessWidget {
  final String title;
  final String meta;
  final FocusSession session;
  final bool isNewest;

  const _SessionRow({
    required this.title,
    required this.meta,
    required this.session,
    required this.isNewest,
  });

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 12, color: context.colors.textSecondary);
    final pickUps = session.pickUps;
    final pickedUp = session.pickedUpTime;
    final pickedUpText = pickedUp.inMinutes > 0
        ? '${pickedUp.inMinutes} min ${pickedUp.inSeconds % 60} s'
        : '${pickedUp.inSeconds} s';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.line)),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    Text(
                      meta,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              // Only the newest session can be edited here (its dialog also
              // offers deleting it); older ones are managed via the web app.
              if (isNewest)
                ValueListenableBuilder(
                  valueListenable: SessionSync.instance.syncing,
                  builder: (context, syncing, _) => IconButton(
                    onPressed: syncing
                        ? null
                        : () => editSessionWithDialog(context, session),
                    tooltip: context.t.editSession,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 20,
                      color: syncing
                          ? context.colors.textSecondary.withValues(alpha: 0.35)
                          : context.colors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
          if (session.reflection?.isNotEmpty ?? false) ...[
            const SizedBox(height: 10),
            ActivityBreakdown(session),
          ],
          const SizedBox(height: 10),
          SizedBox(
            height: 6,
            width: double.infinity,
            child: CustomPaint(
              painter: _TimelinePainter(session.periods, context.colors),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(_clock(session.periods.first.start), style: small),
              Expanded(
                child: Text(
                  pickUps == 0
                      ? context.t.notPickedUp
                      : context.t.pickedUpTimes(pickUps, pickedUpText),
                  textAlign: TextAlign.center,
                  style: small.copyWith(
                    color: pickUps == 0 ? null : context.colors.error,
                  ),
                ),
              ),
              Text(_clock(session.periods.last.end), style: small),
            ],
          ),
        ],
      ),
    );
  }
}

/// Paints the periods onto the bar, scaled from the first start to the last
/// end; the pauses between them in yellow. Pick-ups are drawn last with a
/// minimum width, so even a few seconds in a long session stay visible.
class _TimelinePainter extends CustomPainter {
  final List<FocusPeriod> periods;
  final PaolaColors colors;

  _TimelinePainter(this.periods, this.colors);

  static const _minPickUpWidth = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(2),
    );
    canvas.drawRRect(bar, Paint()..color = colors.track);
    canvas.save();
    canvas.clipRRect(bar);

    final first = periods.first.start;
    final total = periods.last.end.difference(first).inMilliseconds;
    double x(DateTime t) => total == 0
        ? 0
        : t.difference(first).inMilliseconds / total * size.width;

    final pause = Paint()..color = colors.pause;
    for (var i = 1; i < periods.length; i++) {
      canvas.drawRect(
        Rect.fromLTRB(
          x(periods[i - 1].end),
          0,
          x(periods[i].start),
          size.height,
        ),
        pause,
      );
    }
    final still = Paint()..color = colors.primary;
    final pickedUp = Paint()..color = colors.error;
    for (final p in periods.where((p) => !p.pickedUp)) {
      canvas.drawRect(
        Rect.fromLTRB(x(p.start), 0, x(p.end), size.height),
        still,
      );
    }
    for (final p in periods.where((p) => p.pickedUp)) {
      var left = x(p.start), right = x(p.end);
      if (right - left < _minPickUpWidth) {
        final mid = (left + right) / 2;
        left = mid - _minPickUpWidth / 2;
        right = mid + _minPickUpWidth / 2;
      }
      canvas.drawRect(Rect.fromLTRB(left, 0, right, size.height), pickedUp);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.periods != periods || old.colors != colors;
}
