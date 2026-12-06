import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/diagnostics/diagnostics_page.dart';
import 'package:oho/ui/diagnostics/diagnostics_view_model.dart';

Future<void> waitForHistory(WidgetTester tester, AppLog log, int count) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DiagnosticsPage)),
  );
  final model = container.read(diagnosticsViewModelProvider(log));
  for (var i = 0; i < 200 && model.entries.length != count; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(model.entries.length, count, reason: model.error);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'shows newest-first tiles, tap-to-expand plain details without raw events',
    (tester) async {
      final log = AppLog(console: false, debugBuild: false);
      log.error(
        'comic',
        'Older failure',
        error: StateError('first'),
        stack: StackTrace.current,
      );
      log.error(
        'reader',
        'Latest failure',
        sourceId: 'jm',
        fields: {'comicId': '12345'},
        error: StateError('second'),
        stack: StackTrace.current,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appLogProvider.overrideWithValue(log)],
          child: MaterialApp(home: DiagnosticsPage(log: log)),
        ),
      );
      await waitForHistory(tester, log, 2);

      expect(find.text('Show raw events'), findsNothing);
      expect(find.text('展开'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Latest failure')).dy,
        lessThan(tester.getTopLeft(find.text('Older failure')).dy),
      );
      expect(find.text('reader:jm'), findsOneWidget);

      expect(find.text('Latest failure'), findsOneWidget);
      expect(find.textContaining('Bad state: second'), findsOneWidget);

      await tester.tap(find.text('Latest failure'));
      await tester.pumpAndSettle();
      expect(find.text('Show raw events'), findsNothing);
      expect(find.textContaining('comicId: 12345'), findsOneWidget);
      expect(find.textContaining('stack:'), findsOneWidget);

      String? copied;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.tap(find.byTooltip('复制').first);
      await tester.pumpAndSettle();
      expect(copied, contains('[ERROR] [reader:jm] Latest failure'));
      expect(copied, contains('comicId: 12345'));
      expect(copied, isNot(contains('Raw events (JSONL)')));

      await tester.pumpWidget(const SizedBox.shrink());
      final closing = log.close();
      await tester.pump();
      await closing;
    },
  );

  testWidgets('verbose toggle shows active banner and records debug entries', (
    tester,
  ) async {
    final log = AppLog(console: false, debugBuild: false);
    log.debug('http', 'Hidden before verbose');
    log.info('app', 'App starting');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLogProvider.overrideWithValue(log)],
        child: MaterialApp(home: DiagnosticsPage(log: log)),
      ),
    );
    await waitForHistory(tester, log, 1);
    expect(find.text('App starting'), findsOneWidget);
    expect(find.text('详细日志已开启（仅本次会话有效）'), findsNothing);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('详细日志 (Verbose)'),
        matching: find.byType(CheckedPopupMenuItem<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(log.verbose, isTrue);
    expect(find.text('详细日志已开启（仅本次会话有效）'), findsOneWidget);

    log.debug('http', 'GET https://example.org/ok -> 200');
    await tester.pump(const Duration(milliseconds: 350));
    await waitForHistory(tester, log, 2);
    expect(find.text('GET https://example.org/ok -> 200'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(log.verbose, isFalse);
    expect(find.text('详细日志已开启（仅本次会话有效）'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    final closing = log.close();
    await tester.pump();
    await closing;
  });

  testWidgets('filters by level, tag and source', (tester) async {
    final log = AppLog(console: false, debugBuild: false);
    log.info('app', 'Booted');
    log.error(
      'http',
      'Request failed',
      sourceId: 'jm',
      error: StateError('503'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLogProvider.overrideWithValue(log)],
        child: MaterialApp(home: DiagnosticsPage(log: log)),
      ),
    );
    await waitForHistory(tester, log, 2);

    await tester.tap(find.byTooltip('过滤日志'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'info'));
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('Booted'), findsNothing);
    expect(find.text('Request failed'), findsOneWidget);

    await tester.tap(find.byTooltip('过滤日志'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置筛选'));
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(find.text('Booted'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    final closing = log.close();
    await tester.pump();
    await closing;
  });

  testWidgets('new records do not move the list while browsing older history', (
    tester,
  ) async {
    final log = AppLog(console: false, debugBuild: false);
    for (var i = 0; i < 30; i++) {
      log.error(
        'comic',
        'Failure $i',
        error: StateError('fixture $i'),
        stack: StackTrace.current,
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLogProvider.overrideWithValue(log)],
        child: MaterialApp(home: DiagnosticsPage(log: log)),
      ),
    );
    await waitForHistory(tester, log, 30);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position;
    final offset = scroll.pixels;

    log.error(
      'comic',
      'New failure while browsing',
      error: StateError('new'),
      stack: StackTrace.current,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Show new records'), findsOneWidget);
    expect(find.text('New failure while browsing'), findsNothing);
    expect(scroll.pixels, offset);

    await tester.tap(find.text('Show new records'));
    await tester.pump();
    await waitForHistory(tester, log, 31);
    expect(find.text('New failure while browsing'), findsOneWidget);
    expect(scroll.pixels, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    final closing = log.close();
    await tester.pump();
    await closing;
  });

  testWidgets('header action icons align right across varying scope lengths', (
    tester,
  ) async {
    final log = AppLog(console: false, debugBuild: false);
    log.warning('http', 'Short scope', sourceId: 'jm');
    log.error(
      'source',
      'Longer scope',
      sourceId: 'very_long_source_name',
      error: StateError('boom'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLogProvider.overrideWithValue(log)],
        child: MaterialApp(home: DiagnosticsPage(log: log)),
      ),
    );
    await waitForHistory(tester, log, 2);

    final copyButtons = find.byTooltip('复制');
    expect(copyButtons, findsNWidgets(2));
    final firstRight = tester.getTopRight(copyButtons.at(0)).dx;
    final secondRight = tester.getTopRight(copyButtons.at(1)).dx;
    expect(firstRight, closeTo(secondRight, 0.5));

    await tester.pumpWidget(const SizedBox.shrink());
    final closing = log.close();
    await tester.pump();
    await closing;
  });
}
