import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:oho/data/services/app_privacy.dart';

/// Owns the device-local lock preference and authenticated access to the app.
class AppLockRepository extends ChangeNotifier {
  AppLockRepository._(this._authentication, this.privacy);
  final LocalAuthentication _authentication;
  final AppPrivacy privacy;
  bool _enabled = false;
  bool _locked = false;
  bool _busy = false;
  bool _backgrounded = false;
  bool _disposed = false;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();

  bool get enabled => _enabled;
  bool get locked => _locked;
  bool get busy => _busy;
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  static Future<AppLockRepository> load({
    required LocalAuthentication authentication,
    required AppPrivacy privacy,
  }) async {
    final model = AppLockRepository._(authentication, privacy);
    // Native snapshot protection and Flutter use the same persisted flag.
    // Read failures must not silently disable an existing lock.
    model._enabled = await privacy.isEnabled();
    model._locked = model._enabled;
    return model;
  }

  Future<void> setEnabled(bool value) async {
    if (value == _enabled) return;
    await _authenticate(
      value ? '验证身份以开启 Oho 应用锁' : '验证身份以关闭 Oho 应用锁',
      () async {
        final write = privacy.setEnabled(value);
        _pendingWrite = write.catchError((Object _) {});
        await write;
        if (_disposed) return;
        _enabled = value;
        _locked = value && _backgrounded;
      },
    );
  }

  void setBackgrounded(bool value) {
    if (_disposed) return;
    _backgrounded = value;
    if (value && _enabled) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<void> unlock() async {
    if (!_locked || _backgrounded) return;
    await _authenticate('验证身份以解锁 Oho', () async {
      if (!_backgrounded) _locked = false;
    });
  }

  Future<void> _authenticate(
    String reason,
    Future<void> Function() onSuccess,
  ) async {
    if (_disposed || _busy) return;
    _busy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final success = await _authentication.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
      if (_disposed) return;
      if (success) {
        await onSuccess();
      } else {
        _errorMessage = '验证未完成，请重试';
      }
    } on LocalAuthException catch (error) {
      _errorMessage = switch (error.code) {
        LocalAuthExceptionCode.noCredentialsSet => '请先在系统设置中设置锁屏密码',
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => '系统验证暂时锁定，请稍后重试或使用设备密码',
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled => '验证已取消，请重试',
        _ => '系统验证不可用，请检查设备的锁屏与生物识别设置后重试',
      };
    } catch (_) {
      _errorMessage = '操作失败，请重试';
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_busy) {
      unawaited(_authentication.stopAuthentication().catchError((_) => false));
    }
    super.dispose();
  }
}
