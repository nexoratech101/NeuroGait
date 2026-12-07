import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:vibration/vibration.dart';

import '../ble/ble_manager.dart';
import '../devices/body_placement.dart';
import '../devices/device_store.dart';
import '../devices/unit_controller.dart';
import '../platform/phone.dart';
import 'body_setup_screen.dart';
import 'brand.dart';
import 'scan_screen.dart';
import 'session_screen.dart';
import 'unit_alerts.dart';
import 'unit_card.dart';
import 'unit_dashboard.dart';
import 'unit_plot.dart';
import 'unit_settings_sheet.dart';

/// Dashboard for the IMU units assigned to this phone: a live plot for every
/// connected unit, with the unit cards along the bottom. Units are added by
/// scanning the QR code on each device; each connects over BLE as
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
  final Set<String> _asleep = {};
  static const int _slots = 3;

  final AlertCenter _alerts = AlertCenter();
  final BodyPlacement _placement = BodyPlacement();
  final Map<String, StreamSubscription<Object>> _motionSubs = {};
  final Map<String, StreamSubscription<Object>> _recordingSubs = {};
  bool _keptRunning = false;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  bool _canVibrate = false;
  Timer? _ticker;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _alerts.addListener(_onAlertsChanged);
    Vibration.hasVibrator().then((has) => _canVibrate = has == true);
    _adapterSub = FlutterBluePlus.adapterState.listen((state) {
      if (state == BluetoothAdapterState.off) {
        _alerts.raise(const UnitAlert(
            AlertKind.bluetooth, 'Bluetooth is off. Turn it on to connect.'));
      } else if (state == BluetoothAdapterState.on) {
        _alerts.clear(null, AlertKind.bluetooth);
      }
    });
    _placement.addListener(_onPlacementChanged);
    _load();
  }

  Future<void> _load() async {
    final ids = await _store.load();
    await _placement.load();
    if (!mounted) return;
    for (final id in ids) {
      _register(id);
    }
    _onPlacementChanged();
    setState(() => _loaded = true);
    // Start on the body map; Skip or Continue leads back here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openBodyMap();
    });
  }

  /// Keeps each recording's file name in step with where the unit is worn.
  void _onPlacementChanged() {
    for (final entry in _units.entries) {
      entry.value.session.location = _placement.spotOf(entry.key)?.name;
    }
    if (mounted) setState(() {});
  }

  Future<void> _openBodyMap() {
    return Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) =>
          BodySetupScreen(placement: _placement, onSpotTap: _tapSpot),
    ));
  }

  Future<void> _tapSpot(BodySpot spot) async {
    final current = _placement.unitAt(spot);
    final free = [
      for (final id in _units.keys)
        if (_placement.spotOf(id) == null) id,
    ];
    // With nothing to choose between, go straight to the camera.
    var choice = const SpotChoice.scan();
    if (current != null || free.isNotEmpty) {
      final picked = await showSpotChoices(context,
          spot: spot, current: current, freeUnits: free);
      if (picked == null) return;
      choice = picked;
    }
    if (!mounted) return;

    var id = choice.unitId;
    if (choice.scan) {
      id = await _scanUnit();
      if (id == null || !mounted) return;
      if (!_units.containsKey(id)) {
        _register(id);
        await _persist();
      }
    }
    if (id == null) {
      _placement.clear(spot);
    } else {
      _placement.assign(spot, id);
    }
    await _placement.save();
  }

  void _register(String id) {
    if (_units.containsKey(id)) return;
    final unit = UnitController(id);
    _units[id] = unit;
    _states[id] = BleConnectionState.disconnected;
    _subs[id] = unit.ble.connectionState.listen((s) {
      if (!mounted) return;
      _alertOnStateChange(id, _states[id], s);
      setState(() => _states[id] = s);
    });
    _motionSubs[id] = unit.session.motionAlerts.listen((sample) {
      _alerts.raise(
        UnitAlert(
          AlertKind.motion,
          'Unusual motion detected '
          '(${sample.accelMagnitude.toStringAsFixed(1)} g)',
          unitId: id,
        ),
        expiresAfter: const Duration(seconds: 6),
      );
      // The detail screen vibrates itself when it is the one on top.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _buzz();
    });
    // Recording can be started here or on the detail screen.
    _recordingSubs[id] = unit.session.state.listen((_) => _syncKeepRunning());
  }

  void _syncKeepRunning() {
    final recording = _units.values.any((u) => u.session.isRecording);
    if (recording == _keptRunning) return;
    _keptRunning = recording;
    Phone.keepRunning(recording);
  }

  void _onAlertsChanged() {
    if (mounted) setState(() {});
  }

  void _buzz() {
    if (_canVibrate) Vibration.vibrate(duration: 400);
  }

  void _alertOnStateChange(
      String id, BleConnectionState? before, BleConnectionState now) {
    switch (now) {
      case BleConnectionState.reconnecting:
        if (before != BleConnectionState.reconnecting) {
          _alerts.clear(id, AlertKind.noData);
          _alerts.raise(UnitAlert(
              AlertKind.linkLost, 'Connection lost. Reconnecting...',
              unitId: id));
          _buzz();
        }
      case BleConnectionState.connected:
        _asleep.remove(id);
        // Judge "no data" afresh, so a silent link is reported again.
        _stalled.remove(id);
        _lastCounts.remove(id);
        _alerts.clear(id, AlertKind.linkLost);
        _alerts.clear(id, AlertKind.connect);
      case BleConnectionState.disconnected:
        _alerts.clear(id, AlertKind.linkLost);
        _alerts.clear(id, AlertKind.noData);
      case BleConnectionState.scanning:
        _alerts.clear(id, AlertKind.connect);
      case BleConnectionState.connecting:
        break;
    }
  }

  String _describeError(Object error) {
    if (error is TimeoutException) {
      return 'Not found. Check it is powered on and nearby.';
    }
    final text = '$error';
    if (text.toLowerCase().contains('adapter')) {
      return 'Bluetooth is off. Turn it on and try again.';
    }
    return 'Connect failed: $text';
  }

  /// Refreshes sample counts and flags recordings that receive no data.
  void _tick() {
    var changed = false;
    for (final entry in _units.entries) {
      final session = entry.value.session;
      if (!session.isRecording) {
        changed = _stalled.remove(entry.key) || changed;
        _alerts.clear(entry.key, AlertKind.noData);
        _lastCounts.remove(entry.key);
        continue;
      }
      final count = session.recordedSamples;
      if (_lastCounts[entry.key] == count) {
        if (_stalled.add(entry.key) &&
            _states[entry.key] == BleConnectionState.connected) {
          _alerts.raise(UnitAlert(
              AlertKind.noData, 'Recording, but no data is arriving.',
              unitId: entry.key));
          _buzz();
        }
      } else {
        _stalled.remove(entry.key);
        _alerts.clear(entry.key, AlertKind.noData);
      }
      _lastCounts[entry.key] = count;
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  Future<void> _persist() => _store.save(_units.keys.toList());

  /// Reads a unit ID from its QR code, or returns null.
  Future<String?> _scanUnit() async {
    final cameraStatus = await Permission.camera.request();
    if (!cameraStatus.isGranted) {
      _snack('Camera permission is required to scan the QR code.');
      return null;
    }
    if (!mounted) return null;
    return Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
  }

  Future<void> _addUnit() async {
    final id = await _scanUnit();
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
    await _motionSubs.remove(id)?.cancel();
    await _recordingSubs.remove(id)?.cancel();
    _alerts.clearUnit(id);
    _asleep.remove(id);
    _placement.removeUnit(id);
    await _placement.save();
    _states.remove(id);
    _errors.remove(id);
    _savedFiles.remove(id);
    if (mounted) setState(() {});
    await unit?.dispose();
    _syncKeepRunning();
    await _persist();
  }

  Future<bool> _requestPermissions() async {
    final sdk = await Phone.sdkInt();
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      // Only Android 11 and older need location to scan. Asking newer phones
      // risks "Only this time", and Android closes the app when that ends.
      if (sdk != null && sdk < 31) Permission.locationWhenInUse,
    ].request();
    return statuses.values.every((s) => s.isGranted || s.isLimited);
  }

  Future<void> _connect(String id) async {
    final unit = _units[id];
    if (unit == null) return;
    if (!await _requestPermissions()) {
      _snack('Allow Nearby devices (Bluetooth) to connect.');
      return;
    }
    if (mounted) setState(() => _errors.remove(id));
    try {
      await unit.ble.connectToUnit();
      unit.session.listenForLiveData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _errors[id] = 'Connect failed');
      _alerts.raise(
          UnitAlert(AlertKind.connect, _describeError(e), unitId: id));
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
    _adapterSub?.cancel();
    for (final s in _motionSubs.values) {
      s.cancel();
    }
    for (final s in _recordingSubs.values) {
      s.cancel();
    }
    if (_keptRunning) Phone.keepRunning(false);
    _alerts.removeListener(_onAlertsChanged);
    _alerts.dispose();
    _placement.removeListener(_onPlacementChanged);
    _placement.dispose();
    for (final s in _subs.values) {
      s.cancel();
    }
    for (final u in _units.values) {
      u.dispose();
    }
    super.dispose();
  }

  Future<void> _openDetail(String id) async {
    final unit = _units[id];
    if (unit == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            SessionScreen(unitId: id, sessionManager: unit.session),
      ),
    );
    // Recording may have been started or stopped on that screen.
    if (mounted) setState(() {});
  }

  Future<void> _openSettings(String id) async {
    final unit = _units[id];
    if (unit == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => UnitSettingsSheet(
        unitId: id,
        connected: _states[id] == BleConnectionState.connected,
        canControlScreen: unit.ble.canControlScreen,
        screenOn: unit.ble.screenOn,
        spot: _placement.spotOf(id),
        onScreenChanged: (on) async {
          try {
            await unit.ble.setScreen(on);
            return true;
          } catch (_) {
            return false;
          }
        },
        canSleep: unit.ble.canSleep,
        onSleep: () async {
          try {
            await _stopRecording(id);
            await unit.ble.sleep();
            if (mounted) setState(() => _asleep.add(id));
            return true;
          } catch (_) {
            return false;
          }
        },
        onSpotChanged: (spot) {
          if (spot == null) {
            _placement.removeUnit(id);
          } else {
            _placement.assign(spot, id);
          }
          _placement.save();
        },
      ),
    );
  }

  bool _showsPlot(String id) {
    final state = _states[id];
    return state == BleConnectionState.connected ||
        state == BleConnectionState.reconnecting ||
        (_units[id]?.session.isRecording ?? false);
  }

  Widget _toolbar() {
    final anyConnected =
        _states.values.any((s) => s == BleConnectionState.connected);
    final anyRecording = _units.values.any((u) => u.session.isRecording);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: _units.isEmpty ? null : _connectAll,
          icon: const Icon(Icons.bluetooth),
          label: const Text('Connect all'),
        ),
        if (anyRecording)
          FilledButton.icon(
            onPressed: _stopAll,
            style: FilledButton.styleFrom(backgroundColor: Brand.alert),
            icon: const Icon(Icons.stop),
            label: const Text('Stop all'),
          )
        else
          FilledButton.icon(
            onPressed: anyConnected ? _startAll : null,
            icon: const Icon(Icons.fiber_manual_record),
            label: const Text('Record all'),
          ),
        if (_savedFiles.isNotEmpty && !anyRecording)
          OutlinedButton.icon(
            onPressed: _shareAll,
            icon: const Icon(Icons.share),
            label: const Text('Share CSVs'),
          ),
      ],
    );
  }

  Widget _dashboard() {
    final ids = _units.keys.toList();
    Color colorOf(String id) =>
        Brand.unitColors[ids.indexOf(id) % Brand.unitColors.length];

    return UnitDashboard(
      toolbar: _toolbar(),
      alerts: AlertList(
        alerts: _alerts.alerts,
        onDismiss: (alert) => _alerts.clear(alert.unitId, alert.kind),
      ),
      plots: [
        for (final id in ids.where(_showsPlot))
          UnitPlot(
            key: ValueKey('plot-$id'),
            unitId: id,
            location: _placement.spotOf(id)?.label,
            color: colorOf(id),
            samples: _units[id]!.session.latestSample,
            onTap: () => _openDetail(id),
          ),
      ],
      cards: [
        for (final id in ids)
          UnitCard(
            key: ValueKey('card-$id'),
            unitId: id,
            location: _placement.spotOf(id)?.label,
            asleep: _asleep.contains(id),
            color: colorOf(id),
            state: _states[id] ?? BleConnectionState.disconnected,
            recording: _units[id]!.session.isRecording,
            samples: _units[id]!.session.recordedSamples,
            problem: _stalled.contains(id) ? 'No data' : _errors[id],
            saved: _savedFiles.containsKey(id),
            onConnect: () => _connect(id),
            onDisconnect: () => _disconnect(id),
            onRecord: () => _startRecording(id),
            onStop: () => _stopRecording(id),
            onRemove: () => _removeUnit(id),
            onSettings: () => _openSettings(id),
          ),
        // Always three tiles: empty ones offer to add a unit.
        for (var slot = ids.length; slot < _slots; slot++)
          AddUnitCard(key: ValueKey('add-$slot'), onTap: _addUnit),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const BrandTitle(),
        actions: [
          TextButton.icon(
            onPressed: _loaded ? _openBodyMap : null,
            icon: const Icon(Icons.accessibility_new),
            label: const Text('Body map'),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _dashboard(),
    );
  }
}
