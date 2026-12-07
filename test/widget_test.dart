import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gait_app/ble/ble_manager.dart';
import 'package:gait_app/devices/body_placement.dart';
import 'package:gait_app/ble/packet_parser.dart';
import 'package:gait_app/ui/unit_alerts.dart';
import 'package:gait_app/ui/unit_card.dart';
import 'package:gait_app/ui/unit_dashboard.dart';
import 'package:gait_app/ui/unit_plot.dart';
import 'package:gait_app/ui/unit_settings_sheet.dart';

const _ids = ['1001', '1002', '1003'];

Widget _app(
  List<StreamController<ImuSample>> streams, {
  required double textScale,
}) {
  return MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('NeuroGait')),
      body: UnitDashboard(
        toolbar: const SizedBox(height: 48),
        plots: [
          for (var i = 0; i < _ids.length; i++)
            UnitPlot(
              key: ValueKey('plot-${_ids[i]}'),
              unitId: _ids[i],
              color: Colors.teal,
              samples: streams[i].stream,
            ),
        ],
        cards: [
          for (final id in _ids)
            UnitCard(
              key: ValueKey('card-$id'),
              unitId: id,
              color: Colors.teal,
              state: BleConnectionState.connected,
              recording: true,
              samples: 123456,
              onConnect: () {},
              onDisconnect: () {},
              onRecord: () {},
              onStop: () {},
              onRemove: () {},
              onSettings: () {},
              location: 'Ankle',
            ),
        ],
      ),
    ),
  );
}

void main() {
  for (final (size, scale) in [
    (const Size(384, 832), 1.0), // the target phone
    (const Size(360, 640), 1.3), // small screen, large text
  ]) {
    testWidgets('three plots and three cards fit at $size, text x$scale',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final streams =
          List.generate(3, (_) => StreamController<ImuSample>.broadcast());
      await tester.pumpWidget(_app(streams, textScale: scale));

      for (final stream in streams) {
        stream.add(const ImuSample(
            timestampMs: 0,
            accelX: 0,
            accelY: 0,
            accelZ: 1,
            gyroX: 0,
            gyroY: 0,
            gyroZ: 0));
      }
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('1.00 g'), findsNWidgets(3));
      for (final id in _ids) {
        final card = tester.getRect(find.byKey(ValueKey('card-$id')).first);
        expect(card.right, lessThanOrEqualTo(size.width));
        expect(card.bottom, lessThanOrEqualTo(size.height));
      }
      // Overflow errors fail the test on their own.

      await tester.pumpWidget(const SizedBox());
      for (final stream in streams) {
        await stream.close();
      }
    });
  }

  for (final (size, scale) in [
    (const Size(384, 832), 1.0),
    (const Size(360, 640), 1.3),
  ]) {
    testWidgets('alerts and empty tiles fit at $size, text x$scale',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var added = 0;
      final alerts = AlertCenter();
      addTearDown(alerts.dispose);
      alerts.raise(const UnitAlert(
          AlertKind.connect, 'Not found. Check it is powered on and nearby.',
          unitId: '1001'));
      alerts.raise(const UnitAlert(
          AlertKind.linkLost, 'Connection lost. Reconnecting...',
          unitId: '1002'));
      alerts.raise(
          const UnitAlert(AlertKind.motion, 'Unusual motion detected (3.1 g)',
              unitId: '1003'),
          expiresAfter: const Duration(seconds: 6));

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          appBar: AppBar(title: const Text('Trillium Bionics')),
          body: ListenableBuilder(
            listenable: alerts,
            builder: (context, _) => UnitDashboard(
              toolbar: const SizedBox(height: 48),
              alerts: AlertList(
                alerts: alerts.alerts,
                onDismiss: (a) => alerts.clear(a.unitId, a.kind),
              ),
              plots: const [],
              cards: [
                for (var i = 0; i < 3; i++)
                  AddUnitCard(key: ValueKey('add-$i'), onTap: () => added++),
              ],
            ),
          ),
        ),
      ));

      // Newest two are listed, the rest are counted.
      expect(find.text('1003: Unusual motion detected (3.1 g)'), findsOneWidget);
      expect(find.text('+ 1 more'), findsOneWidget);
      expect(find.text('Add unit'), findsNWidgets(3));
      for (var i = 0; i < 3; i++) {
        final tile = tester.getRect(find.byKey(ValueKey('add-$i')).first);
        expect(tile.right, lessThanOrEqualTo(size.width));
        expect(tile.bottom, lessThanOrEqualTo(size.height));
      }

      await tester.tap(find.text('Add unit').first);
      expect(added, 1);

      // The motion alert removes itself; the others can be dismissed.
      await tester.pump(const Duration(seconds: 7));
      expect(find.textContaining('Unusual motion'), findsNothing);
      expect(find.textContaining('1001: Not found'), findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss').first);
      await tester.pump();
      expect(find.byTooltip('Dismiss'), findsOneWidget);
    });
  }

  testWidgets('settings switch the screen and move the unit', (tester) async {
    final screen = <bool>[];
    final spots = <BodySpot?>[];
    var accept = true;
    var slept = 0;
    Widget sheet({bool connected = true, bool supported = true}) => MaterialApp(
          home: Scaffold(
            body: UnitSettingsSheet(
              key: ValueKey('$connected$supported'),
              unitId: '1001',
              connected: connected,
              canControlScreen: supported,
              screenOn: true,
              spot: BodySpot.wrist,
              onScreenChanged: (on) async {
                screen.add(on);
                return accept;
              },
              onSpotChanged: spots.add,
              canSleep: supported,
              onSleep: () async {
                slept++;
                return false;
              },
            ),
          ),
        );
    bool switchOn() =>
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

    await tester.pumpWidget(sheet());
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(screen, [false]);
    expect(switchOn(), isFalse);

    // A rejected change leaves the switch where it was.
    accept = false;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(switchOn(), isFalse);
    expect(find.textContaining('Could not change'), findsOneWidget);

    await tester.tap(find.text('Hip'));
    await tester.pump();
    await tester.tap(find.text('Hip'));
    await tester.pump();
    expect(spots, [BodySpot.hip, null]);

    // A unit that does not respond stays awake and says so.
    await tester.ensureVisible(find.text('Sleep'));
    await tester.tap(find.text('Sleep'));
    await tester.pumpAndSettle();
    expect(slept, 1);
    expect(find.textContaining('did not respond'), findsOneWidget);

    await tester.pumpWidget(sheet(connected: false));
    expect(find.text('Connect the unit to change this.'), findsOneWidget);
    await tester.pumpWidget(sheet(supported: false));
    expect(find.textContaining('firmware'), findsNWidgets(2));
  });

  for (final (size, scale) in [
    (const Size(832, 384), 1.3), // phone sideways
    (const Size(384, 420), 1.0), // split screen
  ]) {
    testWidgets('short screen scrolls instead of overflowing at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final streams =
          List.generate(3, (_) => StreamController<ImuSample>.broadcast());
      await tester.pumpWidget(_app(streams, textScale: scale));
      // Overflow errors fail the test on their own.

      // The unit tiles are reached by scrolling.
      final tile = find.byKey(const ValueKey('card-1001')).first;
      await tester.ensureVisible(tile);
      await tester.pump();
      expect(tester.getRect(tile).top, lessThan(size.height));

      await tester.pumpWidget(const SizedBox());
      for (final stream in streams) {
        await stream.close();
      }
    });
  }

  testWidgets('a sleeping unit offers Wake', (tester) async {
    var woken = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 130,
          child: UnitCard(
            unitId: '1001',
            color: Colors.teal,
            state: BleConnectionState.disconnected,
            asleep: true,
            recording: false,
            samples: 0,
            onConnect: () => woken++,
            onDisconnect: () {},
            onRecord: () {},
            onStop: () {},
            onRemove: () {},
          ),
        ),
      ),
    ));
    expect(find.text('Asleep'), findsOneWidget);
    await tester.tap(find.text('Wake'));
    expect(woken, 1);
  });
}
