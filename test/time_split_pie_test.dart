import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paola_mobile/core/style/paola_theme.dart';
import 'package:paola_mobile/features/timer/presentation/time_split_pie.dart';

void main() {
  // Two 10-minute sections in a 220 px pie inside a scroll view: edge 0 at
  // 12 o'clock, edge 1 at 6 o'clock.
  Future<(List<(int, int)>, ScrollController)> pump(WidgetTester t) async {
    final moves = <(int, int)>[];
    final scroll = ScrollController();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [PaolaColors.light]),
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                Center(
                  child: TimeSplitPie(
                    seconds: const [600, 600],
                    colors: const [Colors.green, Colors.blue],
                    offset: 0,
                    snap: 60,
                    onMoveEdge: (e, d) {
                      moves.add((e, d));
                      return d;
                    },
                  ),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
    return (moves, scroll);
  }

  testWidgets('dragging a handle moves only that edge, snapped', (t) async {
    final (moves, scroll) = await pump(t);
    final pie = t.getRect(find.byType(TimeSplitPie));
    final radius = pie.width / 2 - 15;
    final bottom = pie.center + Offset(0, radius);

    // From 6 o'clock to 9 o'clock is a quarter turn clockwise: +5 min for
    // the section before edge 1.
    final g = await t.startGesture(bottom);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(
        pie.center + Offset.fromDirection(1.5708 * (1 + i / 10), radius),
      );
    }
    await g.up();

    expect(moves.fold(0, (sum, m) => sum + m.$2), 300);
    expect(moves.every((m) => m.$1 == 1 && m.$2 % 60 == 0), isTrue);
    expect(scroll.offset, 0);
  });

  testWidgets('dragging away from a handle scrolls instead', (t) async {
    final (moves, scroll) = await pump(t);
    final pie = t.getRect(find.byType(TimeSplitPie));
    await t.dragFrom(pie.center, const Offset(0, -200));
    expect(moves, isEmpty);
    expect(scroll.offset, greaterThan(0));
  });
}
