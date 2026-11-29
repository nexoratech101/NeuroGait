import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Persists the list of IMU unit IDs (e.g. "NG001") assigned to this phone.
class DeviceStore {
  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,16}$');

  /// Extracts a unit ID from raw QR text. Accepts a bare ID ("NG001") or
  /// the advertised name ("NeuroGait-NG001"). Returns null if invalid.
  static String? parseQr(String raw) {
    var text = raw.trim();
    const prefix = 'NeuroGait-';
    if (text.toLowerCase().startsWith(prefix.toLowerCase())) {
      text = text.substring(prefix.length);
    }
    text = text.toUpperCase();
    return _idPattern.hasMatch(text) ? text : null;
  }

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/devices.json');
  }

  Future<List<String>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      final data = jsonDecode(await f.readAsString());
      return (data as List).whereType<String>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<String> ids) async {
    final f = await _file();
    await f.writeAsString(jsonEncode(ids));
  }
}
