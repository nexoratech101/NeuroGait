import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'packet_parser.dart';

/// GATT UUIDs exposed by firmware/nano33_imu_ble_firmware/nano33_imu_ble_firmware.ino.
/// Keep these in sync if the firmware UUIDs ever change.
class GaitBleUuids {
  static final Guid imuService =
      Guid('19b10000-e8f2-537e-4f6c-d104768a1214');
  static final Guid imuCharacteristic =
      Guid('19b10001-e8f2-537e-4f6c-d104768a1214');

  /// Optional: write 0 to turn the unit's screen off, 1 to turn it on.
  static final Guid screenCharacteristic =
      Guid('19b10003-e8f2-537e-4f6c-d104768a1214');

  /// Optional: write 1 to put the unit to sleep; connecting again wakes it.
  static final Guid sleepCharacteristic =
      Guid('19b10004-e8f2-537e-4f6c-d104768a1214');
}

enum BleConnectionState {
  disconnected,
  scanning,
  connecting,
  connected,
  reconnecting,
}

/// Owns BLE scanning, connecting, and IMU-notification streaming for a
/// single Nano 33 BLE gait-monitor device.
class BleManager {
  /// Unit ID this manager is bound to (e.g. "NG001"), or null for a
  /// generic manager. The unit advertises as `NeuroGait-<ID>`.
  final String? unitId;

  BleManager({this.unitId});

  static String advertisedName(String unitId) => 'NeuroGait-$unitId';

  final _connectionStateController =
      StreamController<BleConnectionState>.broadcast();
  final _imuSampleController = StreamController<ImuSample>.broadcast();

  StreamSubscription<List<int>>? _notifySubscription;
  StreamSubscription<BluetoothConnectionState>? _deviceStateSubscription;

  BluetoothDevice? _device;

  Stream<BleConnectionState> get connectionState =>
      _connectionStateController.stream;
  Stream<ImuSample> get imuSamples => _imuSampleController.stream;
  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.scanResults;

  bool get isConnected => _device != null;

  BluetoothCharacteristic? _screen;
  bool _screenOn = true;

  /// Whether the connected unit's firmware can switch its screen.
  bool get canControlScreen => _screen != null;
  bool get screenOn => _screenOn;

  BluetoothCharacteristic? _sleep;

  /// Whether the connected unit's firmware has a sleep mode.
  bool get canSleep => _sleep != null;

  /// Puts the unit to sleep and releases it. Connecting wakes it again.
  Future<void> sleep() async {
    final control = _sleep;
    if (control == null) throw StateError('This unit has no sleep mode');
    await control.write([1]);
    await disconnect();
  }

  /// Turns the unit's own screen on or off. Throws if that is not possible.
  Future<void> setScreen(bool on) async {
    final screen = _screen;
    if (screen == null) throw StateError('This unit has no screen control');
    await screen.write([on ? 1 : 0]);
    _screenOn = on;
  }

  Future<void> startScan({Duration timeout = const Duration(seconds: 10)}) async {
    _connectionStateController.add(BleConnectionState.scanning);
    await FlutterBluePlus.startScan(
      withServices: [GaitBleUuids.imuService],
      timeout: timeout,
    );
  }

  /// BLE scanning is shared by every unit, so connects run one at a time;
  /// a second scan would otherwise cancel the first.
  static Future<void> _scanQueue = Future<void>.value();

  /// Set while the user wants this unit linked; a dropped link is then
  /// retried until [disconnect] is called.
  bool _wantConnected = false;
  bool _reconnecting = false;

  void _setState(BleConnectionState state) {
    if (!_connectionStateController.isClosed) {
      _connectionStateController.add(state);
    }
  }

  /// Scans for the unit named `NeuroGait-<unitId>` and connects to it.
  /// Throws [TimeoutException] if it is not found in [timeout].
  Future<void> connectToUnit(
      {Duration timeout = const Duration(seconds: 15)}) {
    _setState(BleConnectionState.scanning);
    final run = _scanQueue.then((_) => _scanAndConnect(timeout));
    _scanQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _scanAndConnect(Duration timeout) async {
    final id = unitId;
    if (id == null) throw StateError('BleManager has no unitId');
    final name = advertisedName(id);
    _setState(BleConnectionState.scanning);
    final BluetoothDevice device;
    try {
      await FlutterBluePlus.startScan(withNames: [name], timeout: timeout);
      final results = await FlutterBluePlus.scanResults
          .map((list) => list
              .where((r) =>
                  r.advertisementData.advName == name ||
                  r.device.platformName == name)
              .toList())
          .firstWhere((list) => list.isNotEmpty)
          .timeout(timeout);
      device = results.first.device;
    } on TimeoutException {
      await FlutterBluePlus.stopScan();
      _setState(BleConnectionState.disconnected);
      throw TimeoutException('$name not found nearby');
    } catch (_) {
      _setState(BleConnectionState.disconnected);
      rethrow;
    }
    await connect(device);
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    if (_device == null) {
      _setState(BleConnectionState.disconnected);
    }
  }

  Future<void> connect(BluetoothDevice device) async {
    await stopScan();
    _device = device;
    _wantConnected = true;
    _reconnecting = false;
    _setState(BleConnectionState.connecting);
    try {
      await _openLink(device);
    } catch (_) {
      // Release a half-open link, or the unit stops advertising and
      // cannot be found again.
      _wantConnected = false;
      await _closeLink();
      _setState(BleConnectionState.disconnected);
      rethrow;
    }
  }

  /// Connects, subscribes to IMU notifications and watches for link loss.
  Future<void> _openLink(BluetoothDevice device) async {
    await device.connect(autoConnect: false);
    await device.requestMtu(247);

    final services = await device.discoverServices();
    final service = services.firstWhere(
      (s) => s.uuid == GaitBleUuids.imuService,
      orElse: () => throw StateError(
        'IMU service ${GaitBleUuids.imuService} not found on device',
      ),
    );
    final characteristic = service.characteristics.firstWhere(
      (c) => c.uuid == GaitBleUuids.imuCharacteristic,
      orElse: () => throw StateError(
        'IMU characteristic ${GaitBleUuids.imuCharacteristic} not found',
      ),
    );
    await _notifySubscription?.cancel();
    _notifySubscription = characteristic.onValueReceived.listen((bytes) {
      for (final sample in PacketParser.parse(bytes)) {
        if (!_imuSampleController.isClosed) _imuSampleController.add(sample);
      }
    });
    await characteristic.setNotifyValue(true);
    if (!_wantConnected) throw StateError('Connection cancelled');

    _screen = null;
    _sleep = null;
    for (final c in service.characteristics) {
      if (c.uuid == GaitBleUuids.screenCharacteristic) _screen = c;
      if (c.uuid == GaitBleUuids.sleepCharacteristic) _sleep = c;
    }
    // The unit switches its screen on when the link drops; put it back off.
    if (!_screenOn) {
      try {
        await setScreen(false);
      } catch (_) {
        _screenOn = true;
      }
    }

    _reconnecting = false;
    await _deviceStateSubscription?.cancel();
    _deviceStateSubscription = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        _reconnect(device);
      }
    });
    _setState(BleConnectionState.connected);
  }

  /// Retries a dropped link until it is back or the user disconnects. Any
  /// recording stays open, so samples resume in the same CSV file.
  Future<void> _reconnect(BluetoothDevice device) async {
    if (_reconnecting || !_wantConnected) return;
    _reconnecting = true;
    while (_wantConnected && _reconnecting) {
      _setState(BleConnectionState.reconnecting);
      await Future<void>.delayed(const Duration(seconds: 2));
      // Stop if the user disconnected, or connected afresh, meanwhile.
      if (!_wantConnected || !_reconnecting) break;
      try {
        await _openLink(device);
        return;
      } catch (_) {
        try {
          await device.disconnect();
        } catch (_) {
          // Already gone; try again on the next pass.
        }
      }
    }
    _reconnecting = false;
  }

  Future<void> _closeLink() async {
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    await _deviceStateSubscription?.cancel();
    _deviceStateSubscription = null;
    final device = _device;
    _device = null;
    _screen = null;
    _sleep = null;
    _screenOn = true;
    try {
      await device?.disconnect();
    } catch (_) {
      // Nothing left to release.
    }
  }

  Future<void> disconnect() async {
    _wantConnected = false;
    _reconnecting = false;
    await _closeLink();
    _setState(BleConnectionState.disconnected);
  }

  Future<void> dispose() async {
    await disconnect();
    await _connectionStateController.close();
    await _imuSampleController.close();
  }
}
