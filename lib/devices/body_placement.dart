import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Places on the body where a unit can be worn.
enum BodySpot {
  wrist('Wrist'),
  hip('Hip'),
  ankle('Ankle');

  const BodySpot(this.label);
  final String label;
}

/// Which unit is worn where. A unit sits at one spot and a spot holds one
/// unit.
class BodyPlacement extends ChangeNotifier {
  final Map<BodySpot, String> _units = {};

  bool get isEmpty => _units.isEmpty;

  String? unitAt(BodySpot spot) => _units[spot];

  BodySpot? spotOf(String unitId) {
    for (final entry in _units.entries) {
      if (entry.value == unitId) return entry.key;
    }
    return null;
  }

  /// Puts [unitId] at [spot], taking it from wherever it was before.
  void assign(BodySpot spot, String unitId) {
    _units.removeWhere((_, id) => id == unitId);
    _units[spot] = unitId;
    notifyListeners();
  }

  void clear(BodySpot spot) {
    if (_units.remove(spot) != null) notifyListeners();
  }

  void removeUnit(String unitId) {
    final spot = spotOf(unitId);
    if (spot != null) clear(spot);
  }

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/body_spots.json');
  }

  Future<void> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as Map;
      for (final spot in BodySpot.values) {
        final id = data[spot.name];
        if (id is String) _units[spot] = id;
      }
      notifyListeners();
    } catch (_) {
      // A damaged file only means the spots have to be chosen again.
    }
  }

  Future<void> save() async {
    final file = await _file();
    await file.writeAsString(jsonEncode(
        {for (final entry in _units.entries) entry.key.name: entry.value}));
  }
}
