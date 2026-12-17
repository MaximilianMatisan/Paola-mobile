// Edit dialog for a session's reflection: mood ratings, the aha moment
// question with its description, and the time split between activities, in
// that order (same step order as the post-timer reflection flow). Reuses
// the time split pie and mood selector widgets from the reflection flow.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/study_history/data/session_sync.dart';
import 'package:paola_mobile/features/timer/models/focus_session.dart';
import 'package:paola_mobile/features/timer/models/mood.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/presentation/time_split_pie.dart';
import 'package:paola_mobile/features/timer/util/pie_chart_utils.dart';

/// Result of editing a session's reflection.
class EditSessionResult {
  final List<ActivityReflection>? reflection;
  final bool hadAhaMoment;
  final String? ahaMomentDescription;

  const EditSessionResult(
    this.reflection, {
    this.hadAhaMoment = false,
    this.ahaMomentDescription,
  });
}

/// Shows a dialog to edit the reflection of [session]. [onDelete] asks and
/// deletes the session, returning whether it was deleted. Returns the new
/// [EditSessionResult] (reflection plus aha moment) or null if cancelled.
Future<EditSessionResult?> showEditSessionDialog(
  BuildContext context,
  FocusSession session,
  Future<bool> Function() onDelete,
) async {
  final result = await showDialog<EditSessionResult>(
    context: context,
    barrierDismissible: false,
    barrierColor: context.colors.scrim,
    builder: (context) => _EditSessionDialog(session, onDelete),
  );
  return result;
}

class _EditSessionDialog extends StatefulWidget {
  final FocusSession session;
  final Future<bool> Function() onDelete;

  const _EditSessionDialog(this.session, this.onDelete);

  @override
  State<_EditSessionDialog> createState() => _EditSessionDialogState();
}

class _EditSessionDialogState extends State<_EditSessionDialog> {
  int _step = 0;
  final _ratings = <StudyActivity, Mood>{};
  final _seconds = <StudyActivity, int>{};
  bool? _ahaMomentAnswer;
  final _ahaMomentDescription = TextEditingController();

  /// Where the pie's first section starts, in seconds from 12 o'clock.
  int _pieOffset = 0;

  /// Selected activities from the session's reflection.
  List<StudyActivity> get _activities {
    final reflection = widget.session.reflection ?? [];
    return reflection
        .where((r) => r.seconds > 0)
        .map((r) => r.activity)
        .toList();
  }

  int get _total => widget.session.duration.inSeconds;

  int get _stepCount {
    var count = 2; // 0: mood ratings, then time split
    // The aha moment description step sits right after the ratings.
    if (_ahaMomentAnswer == true) count++;
    return count;
  }

  bool get _lastStep => _step == _stepCount - 1;

  @override
  void initState() {
    super.initState();
    // Initialize from existing reflection
    final reflection = widget.session.reflection ?? [];
    for (final r in reflection) {
      _seconds[r.activity] = r.seconds;
      if (r.rating != null) {
        _ratings[r.activity] = r.rating!;
      }
    }
    // Initialize aha moment from session
    _ahaMomentAnswer = widget.session.hadAhaMoment;
    _ahaMomentDescription.text = widget.session.ahaMomentDescription ?? '';
    // If no seconds initialized, split evenly
    if (_seconds.isEmpty && _activities.isNotEmpty) {
      _splitEvenly();
    }
  }

  @override
  void dispose() {
    _ahaMomentDescription.dispose();
    super.dispose();
  }

  /// Step the pie snaps to, which is also the smallest a section can get:
  /// the largest round step that still splits the circle into at least 48
  /// steps, so the smallest section is at most ~2 % of the circle however
  /// long the session was. 0 if it is too short to split at all.
  int get _snap {
    if (_total < _activities.length) return 0;
    var step = 1;
    for (final s in const [5, 10, 15, 30, 60, 300]) {
      if (s * 48 <= _total) step = s;
    }
    return step;
  }

  void _splitEvenly() {
    final activities = _activities;
    _seconds.clear();
    _pieOffset = 0;
    if (activities.isEmpty) return;
    final base = _total ~/ activities.length;
    final rest = _total % activities.length;
    for (final (i, a) in activities.indexed) {
      _seconds[a] = base + (i < rest ? 1 : 0);
    }
  }

  /// Moves the pie edge between section [edge] - 1 and [edge] (cyclic) by
  /// [delta] seconds, clockwise positive, and returns how far it moved.
  /// Sections that reach the minimum are pushed along, so the next one in
  /// that direction shrinks instead.
  int _moveEdge(int edge, int delta) {
    final result = computeMoveEdge(
      activities: _activities,
      seconds: _seconds,
      snap: _snap,
      edge: edge,
      delta: delta,
    );
    if (!result.moved) return 0;

    HapticFeedback.selectionClick();
    setState(() {
      for (final MapEntry(:key, :value) in result.changes.entries) {
        _seconds[key] = _seconds[key]! + value;
      }
      // The first edge is where the pie starts.
      _pieOffset = (_pieOffset + result.pieOffsetChange) % _total;
    });
    return result.applied;
  }

  List<ActivityReflection> get _reflection => [
    for (final a in _activities)
      ActivityReflection(
        activity: a,
        rating: _ratings[a],
        seconds: _seconds[a]!,
      ),
  ];

  void _close() {
    // A "yes" without typed text stores no description, not an empty one.
    final text = _ahaMomentDescription.text.trim();
    Navigator.of(context).pop(
      EditSessionResult(
        _reflection,
        hadAhaMoment: _ahaMomentAnswer == true,
        ahaMomentDescription: _ahaMomentAnswer == true && text.isNotEmpty
            ? text
            : null,
      ),
    );
  }

  /// Asks, then deletes the session; closes the dialog if it was deleted.
  Future<void> _delete() async {
    final deleted = await widget.onDelete();
    if (deleted && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final colors = context.colors;

    // If no activities in reflection, can't edit
    if (_activities.isEmpty) {
      return Dialog(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PaolaRadius.card),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.t.noActivitiesToEdit,
                  style: TextStyle(fontSize: 16, color: colors.textPrimary),
                ),
                const SizedBox(height: 20),
                PaolaButton(
                  label: context.t.ok,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PaolaRadius.card),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _header(),
            const Hairline(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: switch (_step) {
                  0 => _ratingsStep(),
                  // The description step only exists with a "yes" answer.
                  1 =>
                    _ahaMomentAnswer == true
                        ? _ahaMomentDescriptionStep()
                        : _timeStep(),
                  _ => _timeStep(),
                },
              ),
            ),
            const Hairline(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      child: PaolaButton(
                        label: t.back,
                        style: PaolaButtonStyle.secondary,
                        onPressed: () => setState(() => _step--),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: PaolaButton(
                      label: _lastStep ? t.save : t.next,
                      onPressed: _lastStep
                          ? _close
                          : () => setState(() => _step++),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final material = MaterialLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(_step > 0 ? 4 : 20, 8, 8, 8),
      child: Row(
        children: [
          if (_step > 0)
            IconButton(
              tooltip: material.backButtonTooltip,
              icon: Icon(Icons.chevron_left, color: context.colors.textPrimary),
              onPressed: () => setState(() => _step--),
            ),
          Expanded(
            child: Text(
              context.t.editSession,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
              ),
            ),
          ),
          for (var i = 0; i < _stepCount; i++)
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i == _step
                    ? context.colors.primary
                    : context.colors.track,
              ),
            ),
          ValueListenableBuilder(
            valueListenable: SessionSync.instance.syncing,
            builder: (context, syncing, _) => IconButton(
              tooltip: context.t.deleteSession,
              onPressed: syncing ? null : _delete,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: syncing
                    ? context.colors.textSecondary.withValues(alpha: 0.35)
                    : context.colors.textSecondary,
              ),
            ),
          ),
          IconButton(
            tooltip: material.closeButtonTooltip,
            icon: Icon(Icons.close, color: context.colors.textPrimary),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _timeStep() {
    final colors = context.colors;
    final activities = _activities;
    final snap = _snap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _Heading(context.t.reflectionTimeTitle)),
            _Secondary(_durationText(_total)),
          ],
        ),
        const SizedBox(height: 16),
        Center(
          child: TimeSplitPie(
            seconds: [for (final a in activities) _seconds[a]!],
            colors: [for (final a in activities) colors.activities[a.index]],
            offset: _pieOffset,
            snap: snap,
            onMoveEdge: _moveEdge,
          ),
        ),
        const SizedBox(height: 16),
        for (final (i, a) in activities.indexed)
          Semantics(
            label: a.label(context.t),
            value: _durationText(_seconds[a]!),
            // Required with a value and an increase action; without a snap
            // the section cannot grow, so the value stays as it is.
            increasedValue: _durationText(
              snap == 0 ? _seconds[a]! : (_seconds[a]! + snap).clamp(0, _total),
            ),
            decreasedValue: _durationText(
              snap == 0 ? _seconds[a]! : (_seconds[a]! - snap).clamp(0, _total),
            ),
            onIncrease: snap == 0
                ? null
                : () => _moveEdge((i + 1) % activities.length, snap),
            // At the minimum the edge would push this row along and shrink
            // the one before it instead.
            onDecrease: snap == 0 || _seconds[a]! <= snap
                ? null
                : () => _moveEdge((i + 1) % activities.length, -snap),
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.activities[a.index],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      a.label(context.t),
                      style: TextStyle(fontSize: 14, color: colors.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _durationText(_seconds[a]!),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.textPrimary,
              side: BorderSide(color: colors.border),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(PaolaRadius.control),
              ),
            ),
            onPressed: () => setState(_splitEvenly),
            icon: const Icon(Icons.balance, size: 18),
            label: Text(
              context.t.reflectionSplitEvenly,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          context.t.reflectionTimeHint,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: colors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _ratingsStep() {
    final activities = _activities;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading(context.t.editMoodTitle),
        const SizedBox(height: 12),
        for (final (i, a) in activities.indexed) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Hairline(),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Heading(
                  context.t.reflectionHowWent(a.label(context.t)),
                ),
              ),
              const SizedBox(width: 12),
              _Secondary(_durationText(_seconds[a]!)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (j, mood) in Mood.values.indexed) ...[
                if (j > 0) const SizedBox(width: 6),
                Expanded(
                  child: _MoodTile(
                    mood: mood,
                    selected: _ratings[a] == mood,
                    onTap: () => setState(() {
                      if (_ratings[a] == mood) {
                        _ratings.remove(a);
                      } else {
                        _ratings[a] = mood;
                      }
                    }),
                  ),
                ),
              ],
            ],
          ),
        ],
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Hairline(),
        ),
        _Heading(context.t.reflectionAhaMomentQuestion),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: PaolaButton(
                label: context.t.yes,
                style: _ahaMomentAnswer == true
                    ? PaolaButtonStyle.primary
                    : PaolaButtonStyle.secondary,
                onPressed: () => setState(() => _ahaMomentAnswer = true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PaolaButton(
                label: context.t.no,
                style: _ahaMomentAnswer == false
                    ? PaolaButtonStyle.primary
                    : PaolaButtonStyle.secondary,
                onPressed: () => setState(() => _ahaMomentAnswer = false),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _ahaMomentDescriptionStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Heading(context.t.reflectionAhaMomentDescription),
      const SizedBox(height: 12),
      TextField(
        controller: _ahaMomentDescription,
        decoration: InputDecoration(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(PaolaRadius.control),
          ),
        ),
        maxLines: 4,
        minLines: 4,
      ),
    ],
  );

  /// "4 s", "2 min", "1 min 30 s", "1 h 5 min".
  String _durationText(int seconds) {
    final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
    if (h > 0) return m == 0 ? '$h h' : '$h h $m min';
    if (m > 0) return s == 0 ? '$m min' : '$m min $s s';
    return '$s s';
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: context.colors.textPrimary,
    ),
  );
}

class _Secondary extends StatelessWidget {
  final String text;

  const _Secondary(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: 14, color: context.colors.textSecondary),
  );
}

/// Face icon with the mood's name underneath.
class _MoodTile extends StatelessWidget {
  final Mood mood;
  final bool selected;
  final VoidCallback onTap;

  const _MoodTile({
    required this.mood,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PaolaRadius.card),
      side: selected
          ? BorderSide(color: colors.primary, width: 2)
          : BorderSide(color: colors.line, width: 2),
    );
    return Material(
      color: selected ? colors.primaryContainer : colors.surface,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              Icon(
                mood.icon,
                size: 28,
                color: selected ? colors.link : colors.textPrimary,
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  mood.label(context.t),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? colors.link : colors.textPrimary,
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
