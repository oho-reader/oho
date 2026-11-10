import 'package:flutter/services.dart';

/// Native task-switcher protection, separate from device authentication.
class AppPrivacy {
  static const _channel = MethodChannel('oho/app_privacy');

  Future<bool> isEnabled() async =>
      (await _channel.invokeMethod<bool>('isEnabled'))!;

  Future<void> setEnabled(bool enabled) =>
      _channel.invokeMethod<void>('setEnabled', enabled);

  /// Remove the native cover only after Flutter has painted its safe surface.
  Future<void> reveal() => _channel.invokeMethod<void>('reveal');
}
