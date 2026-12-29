import 'package:flutter/services.dart';

/// The few window commands the app needs, handled in
/// windows/runner/flutter_window.cpp.
class WindowControl {
  static const _channel = MethodChannel('gaming_center_pos/window');

  static Future<void> minimize() => _channel.invokeMethod<void>('minimize');

  static Future<void> setFullScreen(bool value) =>
      _channel.invokeMethod<void>('setFullScreen', value);

  /// Closes the window exactly like Alt+F4, so the exit question is asked
  /// first. `exitApplication` is not used: on Windows it ends the message loop
  /// while the window still exists, and the engine crashes.
  static Future<void> requestClose() => _channel.invokeMethod<void>('close');
}
