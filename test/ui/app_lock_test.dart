import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/app_lock_gate.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/app_lock_repository.dart';
import 'package:oho/ui/settings/security_diagnostics_page.dart';
import 'package:oho/ui/settings/settings_page.dart';

import '../helpers/app_lock.dart';

void main() {
  testWidgets('startup conceals content until authentication succeeds', (
    tester,
  ) async {
    final response = Completer<bool>();
    final authentication = TestDeviceAuthentication()
      ..respond = () => response.future;
    final lock = await AppLockRepository.load(
      authentication: authentication,
      privacy: TestAppPrivacy()..enabled = true,
    );
    addTearDown(lock.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppLockGate(lock: lock, child: child!),
        home: const Scaffold(body: Text('Private comic')),
      ),
    );
    expect(find.text('Private comic'), findsNothing);
    expect(find.text('Oho 已锁定'), findsOneWidget);

    response.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('Private comic'), findsNothing);
    authentication.respond = () async => true;
    await tester.tap(find.text('重新验证'));
    await tester.pumpAndSettle();
    expect(find.text('Private comic'), findsOneWidget);
  });

  testWidgets('inactive only covers content but background locks dialogs too', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final authentication = TestDeviceAuthentication();
    final lock = await AppLockRepository.load(
      authentication: authentication,
      privacy: TestAppPrivacy()..enabled = true,
    );
    addTearDown(lock.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => AppLockGate(lock: lock, child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    const AlertDialog(content: Text('Private dialog')),
              ),
              child: const Text('Open dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Private dialog'), findsOneWidget);

    authentication.respond = () async => false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(lock.locked, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(lock.locked, isFalse);
    expect(lock.errorMessage, isNull);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(lock.locked, isTrue);
    // Flutter may stop painting while paused; the native cover protects that frame.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(lock.locked, isTrue);
    expect(find.text('Private dialog'), findsNothing);

    // Canceling a system dialog must not automatically launch another attempt.
    authentication.respond = () async => true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(lock.locked, isTrue);
    await tester.tap(find.text('重新验证'));
    await tester.pumpAndSettle();
    expect(find.text('Private dialog'), findsOneWidget);
  });

  testWidgets('settings switch changes only after device verification', (
    tester,
  ) async {
    final response = Completer<bool>();
    final authentication = TestDeviceAuthentication()
      ..respond = () => response.future;
    final lock = await AppLockRepository.load(
      authentication: authentication,
      privacy: TestAppPrivacy(),
    );
    addTearDown(lock.dispose);
    void noop() {}
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLockProvider.overrideWithValue(lock)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => SettingsPage(
              onOpenAppearanceSettings: noop,
              onOpenBrowsingSettings: noop,
              onOpenReaderSettings: noop,
              onOpenDownloadSettings: noop,
              onOpenSources: noop,
              onOpenBackup: noop,
              onOpenSecurityDiagnostics: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const SecurityDiagnosticsPage(),
                ),
              ),
              onOpenAbout: noop,
            ),
          ),
        ),
      ),
    );
    expect(find.text('备份与恢复'), findsOneWidget);
    expect(find.text('安全与诊断'), findsOneWidget);
    expect(find.text('应用锁'), findsNothing);
    await tester.tap(find.text('安全与诊断'));
    await tester.pumpAndSettle();
    expect(find.text('导出 App 数据'), findsNothing);
    expect(find.text('日志'), findsOneWidget);
    final toggle = find.widgetWithText(SwitchListTile, '应用锁');
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    response.complete(true);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(tester.widget<SwitchListTile>(toggle).subtitle, isNull);

    authentication.respond = () async => false;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('验证未完成，请重试'),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('验证未完成，请重试'), findsNothing);
  });
}
