import 'package:flutter/services.dart';

/// The few things only the Android side can do (see MainActivity.kt).
class Phone {
  static const MethodChannel _channel = MethodChannel('trillium/phone');

  /// Android API level, or null elsewhere.
  static Future<int?> sdkInt() async {
    try {
      return await _channel.invokeMethod<int>('sdkInt');
    } on MissingPluginException {
      return null;
    }
  }

  /// Keeps the app running with the screen off or another app in front, for
  /// as long as something is recording. Turn it on while the app is visible.
  static Future<void> keepRunning(bool on) async {
    try {
      await _channel.invokeMethod<void>('keepRunning', on);
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // Recording still works while the app stays open.
    }
  }
}
