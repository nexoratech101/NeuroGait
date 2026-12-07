import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../ble/ble_manager.dart';
import '../devices/device_store.dart';
import '../devices/unit_controller.dart';
import 'scan_screen.dart';
import 'session_screen.dart';

/// Lists the IMU units assigned to this phone. Units are added by scanning
/// the QR code on each device; each connects over BLE as
/// `NeuroGait-<ID>` and records its own CSV file.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final DeviceStore _store = DeviceStore();
  final Map<String, UnitController> _units = {};
  final Map<String, BleConnectionState> _states = {};
  final Map<String, StreamSubscription<BleConnectionState>> _subs = {};
  final Map<String, String> _errors = {};
  final Map<String, String> _savedFiles = {};
  final Map<String, int> _lastCounts = {};
  final Set<String> _stalled = {};
  Timer? _ticker;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _store.load().then((ids) {
      for (final id in ids) {
        _register(id);
      }
      if (mounted) setState(() => _loaded = true);
    });
  }

  void _register(String id) {
    if (_units.containsKey(id)) return;
    final unit = UnitController(id);
    _units[id] = unit;
    _states[id] = BleConnectionState.disconnected;
    _subs[id] = unit.ble.connectionState.listen((s) {
      if (mounted) setState(() => _states[id] = s);
    });
  }

  /// Refreshes sample counts and flags recordings that receive no data.
  void _tick() {
    var changed = false;
    for (final entry in _units.entries) {
      final session = entry.value.session;
      if (!session.isRecording) {
        changed = _stalled.remove(entry.key) || changed;
        _lastCounts.remove(entry.key);
        continue;
      }
      final count = session.recordedSamples;
      if (_lastCounts[entry.key] == count) {
        _stalled.add(entry.key);
      } else {
        _stalled.remove(entry.key);
      }
      _lastCounts[entry.key] = count;
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  Future<void> _persist() => _store.save(_units.keys.toList());

  Future<void> _addUnit() async {
    final cameraStatus = await Permission.camera.request();
    if (!cameraStatus.isGranted) {
      _snack('Camera permission is required to scan the QR code.');
      return;
    }
    if (!mounted) return;
    final id = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (id == null) return;
    if (_units.containsKey(id)) {
      _snack('$id is already added.');
      return;
    }
    setState(() => _register(id));
    await _persist();
  }

  Future<void> _removeUnit(String id) async {
    final unit = _units.remove(id);
    await _subs.remove(id)?.cancel();
    _states.remove(id);
    _errors.remove(id);
    _savedFiles.remove(id);
    if (mounted) setState(() {});
    await unit?.dispose();
    await _persist();
  }

  Future<bool> _requestPermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    return statuses.values.every((s) => s.isGranted || s.isLimited);
  }

  Future<void> _connect(String id) async {
    final unit = _units[id];
    if (unit == null) return;
    if (!await _requestPermissions()) {
      _snack('Bluetooth/location permissions are required.');
      return;
    }
    if (mounted) setState(() => _errors.remove(id));
    try {
      await unit.ble.connectToUnit();
      unit.session.listenForLiveData();
    } catch (e) {
      if (mounted) setState(() => _errors[id] = 'Connect failed: $e');
    }
  }

  /// Connects units one at a time; BLE scanning is a shared resource.
  Future<void> _connectAll() async {
    for (final id in _units.keys.toList()) {
      final state = _states[id];
      if (state == BleConnectionState.connected ||
          state == BleConnectionState.reconnecting) {
        continue;
      }
      await _connect(id);
    }
  }

  Future<void> _disconnect(String id) async {
    final unit = _units[id];
    if (unit == null) return;
    await _stopRecording(id);
    await unit.ble.disconnect();
  }

  Future<void> _startRecording(String id) async {
    final unit = _units[id];
    if (unit == null || unit.session.isRecording) return;
    setState(() => _savedFiles.remove(id));
    _lastCounts.remove(id);
    await unit.session.startSession();
    if (mounted) setState(() {});
  }

  Future<void> _stopRecording(String id) async {
    final unit = _units[id];
    if (unit == null || !unit.session.isRecording) return;
    final path = await unit.session.stopSession();
    if (mounted && path != null) setState(() => _savedFiles[id] = path);
  }

  Future<void> _startAll() async {
    for (final id in _units.keys.toList()) {
      if (_states[id] == BleConnectionState.connected) {
        await _startRecording(id);
      }
    }
  }

  Future<void> _stopAll() async {
    for (final id in _units.keys.toList()) {
      await _stopRecording(id);
    }
  }

  Future<void> _shareAll() async {
    final files = _savedFiles.values.map((p) => XFile(p)).toList();
    if (files.isNotEmpty) await Share.shareXFiles(files);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _ticker?.cancel();
    for (final s in _subs.values) {
      s.cancel();
    }
    for (final u in _units.values) {
      u.dispose();
    }
    super.dispose();
  }

  String _label(BleConnectionState s) => switch (s) {
        BleConnectionState.disconnected => 'Disconnected',
        BleConnectionState.scanning => 'Searching...',
        BleConnectionState.connecting => 'Connecting...',
        BleConnectionState.connected => 'Connected',
        BleConnectionState.reconnecting => 'Link lost, reconnecting...',
      };

  Widget _unitCard(String id) {
    final unit = _units[id]!;
    final state = _states[id] ?? BleConnectionState.disconnected;
    final connected = state == BleConnectionState.connected;
    final busy = state == BleConnectionState.scanning ||
        state == BleConnectionState.connecting;
    final recording = unit.session.isRecording;
    final linked = connected || state == BleConnectionState.reconnecting;
    final status = recording
        ? '${_label(state)} - recording, ${unit.session.recordedSamples} samples'
        : _label(state);
    final error = _errors[id];
    final saved = _savedFiles[id];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.sensors,
                    color: connected ? Colors.teal : Colors.grey),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(id, style: Theme.of(context).textTheme.titleMedium),
                      Text(status,
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _removeUnit(id),
                ),
              ],
            ),
            if (_stalled.contains(id))
              const Text('No data arriving from this unit.',
                  style: TextStyle(color: Colors.red)),
            if (error != null)
              Text(error, style: const TextStyle(color: Colors.red)),
            if (saved != null)
              Text('Saved: ${saved.split(RegExp(r'[\\/]')).last}',
                  style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (!linked)
                  FilledButton.icon(
                    onPressed: busy ? null : () => _connect(id),
                    icon: const Icon(Icons.bluetooth_searching),
                    label: Text(busy ? 'Working...' : 'Connect'),
                  ),
                if (linked || recording)
                  FilledButton.icon(
                    onPressed: recording
                        ? () => _stopRecording(id)
                        : connected
                            ? () => _startRecording(id)
                            : null,
                    style: recording
                        ? FilledButton.styleFrom(backgroundColor: Colors.red)
                        : null,
                    icon: Icon(
                        recording ? Icons.stop : Icons.fiber_manual_record),
                    label: Text(recording ? 'Stop' : 'Record'),
                  ),
                if (linked) ...[
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SessionScreen(
                            unitId: id, sessionManager: unit.session),
                      ),
                    ),
                    icon: const Icon(Icons.show_chart),
                    label: const Text('Live'),
                  ),
                  TextButton(
                    onPressed: () => _disconnect(id),
                    child: const Text('Disconnect'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ids = _units.keys.toList();
    final anyConnected =
        _states.values.any((s) => s == BleConnectionState.connected);
    final anyRecording = _units.values.any((u) => u.session.isRecording);
    return Scaffold(
      appBar: AppBar(title: const Text('NeuroGait units')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addUnit,
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Add unit'),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ids.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No units yet. Tap "Add unit" and scan the QR code on an IMU device.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _connectAll,
                          icon: const Icon(Icons.bluetooth),
                          label: const Text('Connect all'),
                        ),
                        OutlinedButton.icon(
                          onPressed:
                              anyConnected && !anyRecording ? _startAll : null,
                          icon: const Icon(Icons.fiber_manual_record),
                          label: const Text('Record all'),
                        ),
                        OutlinedButton.icon(
                          onPressed: anyRecording ? _stopAll : null,
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop all'),
                        ),
                        if (_savedFiles.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: _shareAll,
                            icon: const Icon(Icons.share),
                            label: const Text('Share CSVs'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final id in ids) _unitCard(id),
                  ],
                ),
    );
  }
}
