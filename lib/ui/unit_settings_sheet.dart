import 'package:flutter/material.dart';

import '../devices/body_placement.dart';

/// Settings for one unit, opened from its tile.
class UnitSettingsSheet extends StatefulWidget {
  final String unitId;
  final bool connected;

  /// False when the unit's firmware is too old to switch its screen.
  final bool canControlScreen;
  final bool screenOn;
  final BodySpot? spot;

  /// Returns false if the unit did not accept the change.
  final Future<bool> Function(bool on) onScreenChanged;
  final void Function(BodySpot? spot) onSpotChanged;

  const UnitSettingsSheet({
    super.key,
    required this.unitId,
    required this.connected,
    required this.canControlScreen,
    required this.screenOn,
    required this.spot,
    required this.onScreenChanged,
    required this.onSpotChanged,
  });

  @override
  State<UnitSettingsSheet> createState() => _UnitSettingsSheetState();
}

class _UnitSettingsSheetState extends State<UnitSettingsSheet> {
  late bool _screenOn = widget.screenOn;
  late BodySpot? _spot = widget.spot;
  bool _sending = false;
  bool _failed = false;

  Future<void> _setScreen(bool on) async {
    setState(() {
      _sending = true;
      _failed = false;
    });
    final ok = await widget.onScreenChanged(on);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _failed = !ok;
      if (ok) _screenOn = on;
    });
  }

  void _setSpot(BodySpot? spot) {
    setState(() => _spot = spot);
    widget.onSpotChanged(spot);
  }

  String get _screenHint {
    if (!widget.connected) return 'Connect the unit to change this.';
    if (!widget.canControlScreen) {
      return "Update this unit's firmware to use this.";
    }
    if (_failed) return 'Could not change the screen. Try again.';
    return _screenOn
        ? 'Turn off to save battery.'
        : 'Off. It comes back on if the unit disconnects.';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final usable = widget.connected && widget.canControlScreen;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Unit ${widget.unitId}', style: text.titleLarge),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Unit screen'),
              subtitle: Text(_screenHint),
              value: !usable || _screenOn,
              onChanged: usable && !_sending ? _setScreen : null,
            ),
            const SizedBox(height: 8),
            Text('Worn on', style: text.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final spot in BodySpot.values)
                  ChoiceChip(
                    label: Text(spot.label),
                    selected: _spot == spot,
                    onSelected: (on) => _setSpot(on ? spot : null),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
