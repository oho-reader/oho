import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/app_bootstrap.dart';
import 'package:oho/data/services/logging/log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const privacy = MethodChannel('oho/app_privacy');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacy, null);
  });

  for (final brightness in Brightness.values) {
    testWidgets('startup shows a static logo in ${brightness.name} mode', (
      tester,
    ) async {
      final pending = Completer<bool>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(privacy, (call) async {
            if (call.method == 'isEnabled') return pending.future;
            return null;
          });
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(AppBootstrap(log: AppLog(console: false)));
      await tester.pump();

      final image = tester.widget<Image>(find.byType(Image));
      expect((image.image as AssetImage).assetName, 'assets/images/logo.png');
      expect(image.width, 144);
      expect(image.height, 144);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(Text), findsNothing);
      final context = tester.element(find.byType(Scaffold));
      expect(
        Theme.of(context).scaffoldBackgroundColor,
        brightness == Brightness.dark
            ? const Color(0xFF121212)
            : const Color(0xFFFFFFFF),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      pending.completeError(StateError('Disposed during startup'));
      await tester.pump();
    });
  }

  testWidgets('initialization failure still offers retry', (tester) async {
    final attempts = <Completer<bool>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacy, (call) async {
          if (call.method == 'isEnabled') {
            final pending = Completer<bool>();
            attempts.add(pending);
            return pending.future;
          }
          return null;
        });
    await tester.pumpWidget(AppBootstrap(log: AppLog(console: false)));
    attempts.single.completeError(PlatformException(code: 'unavailable'));
    await tester.pumpAndSettle();

    expect(find.text('无法初始化应用，请检查设备的存储空间或重试'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(attempts, hasLength(2));
    attempts.last.completeError(PlatformException(code: 'unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
