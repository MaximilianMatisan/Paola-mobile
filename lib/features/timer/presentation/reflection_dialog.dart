// Reflection when a timer session is finished, same content as the web app's dialog but split
// into steps: 1. which activities, 2. how each went, 3. how the time splits
// between them on a pie chart with draggable edges (skipped with a single
// activity, it gets all the time).
// If the user is in courses, step 1 also asks which course the session was
// for. That is optional and kept when the reflection is skipped.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/core/widgets/delete_confirmation.dart';
import 'package:paola_mobile/features/courses/data/course_repository.dart';
import 'package:paola_mobile/features/courses/models/course.dart';
import 'package:paola_mobile/features/timer/models/mood.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/presentation/time_split_pie.dart';
import 'package:paola_mobile/features/timer/util/pie_chart_utils.dart';

enum ReflectionAction {
  /// Saved with [ReflectionResult.reflection].
  save,

  /// Closed without answering; the session is still saved.
  skip,

  /// Nothing is saved; the popup closes and the session goes on.
  keepStudying,

  /// The session is thrown away.
  discard,
}

class ReflectionResult {
  final ReflectionAction action;
  final List<ActivityReflection>? reflection;
  final bool hadAhaMoment;

  /// Optional description of the aha moment.
  final String? ahaMomentDescription;

  /// The course the user picked; null if none (it is optional).
  final int? courseId;

  const ReflectionResult(
    this.action, [
    this.reflection,
    this.hadAhaMoment = false,
    this.ahaMomentDescription,
    this.courseId,
  ]);
}

/// Asks how the [studied] time was spent. Back button and the close icon
/// count as [ReflectionAction.skip]. [initialMood] (rated on the lock screen)
/// is preset for every chosen activity. Without [canKeepStudying] there is no
/// "Keep studying" button, e.g. after the timer was stopped.
Future<ReflectionResult> showReflection(
  BuildContext context, {
  required Duration studied,
  Mood? initialMood,
  bool canKeepStudying = true,
}) async {
  final result = await showDialog<ReflectionResult>(
    context: context,
    barrierDismissible: false,
    barrierColor: context.colors.scrim,
    builder: (context) => _ReflectionDialog(
      studied.inSeconds,
      initialMood: initialMood,
      canKeepStudying: canKeepStudying,
      courses: CourseRepository.instance.assignable,
    ),
  );
  return result ?? const ReflectionResult(ReflectionAction.skip);
}

/// "4 s", "2 min", "1 min 30 s", "1 h 5 min".
String _durationText(int seconds) {
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
  if (h > 0) return m == 0 ? '$h h' : '$h h $m min';
  if (m > 0) return s == 0 ? '$m min' : '$m min $s s';
  return '$s s';
}

class _ReflectionDialog extends StatefulWidget {
  final int total;
  final Mood? initialMood;
  final bool canKeepStudying;

  /// Courses to choose from; no course question without any.
  final List<Course> courses;

  const _ReflectionDialog(
    this.total, {
    this.initialMood,
    this.canKeepStudying = true,
    this.courses = const [],
  });

  @override
  State<_ReflectionDialog> createState() => _ReflectionDialogState();
}

class _ReflectionDialogState extends State<_ReflectionDialog> {
  int _step = 0;
  final _selected = <StudyActivity>{};
  final _ratings = <StudyActivity, Mood>{};
  final _seconds = <StudyActivity, int>{};
  bool? _ahaMomentAnswer;
  final _ahaMomentDescription = TextEditingController();
  int? _courseId;

  @override
  void dispose() {
    _ahaMomentDescription.dispose();
    super.dispose();
  }

  /// Where the pie's first section starts, in seconds from 12 o'clock.
  int _pieOffset = 0;

  /// Selected activities in list order.
  List<StudyActivity> get _activities => [
    for (final a in StudyActivity.values)
      if (_selected.contains(a)) a,
  ];

  int get _stepCount {
    // Base steps: activities (0) + ratings (1)
    var count = 2;
    // Add aha moment description step if answered yes
    if (_ahaMomentAnswer == true) count++;
    // Add time split step if multiple activities
    if (_selected.length > 1) count++;
    return count;
  }

  bool get _lastStep => _step == _stepCount - 1;

  void _toggle(StudyActivity a) {
    setState(() {
      if (!_selected.remove(a)) {
        _selected.add(a);
        if (widget.initialMood case final mood?) _ratings[a] = mood;
      }
      _ratings.removeWhere((k, _) => !_selected.contains(k));
      _splitEvenly();
    });
  }

  void _splitEvenly() {
    final activities = _activities;
    _seconds.clear();
    _pieOffset = 0;
    if (activities.isEmpty) return;
    final base = widget.total ~/ activities.length;
    final rest = widget.total % activities.length;
    for (final (i, a) in activities.indexed) {
      _seconds[a] = base + (i < rest ? 1 : 0);
    }
  }

  /// Step the pie snaps to, which is also the smallest a section can get:
  /// the largest round step that still splits the circle into at least 48
  /// steps, so the smallest section is at most ~2 % of the circle however
  /// long the session was. 0 if it is too short to split at all.
  int get _snap {
    if (widget.total < _activities.length) return 0;
    var step = 1;
    for (final s in const [5, 10, 15, 30, 60, 300]) {
      if (s * 48 <= widget.total) step = s;
    }
    return step;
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
      _pieOffset = (_pieOffset + result.pieOffsetChange) % widget.total;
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

  void _close(ReflectionAction action) {
    // A "yes" without typed text stores no description, not an empty one.
    final text = _ahaMomentDescription.text.trim();
    Navigator.of(context).pop(
      ReflectionResult(
        action,
        action == ReflectionAction.save ? _reflection : null,
        _ahaMomentAnswer == true,
        _ahaMomentAnswer == true && text.isNotEmpty ? text : null,
        _courseId,
      ),
    );
  }

  Future<void> _discard() async {
    final confirmed = await confirmDelete(
      context,
      title: context.t.discardTitle,
      message: context.t.discardMessage,
    );
    if (confirmed && mounted) _close(ReflectionAction.discard);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Dialog(
      backgroundColor: context.colors.surface,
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
                  0 => _activitiesStep(),
                  1 => _ratingsStep(),
                  _ when _ahaMomentAnswer == true && _step == 2 =>
                    _ahaMomentDescriptionStep(),
                  _ => _timeStep(),
                },
              ),
            ),
            const Hairline(),
            // Two equal buttons side by side, so neither label is cut off;
            // discarding sits underneath.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  if (widget.canKeepStudying) ...[
                    Expanded(
                      child: PaolaButton(
                        label: t.reflectionContinue,
                        style: PaolaButtonStyle.secondary,
                        onPressed: () => _close(ReflectionAction.keepStudying),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: PaolaButton(
                      label: _lastStep ? t.reflectionSave : t.reflectionNext,
                      onPressed:
                          _selected.isEmpty ||
                              (_step == 1 && _ahaMomentAnswer == null)
                          ? null
                          : _lastStep
                          ? () => _close(ReflectionAction.save)
                          : () => setState(() => _step++),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PaolaButton(
                label: t.reflectionDiscard,
                style: PaolaButtonStyle.danger,
                onPressed: _discard,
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
              context.t.reflectionTitle(_durationText(widget.total)),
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
          IconButton(
            tooltip: material.closeButtonTooltip,
            icon: Icon(Icons.close, color: context.colors.textPrimary),
            onPressed: () => _close(ReflectionAction.skip),
          ),
        ],
      ),
    );
  }

  Widget _activitiesStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.courses.isNotEmpty) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _Heading(context.t.reflectionCourseQuestion)),
            const SizedBox(width: 12),
            _Secondary(context.t.optional),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in widget.courses)
              _ActivityChip(
                label: c.title,
                selected: _courseId == c.id,
                // Tapping the picked course again unpicks it.
                onTap: () =>
                    setState(() => _courseId = _courseId == c.id ? null : c.id),
              ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Hairline(),
        ),
      ],
      _Heading(context.t.reflectionActivitiesQuestion),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in StudyActivity.values)
            _ActivityChip(
              label: a.label(context.t),
              selected: _selected.contains(a),
              onTap: () => _toggle(a),
            ),
        ],
      ),
    ],
  );

  Widget _ratingsStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, a) in _activities.indexed) ...[
        if (i > 0)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Hairline(),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Heading(context.t.reflectionHowWent(a.label(context.t))),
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
            _Secondary(context.t.reflectionSum(_durationText(widget.total))),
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
          // Screen readers can't drag the pie: increasing or decreasing a
          // row moves its end edge, trading time with the next section.
          Semantics(
            label: a.label(context.t),
            value: _durationText(_seconds[a]!),
            // Required with a value and an increase action; without a snap
            // the section cannot grow, so the value stays as it is.
            increasedValue: _durationText(
              snap == 0
                  ? _seconds[a]!
                  : (_seconds[a]! + snap).clamp(0, widget.total),
            ),
            decreasedValue: _durationText(
              snap == 0
                  ? _seconds[a]!
                  : (_seconds[a]! - snap).clamp(0, widget.total),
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

/// Pill with the activity name; green outline when selected.
class _ActivityChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ActivityChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = StadiumBorder(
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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? colors.link : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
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
