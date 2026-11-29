import '../ble/ble_manager.dart';
import '../session/session_manager.dart';

/// One IMU unit: its BLE link and its own recording session (own CSV file).
class UnitController {
  final String id;
  final BleManager ble;
  final SessionManager session;

  UnitController._(this.id, this.ble)
      : session = SessionManager(ble, unitId: id);

  factory UnitController(String id) =>
      UnitController._(id, BleManager(unitId: id));

  Future<void> dispose() async {
    await session.dispose();
    await ble.dispose();
  }
}
