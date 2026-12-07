import 'dart:async';

import 'package:flutter/material.dart';

import 'brand.dart';

enum AlertKind { bluetooth, connect, linkLost, noData, motion }

class UnitAlert {
  /// Unit the alert is about, or null for a phone-wide problem.
  final String? unitId;
  final AlertKind kind;
  final String message;

  const UnitAlert(this.kind, this.message, {this.unitId});

  String get text => unitId == null ? message : '$unitId: $message';
}

/// Active alerts, one per unit and kind, newest first.
class AlertCenter extends ChangeNotifier {
  final Map<String, UnitAlert> _alerts = {};
  final Map<String, Timer> _timers = {};

  List<UnitAlert> get alerts => _alerts.values.toList().reversed.toList();

  static String _key(String? unitId, AlertKind kind) => '$unitId/${kind.name}';

  /// Shows [alert]. With [expiresAfter] it also removes itself.
  void raise(UnitAlert alert, {Duration? expiresAfter}) {
    final key = _key(alert.unitId, alert.kind);
    _timers.remove(key)?.cancel();
    _alerts.remove(key); // re-insert so it counts as the newest
    _alerts[key] = alert;
    if (expiresAfter != null) {
      _timers[key] = Timer(expiresAfter, () => clear(alert.unitId, alert.kind));
    }
    notifyListeners();
  }

  void clear(String? unitId, AlertKind kind) {
    final key = _key(unitId, kind);
    _timers.remove(key)?.cancel();
    if (_alerts.remove(key) != null) notifyListeners();
  }

  void clearUnit(String unitId) {
    for (final kind in AlertKind.values) {
      clear(unitId, kind);
    }
  }

  @override
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    super.dispose();
  }
}

/// Alert banners for the main screen. Only the newest few are listed so the
/// plots keep their space.
class AlertList extends StatelessWidget {
  static const int _maxShown = 2;

  final List<UnitAlert> alerts;
  final void Function(UnitAlert alert) onDismiss;

  const AlertList({super.key, required this.alerts, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    if (alerts.isEmpty) return const SizedBox.shrink();
    final hidden = alerts.length - _maxShown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final alert in alerts.take(_maxShown)) _banner(context, alert),
        if (hidden > 0)
          Text(
            '+ $hidden more',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  Widget _banner(BuildContext context, UnitAlert alert) {
    final motion = alert.kind == AlertKind.motion;
    final accent = motion ? const Color(0xFF8A5300) : Brand.alert;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: motion ? const Color(0xFFFFF0D6) : const Color(0xFFFDE7E7),
        border: Border.all(color: accent),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(motion ? Icons.warning_amber_rounded : Icons.error_outline,
              color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              alert.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: accent, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 18, color: accent),
            onPressed: () => onDismiss(alert),
          ),
        ],
      ),
    );
  }
}
