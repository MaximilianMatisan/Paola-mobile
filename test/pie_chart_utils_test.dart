import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/features/timer/models/study_activity.dart';
import 'package:paola_mobile/features/timer/util/pie_chart_utils.dart';

void main() {
  const all = [
    StudyActivity.prepareLecture,
    StudyActivity.attendLecture,
    StudyActivity.reviewLecture,
    StudyActivity.exercises,
  ];
  const snap = 60;

  /// Moves [edge] by [delta] on a pie of [sizes] starting at [offset], and
  /// returns the new sizes, the new offset and how far the edge moved.
  (List<int>, int, int) move(
    List<int> sizes,
    int edge,
    int delta, {
    int offset = 0,
  }) {
    final activities = all.sublist(0, sizes.length);
    final seconds = Map.fromIterables(activities, sizes);
    final total = sizes.fold(0, (a, b) => a + b);
    final r = computeMoveEdge(
      activities: activities,
      seconds: seconds,
      snap: snap,
      edge: edge,
      delta: delta,
    );
    return (
      [for (final a in activities) seconds[a]! + (r.changes[a] ?? 0)],
      (offset + r.pieOffsetChange) % total,
      r.applied,
    );
  }

  void expectMove((List<int>, int, int) actual, (List<int>, int, int) want) {
    expect(actual.$1, want.$1, reason: 'sizes');
    expect(actual.$2, want.$2, reason: 'offset');
    expect(actual.$3, want.$3, reason: 'applied');
  }

  /// Where each edge sits, in seconds clockwise from 12 o'clock.
  List<int> edges(List<int> sizes, int offset) {
    final total = sizes.fold(0, (a, b) => a + b);
    final result = <int>[];
    var pos = offset;
    for (final s in sizes) {
      result.add(pos % total);
      pos += s;
    }
    return result;
  }

  group('no movement', () {
    test('snap 0, single section or zero delta', () {
      for (final r in [
        computeMoveEdge(
          activities: all.sublist(0, 2),
          seconds: {all[0]: 600, all[1]: 600},
          snap: 0,
          edge: 1,
          delta: 60,
        ),
        computeMoveEdge(
          activities: all.sublist(0, 1),
          seconds: {all[0]: 600},
          snap: snap,
          edge: 0,
          delta: 60,
        ),
        computeMoveEdge(
          activities: all.sublist(0, 2),
          seconds: {all[0]: 600, all[1]: 600},
          snap: snap,
          edge: 1,
          delta: 0,
        ),
      ]) {
        expect(r.moved, isFalse);
        expect(r.changes, isEmpty);
        expect(r.pieOffsetChange, 0);
      }
    });

    test('everything in the way is already at the minimum', () {
      expect(move([1080, 60, 60], 1, 60).$3, 0);
      expect(move([60, 60, 1080], 2, -60).$3, 0);
    });
  });

  group('clockwise', () {
    test('takes from the next section', () {
      expectMove(move([600, 600, 600], 1, 120), ([720, 480, 600], 0, 120));
    });

    test('cascades once the next section is at the minimum', () {
      expectMove(move([600, 120, 600], 1, 180), ([780, 60, 480], 0, 180));
    });

    test('the section at the minimum is pushed, not resized', () {
      final before = [600, 60, 600, 600];
      final (after, offset, _) = move(before, 1, 120);
      expect(after, [720, 60, 480, 600]);
      final e0 = edges(before, 0), e1 = edges(after, offset);
      expect(e1[1], e0[1] + 120); // dragged edge
      expect(e1[2], e0[2] + 120); // pushed along
      expect(e1[3], e0[3]); // far edge of the shrinking section stays
      expect(e1[0], e0[0]);
    });

    test('moves the pie start when the cascade wraps past it', () {
      // Edge 2 is dragged: section 2 is at the minimum, so section 0 shrinks.
      // Edge 0 (between 2 and 0) is pushed along, edge 1 stays.
      final before = [600, 600, 60];
      final (after, offset, applied) = move(before, 2, 120, offset: 100);
      expect(applied, 120);
      expect(after, [480, 720, 60]);
      expect(offset, 220);
      final e0 = edges(before, 100), e1 = edges(after, offset);
      expect(e1[1], e0[1]);
      expect(e1[2], e0[2] + 120);
      expect(e1[0], e0[0] + 120);
    });

    test('stops when every other section is at the minimum', () {
      expectMove(move([600, 120, 120], 1, 1000), ([720, 60, 60], 0, 120));
    });
  });

  group('counterclockwise', () {
    test('gives the next section what the previous one loses', () {
      expectMove(move([600, 600, 600], 1, -120), ([480, 720, 600], 0, -120));
    });

    test('cascades once the previous section is at the minimum', () {
      // Section 1 is at the minimum: section 0 shrinks, section 2 grows.
      expectMove(move([600, 60, 600], 2, -120), ([480, 60, 720], 0, -120));
    });

    test('the section at the minimum is pushed, not resized', () {
      final before = [600, 600, 60, 600];
      final (after, offset, _) = move(before, 3, -180);
      expect(after, [600, 420, 60, 780]);
      final e0 = edges(before, 0), e1 = edges(after, offset);
      expect(e1[3], e0[3] - 180); // dragged edge
      expect(e1[2], e0[2] - 180); // pushed along
      expect(e1[1], e0[1]); // far edge of the shrinking section stays
      expect(e1[0], e0[0]);
    });

    test('moves the pie start when the cascade wraps past it', () {
      // Edge 1 is dragged back: section 0 is at the minimum, so section 2
      // shrinks and edge 0 (between 2 and 0) is pushed along.
      final before = [60, 600, 600];
      final (after, offset, applied) = move(before, 1, -120, offset: 100);
      expect(applied, -120);
      expect(after, [60, 720, 480]);
      expect(offset, 1240);
      final e0 = edges(before, 100), e1 = edges(after, offset);
      expect(e1[2], e0[2]);
      expect(e1[1], (e0[1] - 120) % 1260);
      expect(e1[0], (e0[0] - 120) % 1260);
    });

    test('stops when every other section is at the minimum', () {
      expectMove(move([120, 600, 120], 2, -1000), ([60, 60, 720], 0, -600));
    });
  });

  group('the first edge', () {
    test('dragging it moves the pie start', () {
      expectMove(move([600, 600], 0, 120, offset: 30), ([480, 720], 150, 120));
      expectMove(move([600, 600], 0, -120, offset: 30), (
        [720, 480],
        1110,
        -120,
      ));
    });

    test('is untouched when the cascade stops before it', () {
      expect(move([600, 600, 600, 600], 2, 120, offset: 30).$2, 30);
      expect(move([600, 600, 600, 600], 2, -120, offset: 30).$2, 30);
    });
  });

  test('clockwise and back again restores the pie', () {
    final start = [600, 60, 60, 600];
    final (there, offset, applied) = move(start, 1, 300, offset: 90);
    expect(there, [900, 60, 60, 300]);
    // Going back undoes it in the opposite direction: the far sections
    // shrink first, so this is not the same layout, but the total and the
    // dragged edge are back where they were.
    final (back, offset2, applied2) = move(there, 1, -applied, offset: offset);
    expect(applied2, -300);
    expect(back.fold(0, (a, b) => a + b), 1320);
    expect(edges(back, offset2)[1], edges(start, 90)[1]);
  });
}
