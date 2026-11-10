import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:oho/data/services/app_privacy.dart';

class TestDeviceAuthentication extends LocalAuthentication {
  Future<bool> Function() respond = () async => true;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<dynamic> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) {
    expect(biometricOnly, isFalse, reason: 'Allow system device credentials');
    expect(persistAcrossBackgrounding, isTrue);
    return respond();
  }

  @override
  Future<bool> stopAuthentication() async => true;
}

class TestAppPrivacy extends AppPrivacy {
  bool enabled = false;
  bool failWrites = false;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool value) async {
    if (failWrites) throw StateError('Storage unavailable');
    enabled = value;
  }

  @override
  Future<void> reveal() async {}
}
