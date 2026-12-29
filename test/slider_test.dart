import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumora/core/components/lumora_components.dart';

void main() {
  late double value;
  late int changes;

  Future<Rect> show(WidgetTester tester, {double start = 0}) async {
    value = start;
    changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 378,
            child: Material(
              child: StatefulBuilder(
                builder: (context, setState) => LumoraSlider(
                  label: 'Smooth',
                  value: value,
                  onChanged: (v) => setState(() {
                    value = v;
                    changes++;
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return tester.getRect(find.byType(LumoraSlider));
  }

  const picture = Duration(milliseconds: 16);

  testWidgets('the scale stays under the finger on a fast touch screen', (
    tester,
  ) async {
    final box = await show(tester);
    final finger = await tester.startGesture(box.center);
    // Several touches arrive between two pictures.
    for (var x = 5; x <= 150; x += 5) {
      await finger.moveTo(box.center - Offset(x.toDouble(), 0));
      if (x % 25 == 0) await tester.pump(picture);
    }
    await tester.pump(picture);
    expect(value, closeTo(0.5, 0.01));
    expect(changes, lessThanOrEqualTo(8), reason: 'once per picture');
    expect(find.text('50'), findsOneWidget);

    // Pulled past the end, it still answers at once on the way back.
    await finger.moveTo(box.center - const Offset(180, 0));
    await finger.moveTo(box.center - const Offset(500, 0));
    await finger.moveTo(box.center - const Offset(440, 0));
    await finger.up();
    await tester.pump(picture);
    expect(value, closeTo(0.8, 0.01));
  });

  testWidgets('a tap brings that line to the middle at once', (tester) async {
    final box = await show(tester);
    await tester.tapAt(box.center + const Offset(90, 0));
    await tester.pump(picture);
    expect(value, closeTo(0.3, 0.01));
    // The second tap of a double tap resets it.
    await tester.tapAt(box.center + const Offset(90, 0));
    await tester.pump(picture);
    expect(value, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('touching the scale anywhere does not move it', (tester) async {
    final box = await show(tester, start: 0.5);
    final at = box.center + const Offset(100, 0);
    final finger = await tester.startGesture(at);
    await finger.moveTo(at + const Offset(30, 0));
    await tester.pump(picture);
    expect(value, closeTo(0.4, 0.01));
    await finger.up();
    await tester.pump();
    expect(value, closeTo(0.4, 0.01));
  });
}
