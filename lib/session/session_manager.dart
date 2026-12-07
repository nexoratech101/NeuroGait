import 'dart:async';

import '../ble/ble_manager.dart';
import '../ble/packet_parser.dart';
import '../storage/csv_writer.dart';

enum SessionState { idle, recording }

/// Coordinates a single gait-recording session: subscribes to IMU samples
/// from [BleManager] while recording and writes them to a CSV file via
/// [CsvWriter].
class SessionManager {
  final BleManager bleManager;

  /// Unit ID used to prefix this unit's CSV file name (e.g. "NG001").
  final String unitId;

  SessionManager(this.bleManager, {this.unitId = 'unit'});

  /// Where the unit is worn (e.g. "wrist"), added to the CSV file name.
  String? location;

  /// Acceleration magnitude (g) from which a sample counts as unusual
  /// motion, e.g. a fall or hard impact. Ordinary walking at the hip reached
  /// 2.5 to 2.8 g, with single steps up to 3.9 g, so this sits above that.
  static const double motionThresholdG = 4.0;

  static bool isUnusualMotion(double accelMagnitude) =>
      accelMagnitude >= motionThresholdG;

  /// Minimum gap between motion alerts, so a sustained shake doesn't fire
  /// continuously.
  static const Duration motionAlertCooldown = Duration(seconds: 2);

  final _stateController = StreamController<SessionState>.broadcast();
  final _sampleCountController = StreamController<int>.broadcast();
  final _latestSampleController = StreamController<ImuSample>.broadcast();
  final _motionAlertController = StreamController<ImuSample>.broadcast();

  StreamSubscription<ImuSample>? _sampleSubscription;
  CsvWriter? _csvWriter;
  int _sampleCount = 0;
  DateTime? _sessionStart;
  DateTime? _lastMotionAlert;

  Stream<SessionState> get state => _stateController.stream;
  Stream<int> get sampleCount => _sampleCountController.stream;
  Stream<ImuSample> get latestSample => _latestSampleController.stream;

  /// Fires whenever a sample reaches [motionThresholdG], rate-limited by
  /// [motionAlertCooldown].
  Stream<ImuSample> get motionAlerts => _motionAlertController.stream;

  bool get isRecording => _csvWriter != null;

  /// Samples written to the current (or last) recording.
  int get recordedSamples => _sampleCount;

  /// Always emits live IMU samples for on-screen display, regardless of
  /// whether a recording session is active.
  void listenForLiveData() {
    _sampleSubscription ??= bleManager.imuSamples.listen((sample) {
      _latestSampleController.add(sample);
      _checkForUnusualMotion(sample);
      if (isRecording) {
        _csvWriter!.writeSample(sample);
        _sampleCount++;
        _sampleCountController.add(_sampleCount);
      }
    });
  }

  void _checkForUnusualMotion(ImuSample sample) {
    if (!isUnusualMotion(sample.accelMagnitude)) return;

    final now = DateTime.now();
    if (_lastMotionAlert != null &&
        now.difference(_lastMotionAlert!) < motionAlertCooldown) {
      return;
    }
    _lastMotionAlert = now;
    _motionAlertController.add(sample);
  }

  Future<void> startSession({String? sessionName}) async {
    if (isRecording) return;
    _sessionStart = DateTime.now();
    final name = sessionName ?? _defaultSessionName(_sessionStart!);
    _csvWriter = await CsvWriter.create(name);
    _sampleCount = 0;
    _sampleCountController.add(0);
    listenForLiveData();
    _stateController.add(SessionState.recording);
  }

  Future<String?> stopSession() async {
    final writer = _csvWriter;
    if (writer == null) return null;
    _csvWriter = null;
    await writer.close();
    _stateController.add(SessionState.idle);
    return writer.file.path;
  }

  String _defaultSessionName(DateTime start) {
    String pad(int n, [int width = 2]) => n.toString().padLeft(width, '0');
    final place = location == null ? '' : '${location}_';
    return '${unitId}_${place}session_'
        '${start.year}${pad(start.month)}${pad(start.day)}_'
        '${pad(start.hour)}${pad(start.minute)}${pad(start.second)}';
  }

  Future<void> dispose() async {
    await stopSession();
    await _sampleSubscription?.cancel();
    await _stateController.close();
    await _sampleCountController.close();
    await _latestSampleController.close();
    await _motionAlertController.close();
  }
}
