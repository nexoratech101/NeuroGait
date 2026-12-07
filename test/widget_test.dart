import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gait_app/ble/ble_manager.dart';
import 'package:gait_app/ble/packet_parser.dart';
import 'package:gait_app/ui/unit_card.dart';
import 'package:gait_app/ui/unit_dashboard.dart';
import 'package:gait_app/ui/unit_plot.dart';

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
}
