import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gait_app/devices/body_placement.dart';
import 'package:gait_app/ui/body_setup_screen.dart';
import 'package:gait_app/ui/brand.dart';

void main() {
  test('a unit sits at one spot and a spot holds one unit', () {
    final placement = BodyPlacement();
    placement.assign(BodySpot.wrist, '1001');
    placement.assign(BodySpot.hip, '1001');
    expect(placement.unitAt(BodySpot.wrist), isNull);
    expect(placement.spotOf('1001'), BodySpot.hip);

    placement.assign(BodySpot.hip, '1002');
    expect(placement.spotOf('1001'), isNull);

    placement.removeUnit('1002');
    expect(placement.isEmpty, isTrue);
  });

  for (final (size, scale) in [
    (const Size(384, 832), 1.0),
    (const Size(360, 640), 1.3),
  ]) {
    testWidgets('body map fits and taps at $size, text x$scale',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final placement = BodyPlacement();
      final tapped = <BodySpot>[];
      await tester.pumpWidget(MaterialApp(
        theme: Brand.theme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => BodySetupScreen(
                  placement: placement, onSpotTap: tapped.add),
            )),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final rects = <Rect>[];
      for (final spot in BodySpot.values) {
        final label = find.byKey(ValueKey('spot-${spot.name}'));
        final rect = tester.getRect(label);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(rect.width, greaterThan(70));
        for (final other in rects) {
          expect(rect.overlaps(other), isFalse);
        }
        rects.add(rect);
        await tester.tap(label);
      }
      expect(tapped, BodySpot.values);

      // Nothing placed yet, so the button skips; afterwards it continues.
      expect(find.text('Skip'), findsOneWidget);
      placement.assign(BodySpot.ankle, '1003');
      await tester.pump();
      expect(find.text('Unit 1003'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });
  }
}
