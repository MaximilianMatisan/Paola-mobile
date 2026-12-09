// Edge moving for the time split pie, shared by reflection_dialog.dart and
// edit_session_dialog.dart.
//
// Moving an edge grows the section on one side of it and shrinks the section
// on the other. Once the shrinking section is down to the minimum, it is
// pushed along and the next section in the same direction shrinks instead,
// and so on. This works the same way in both directions.

import 'package:paola_mobile/features/timer/models/study_activity.dart';

/// Result of moving a pie chart edge.
class MoveEdgeResult {
  /// Changes to apply to each activity's seconds.
  final Map<StudyActivity, int> changes;

  /// Change to apply to the pie offset (where section 0 starts). It is not
  /// zero whenever the first edge moves, either because it was the one
  /// dragged or because the cascade pushed it along.
  final int pieOffsetChange;

  /// How far the dragged edge actually moved, in seconds, clockwise
  /// positive. Less than asked when every section in that direction is at
  /// the minimum.
  final int applied;

  bool get moved => applied != 0;

  const MoveEdgeResult({
    required this.changes,
    required this.pieOffsetChange,
    required this.applied,
  });

  static const none = MoveEdgeResult(
    changes: {},
    pieOffsetChange: 0,
    applied: 0,
  );
}

/// Computes the changes needed to move edge [edge] (between section
/// [edge] - 1 and section [edge], cyclic) by [delta] seconds, clockwise
/// positive.
///
/// Moving clockwise grows the section before the edge and shrinks the
/// sections after it, starting with the nearest; moving counterclockwise
/// grows the section after the edge and shrinks the sections before it.
/// No section shrinks below [snap]. Every edge between the dragged one and
/// the section currently shrinking moves along with the dragged edge, so
/// the sections already at the minimum are pushed, not resized.
MoveEdgeResult computeMoveEdge({
  required List<StudyActivity> activities,
  required Map<StudyActivity, int> seconds,
  required int snap,
  required int edge,
  required int delta,
}) {
  final n = activities.length;
  if (snap <= 0 || n < 2 || delta == 0) return MoveEdgeResult.none;

  final clockwise = delta > 0;
  // Index steps away from the edge in the direction of the movement.
  final step = clockwise ? 1 : -1;
  // The section that grows sits behind the edge.
  final grower = clockwise ? (edge - 1 + n) % n : edge;
  // The first section that shrinks sits in front of it.
  var current = clockwise ? edge : (edge - 1 + n) % n;

  final changes = <StudyActivity, int>{};
  var remaining = delta.abs();
  var applied = 0;
  int? firstEdgeMove;

  for (var i = 0; i < n - 1 && remaining > 0; i++) {
    // The edge on the near side of [current] moves by [remaining]: that is
    // edge [current] clockwise, edge [current] + 1 counterclockwise.
    final nearEdge = clockwise ? current : (current + 1) % n;
    if (nearEdge == 0) firstEdgeMove = remaining * step;

    final activity = activities[current];
    final canTake = seconds[activity]! - snap;
    if (canTake > 0) {
      final take = remaining < canTake ? remaining : canTake;
      changes[activity] = -take;
      remaining -= take;
      applied += take;
    }
    current = (current + step + n) % n;
  }

  if (applied == 0) return MoveEdgeResult.none;
  changes[activities[grower]] = applied;

  // An edge the cascade reached moves by what was still to move when the
  // loop got to it, less what no section could give in the end. This
  // includes the dragged edge itself.
  final pieOffsetChange = firstEdgeMove == null
      ? 0
      : firstEdgeMove - remaining * step;

  return MoveEdgeResult(
    changes: changes,
    pieOffsetChange: pieOffsetChange,
    applied: applied * step,
  );
}
