import 'package:flutter/material.dart';

import '../ble/ble_manager.dart';
import 'brand.dart';

/// Empty bottom slot: tap to scan a new unit's QR code.
class AddUnitCard extends StatelessWidget {
  static const double _minHeight = 150;

  final VoidCallback onTap;

  const AddUnitCard({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).dividerColor, width: 1.5),
      ),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minHeight),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_circle_outline, size: 36, color: scheme.primary),
                const SizedBox(height: 8),
                Text('Add unit',
                    textAlign: TextAlign.center, style: text.titleSmall),
                Text('Scan QR',
                    textAlign: TextAlign.center, style: text.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact card for one unit, narrow enough for three side by side.
class UnitCard extends StatelessWidget {
  final String unitId;

  /// Where the unit is worn, or null.
  final String? location;
  final Color color;
  final BleConnectionState state;
  final bool recording;
  final int samples;

  /// Put to sleep from this app and not yet woken.
  final bool asleep;

  /// A short warning shown in red, or null.
  final String? problem;
  final bool saved;

  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onRecord;
  final VoidCallback onStop;
  final VoidCallback onRemove;

  /// Opens this unit's settings, from the gear or by tapping the tile.
  final VoidCallback? onSettings;

  const UnitCard({
    super.key,
    required this.unitId,
    required this.color,
    required this.state,
    required this.recording,
    required this.samples,
    required this.onConnect,
    required this.onDisconnect,
    required this.onRecord,
    required this.onStop,
    required this.onRemove,
    this.onSettings,
    this.location,
    this.asleep = false,
    this.problem,
    this.saved = false,
  });

  String get _status => switch (state) {
        BleConnectionState.disconnected =>
          asleep ? 'Asleep' : 'Ready to connect',
        BleConnectionState.scanning => 'Searching...',
        BleConnectionState.connecting => 'Connecting...',
        BleConnectionState.connected => 'Connected',
        BleConnectionState.reconnecting => 'Reconnecting...',
      };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final connected = state == BleConnectionState.connected;
    final linked = connected || state == BleConnectionState.reconnecting;
    final busy = state == BleConnectionState.scanning ||
        state == BleConnectionState.connecting;

    final detail = problem ??
        (recording
            ? '$samples samples'
            : saved
                ? 'CSV saved'
                : '');

    final String label;
    final VoidCallback? action;
    if (recording) {
      label = 'Stop';
      action = onStop;
    } else if (linked) {
      label = 'Record';
      action = connected ? onRecord : null;
    } else {
      label = asleep ? 'Wake' : 'Connect';
      action = busy ? null : onConnect;
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: linked ? color : Theme.of(context).dividerColor,
          width: linked ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onSettings,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.circle, size: 10, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(unitId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium),
                ),
              ],
            ),
            if (location != null)
              Text(location!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge?.copyWith(color: Brand.tealInk)),
            Text(_status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall),
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(
                  color: problem == null ? null : Colors.red),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: action,
                style: FilledButton.styleFrom(
                  backgroundColor: recording ? Brand.alert : null,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (onSettings != null)
                  IconButton(
                    tooltip: 'Settings for $unitId',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: onSettings,
                  ),
                if (linked)
                  IconButton(
                    tooltip: 'Disconnect $unitId',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.link_off),
                    onPressed: onDisconnect,
                  )
                else
                  IconButton(
                    tooltip: 'Remove $unitId',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy || recording ? null : onRemove,
                  ),
              ],
            ),
          ],
          ),
        ),
      ),
    );
  }
}
