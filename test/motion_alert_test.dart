import 'package:flutter_test/flutter_test.dart';

import 'package:gait_app/session/session_manager.dart';

void main() {
  test('walking does not raise the motion alert, a hard impact does', () {
    // Levels seen in a recorded walk with the unit at the hip.
    for (final walking in [0.3, 1.06, 2.17, 2.82, 3.86]) {
      expect(SessionManager.isUnusualMotion(walking), isFalse);
    }
    expect(SessionManager.isUnusualMotion(4.0), isTrue);
    expect(SessionManager.isUnusualMotion(6.5), isTrue);
  });
}
