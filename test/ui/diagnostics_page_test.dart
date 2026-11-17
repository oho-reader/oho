import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/settings/diagnostics_page.dart';
import 'package:oho/ui/settings/diagnostics_view_model.dart';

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
  testWidgets('shows readable newest-first failures and expands evidence', (
    tester,
  ) async {
    final log = AppLog(console: false, debugBuild: false);
    log.failure(
      'comic',
      'Older failure',
      StateError('first'),
      StackTrace.current,
    );
    log.failure(
      'reader',
      'Latest failure',
      StateError('second'),
      StackTrace.current,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLogProvider.overrideWithValue(log)],
        child: MaterialApp(home: DiagnosticsPage(log: log)),
      ),
    );
    await waitForHistory(tester, log, 2);
    expect(find.text('Problems only'), findsNothing);
    expect(find.text('Technical records'), findsNothing);
    expect(find.textContaining('Newest first'), findsNothing);
    expect(find.textContaining('Storage unavailable'), findsNothing);
    expect(find.byTooltip('过滤日志'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Latest failure')).dy,
      lessThan(tester.getTopLeft(find.text('Older failure')).dy),
    );
    expect(find.textContaining('operation: op-'), findsNothing);
    await tester.tap(find.text('展开').first);
    await tester.pumpAndSettle();
    expect(find.text('Show raw events'), findsOneWidget);
    expect(find.textContaining('oldest first'), findsNothing);
    expect(find.textContaining('stack:'), findsOneWidget);
    await tester.tap(find.text('Show raw events'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"scope":"reader"'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    final closing = log.close();
    await tester.pump();
    await closing;
  });

  testWidgets(
    'trace events use the existing level filter without a background toggle',
    (tester) async {
      final log = AppLog(console: false, debugBuild: false);
      await log.run(
        'comic',
        'load_cover',
        () async {},
        policy: LogPolicy.diagnostic,
      );
      log.record(LogLevel.info, 'app', 'starting');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appLogProvider.overrideWithValue(log)],
          child: MaterialApp(home: DiagnosticsPage(log: log)),
        ),
      );
      await waitForHistory(tester, log, 2);
      expect(find.text('Load comic cover completed'), findsNothing);
      expect(find.text('Application starting'), findsOneWidget);
      await tester.tap(find.byTooltip('过滤日志'));
      await tester.pumpAndSettle();
      final trace = find.widgetWithText(FilterChip, 'trace');
      expect(tester.widget<FilterChip>(trace).selected, isFalse);
      expect(find.widgetWithText(FilterChip, 'debug'), findsNothing);
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'info'))
            .selected,
        isTrue,
      );
      await tester.tap(trace);
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(find.text('Load comic cover completed'), findsOneWidget);
      await tester.tap(find.byTooltip('过滤日志'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重置筛选'));
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(find.text('Load comic cover completed'), findsNothing);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Show background events'), findsNothing);
      expect(find.text('导出全部日志'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      final closing = log.close();
      await tester.pump();
      await closing;
    },
  );

  testWidgets('long comic names stay in a two-line summary, not the heading', (
    tester,
  ) async {
    final log = AppLog(console: false);
    final title = 'A very long comic name ' * 80;
    await log.run(
      'comic',
      'load_details',
      () async {},
      sourceId: 'fixture',
      fields: {'comicId': 'original-id', 'comicTitle': title},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLogProvider.overrideWithValue(log)],
        child: MaterialApp(home: DiagnosticsPage(log: log)),
      ),
    );
    await waitForHistory(tester, log, 1);
    expect(find.text('Load comic details completed'), findsOneWidget);
    final summary = tester.widget<Text>(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data?.contains(title) == true,
      ),
    );
    expect(summary.maxLines, 2);
    await tester.tap(find.text('展开'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText && widget.data?.contains(title) == true,
      ),
      findsWidgets,
    );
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
      log.failure(
        'comic',
        'Failure $i',
        StateError('fixture $i'),
        StackTrace.current,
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
    log.failure(
      'comic',
      'New failure while browsing',
      StateError('new'),
      StackTrace.current,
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
}
