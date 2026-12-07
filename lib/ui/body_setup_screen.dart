import 'dart:math';

import 'package:flutter/material.dart';

import '../devices/body_placement.dart';
import 'brand.dart';

/// What the user picked for a body spot.
class SpotChoice {
  /// An already added unit, or null.
  final String? unitId;
  final bool scan;

  const SpotChoice.unit(String this.unitId) : scan = false;
  const SpotChoice.scan()
      : unitId = null,
        scan = true;
  const SpotChoice.clear()
      : unitId = null,
        scan = false;
}

/// Asks what to put at [spot]. Returns null if the user backs out.
Future<SpotChoice?> showSpotChoices(
  BuildContext context, {
  required BodySpot spot,
  required String? current,
  required List<String> freeUnits,
}) {
  return showModalBottomSheet<SpotChoice>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current == null ? spot.label : '${spot.label}: unit $current',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final id in freeUnits)
              ListTile(
                leading: const Icon(Icons.sensors),
                title: Text('Use unit $id'),
                onTap: () => Navigator.pop(context, SpotChoice.unit(id)),
              ),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Scan QR code'),
              onTap: () => Navigator.pop(context, const SpotChoice.scan()),
            ),
            if (current != null)
              ListTile(
                leading: const Icon(Icons.close),
                title: Text('Take $current off the ${spot.name}'),
                onTap: () => Navigator.pop(context, const SpotChoice.clear()),
              ),
          ],
        ),
      ),
    ),
  );
}

/// First screen: put units on the body, or skip straight to the plots.
class BodySetupScreen extends StatelessWidget {
  final BodyPlacement placement;
  final void Function(BodySpot spot) onSpotTap;

  const BodySetupScreen({
    super.key,
    required this.placement,
    required this.onSpotTap,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const BrandTitle()),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: placement,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              Text('Place your units',
                  textAlign: TextAlign.center, style: text.titleLarge),
              Text('Tap a location to add its unit.',
                  textAlign: TextAlign.center, style: text.bodyMedium),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: BodyMap(placement: placement, onSpotTap: onSpotTap),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(placement.isEmpty ? 'Skip' : 'Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A body outline with a tappable marker and label at each spot.
class BodyMap extends StatelessWidget {
  /// Size of the drawing the coordinates below refer to.
  static const Size _design = Size(300, 440);

  static const Map<BodySpot, Offset> _points = {
    BodySpot.wrist: Offset(92, 224),
    BodySpot.hip: Offset(176, 206),
    BodySpot.ankle: Offset(129, 394),
  };

  /// The hip label sits right of the body; the others left of it.
  static const Set<BodySpot> _labelOnRight = {BodySpot.hip};

  static const double _marker = 40;
  static const double _labelHeight = 64;
  static const double _maxLabelWidth = 116;

  final BodyPlacement placement;
  final void Function(BodySpot spot) onSpotTap;

  const BodyMap({super.key, required this.placement, required this.onSpotTap});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final scale = min(
            box.maxWidth / _design.width, box.maxHeight / _design.height);
        final origin = Offset(
          (box.maxWidth - _design.width * scale) / 2,
          (box.maxHeight - _design.height * scale) / 2,
        );
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _BodyPainter(origin, scale)),
            ),
            for (final spot in BodySpot.values) ...[
              _label(context, spot, origin + _points[spot]! * scale,
                  box.maxWidth),
              _dot(spot, origin + _points[spot]! * scale),
            ],
          ],
        );
      },
    );
  }

  Widget _dot(BodySpot spot, Offset at) {
    final taken = placement.unitAt(spot) != null;
    return Positioned(
      left: at.dx - _marker / 2,
      top: at.dy - _marker / 2,
      width: _marker,
      height: _marker,
      child: Material(
        color: taken ? Brand.teal : Brand.paper,
        shape: const CircleBorder(
            side: BorderSide(color: Brand.navy, width: 2)),
        elevation: 2,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => onSpotTap(spot),
          child: Icon(taken ? Icons.check : Icons.add,
              color: taken ? Brand.paper : Brand.navy),
        ),
      ),
    );
  }

  Widget _label(
      BuildContext context, BodySpot spot, Offset at, double maxWidth) {
    final right = _labelOnRight.contains(spot);
    const gap = _marker / 2 + 6;
    final space = right ? maxWidth - at.dx - gap - 4 : at.dx - gap - 4;
    final width = max(0.0, min(space, _maxLabelWidth));
    final unit = placement.unitAt(spot);
    final text = Theme.of(context).textTheme;
    return Positioned(
      left: right ? at.dx + gap : at.dx - gap - width,
      top: at.dy - _labelHeight / 2,
      width: width,
      height: _labelHeight,
      child: Card(
        key: ValueKey('spot-${spot.name}'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: unit == null ? Brand.line : Brand.teal, width: 2),
        ),
        child: InkWell(
          onTap: () => onSpotTap(spot),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: [
                  Text(spot.label, style: text.titleMedium),
                  Text(unit == null ? 'Tap to add' : 'Unit $unit',
                      style: text.bodySmall),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Front view of a standing figure, drawn in [BodyMap]'s design space.
class _BodyPainter extends CustomPainter {
  final Offset origin;
  final double scale;

  const _BodyPainter(this.origin, this.scale);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);

    const colour = Color(0xFFC9D6E3);
    final fill = Paint()..color = colour;
    Paint limb(double width) => Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Head and neck.
    canvas.drawCircle(const Offset(150, 40), 27, fill);
    canvas.drawLine(const Offset(150, 62), const Offset(150, 84), limb(18));

    // Torso.
    canvas.drawPath(
      Path()
        ..moveTo(122, 80)
        ..quadraticBezierTo(150, 74, 178, 80)
        ..quadraticBezierTo(190, 84, 188, 100)
        ..lineTo(173, 166)
        ..lineTo(182, 214)
        ..quadraticBezierTo(150, 232, 118, 214)
        ..lineTo(127, 166)
        ..lineTo(112, 100)
        ..quadraticBezierTo(110, 84, 122, 80)
        ..close(),
      fill,
    );

    // Arms, legs and feet; the second pass mirrors the first.
    for (final side in [1.0, -1.0]) {
      double x(double left) => 150 - side * (150 - left);
      canvas.drawPath(
        Path()
          ..moveTo(x(118), 92)
          ..lineTo(x(102), 160)
          ..lineTo(x(92), 224),
        limb(19),
      );
      canvas.drawCircle(Offset(x(89), 242), 11, fill);
      canvas.drawPath(
        Path()
          ..moveTo(x(135), 214)
          ..lineTo(x(131), 308)
          ..lineTo(x(129), 398),
        limb(27),
      );
      canvas.drawLine(Offset(x(129), 408), Offset(x(117), 418), limb(17));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      old.origin != origin || old.scale != scale;
}
