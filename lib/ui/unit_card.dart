import 'package:flutter/material.dart';

import '../ble/ble_manager.dart';
import 'brand.dart';

/// Compact card for one unit, narrow enough for three side by side.
class UnitCard extends StatelessWidget {
  final String unitId;
  final Color color;
  final BleConnectionState state;
  final bool recording;
  final int samples;

  /// A short warning shown in red, or null.
  final String? problem;
  final bool saved;

  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onRecord;
  final VoidCallback onStop;
  final VoidCallback onRemove;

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
    this.problem,
    this.saved = false,
  });

  String get _status => switch (state) {
        BleConnectionState.disconnected => 'Not connected',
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
      label = 'Connect';
      action = busy ? null : onConnect;
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: linked ? color : Theme.of(context).dividerColor,
          width: linked ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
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
            if (linked)
              IconButton(
                tooltip: 'Disconnect $unitId',
                icon: const Icon(Icons.link_off),
                onPressed: onDisconnect,
              )
            else
              IconButton(
                tooltip: 'Remove $unitId',
                icon: const Icon(Icons.delete_outline),
                onPressed: busy || recording ? null : onRemove,
              ),
          ],
        ),
      ),
    );
  }
}
