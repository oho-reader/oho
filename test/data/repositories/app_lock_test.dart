import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:oho/data/repositories/app_lock_repository.dart';

import '../../helpers/app_lock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestDeviceAuthentication authentication;
  late TestAppPrivacy privacy;

  setUp(() {
    authentication = TestDeviceAuthentication();
    privacy = TestAppPrivacy();
  });

  Future<AppLockRepository> load() async {
    final lock = await AppLockRepository.load(
      authentication: authentication,
      privacy: privacy,
    );
    addTearDown(lock.dispose);
    return lock;
  }

  test('native privacy and app lock share one persisted flag', () async {
    privacy.enabled = true;
    final lock = await load();
    expect(lock.enabled, isTrue);
    expect(lock.locked, isTrue);
  });

  test('app lock is disabled on a fresh installation', () async {
    final lock = await load();
    expect(lock.enabled, isFalse);
    expect(lock.locked, isFalse);
  });

  test('enabling requires authentication and survives restarting', () async {
    final lock = await load();
    authentication.respond = () async => false;
    await lock.setEnabled(true);
    expect(lock.enabled, isFalse);

    authentication.respond = () async => true;
    await lock.setEnabled(true);
    expect(lock.enabled, isTrue);
    expect(lock.locked, isFalse);
    expect(privacy.enabled, isTrue);

    final restarted = await load();
    expect(restarted.enabled, isTrue);
    expect(restarted.locked, isTrue);
  });

  test('returning from the background requires fresh authentication', () async {
    privacy.enabled = true;
    final lock = await load();
    await lock.unlock();
    expect(lock.locked, isFalse);
    lock.setBackgrounded(true);
    expect(lock.locked, isTrue);
    lock.setBackgrounded(false);
    authentication.respond = () async => false;
    await lock.unlock();
    expect(lock.locked, isTrue);
    expect(lock.errorMessage, isNotNull);

    authentication.respond = () async => true;
    await lock.unlock();
    expect(lock.locked, isFalse);
  });

  test('disabling cannot bypass authentication or a system error', () async {
    privacy.enabled = true;
    final lock = await load();
    await lock.unlock();
    authentication.respond = () async => false;
    await lock.setEnabled(false);
    expect(lock.enabled, isTrue);

    lock.setBackgrounded(true);
    lock.setBackgrounded(false);
    authentication.respond = () async => throw const LocalAuthException(
      code: LocalAuthExceptionCode.noCredentialsSet,
    );
    await lock.unlock();
    expect(lock.locked, isTrue);
    expect(lock.errorMessage, contains('锁屏密码'));

    authentication.respond = () async => true;
    await lock.unlock();
    await lock.setEnabled(false);
    expect(lock.enabled, isFalse);
    expect(privacy.enabled, isFalse);
    lock.setBackgrounded(true);
    expect(lock.locked, isFalse);
  });

  test('authentication stays single-flight across lifecycle changes', () async {
    privacy.enabled = true;
    final response = Completer<bool>();
    authentication.respond = () => response.future;
    final lock = await load();
    final first = lock.unlock();
    expect(lock.busy, isTrue);
    lock.setBackgrounded(true);
    lock.setBackgrounded(false);
    await lock.unlock();
    expect(lock.locked, isTrue);
    response.complete(true);
    await first;
    expect(lock.locked, isFalse);
    expect(lock.busy, isFalse);
  });

  test('a result received in background never reveals content', () async {
    privacy.enabled = true;
    final response = Completer<bool>();
    authentication.respond = () => response.future;
    final lock = await load();
    final attempt = lock.unlock();
    lock.setBackgrounded(true);
    response.complete(true);
    await attempt;
    expect(lock.locked, isTrue);
  });

  test('late authentication cannot change settings after disposal', () async {
    final response = Completer<bool>();
    authentication.respond = () => response.future;
    final lock = await AppLockRepository.load(
      authentication: authentication,
      privacy: privacy,
    );
    final attempt = lock.setEnabled(true);
    lock.dispose();
    response.complete(true);
    await attempt;
    expect(privacy.enabled, isFalse);
  });

  test('failed persistence preserves the switch and privacy setting', () async {
    privacy.failWrites = true;
    final lock = await load();
    await lock.setEnabled(true);
    expect(lock.enabled, isFalse);
    expect(privacy.enabled, isFalse);
    expect(lock.errorMessage, isNotNull);
    await expectLater(lock.saved, completes);
  });
}
