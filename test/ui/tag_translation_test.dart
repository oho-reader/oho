import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/models/tag_translation/tag_translation.dart';
import 'package:oho/services/tag_translation/tag_translation.dart';
import 'package:oho/ui/search/search_page.dart';
import 'package:oho/ui/settings/tag_translation_settings_page.dart';
import 'package:oho/ui/shared/comic_tags.dart';

import '../support/tag_translation.dart';
import '../support/ui_source.dart';

const summary = ComicSummary(
  sourceId: 'example.demo',
  id: 'b',
  title: 'Book',
  tags: [
    ComicTag(
      kind: 'language',
      name: 'english',
      group: 'Raw group',
      searchQuery: 'language:english\$',
      translation: TagTranslationIdentity(
        namespace: 'language',
        name: 'english',
      ),
    ),
  ],
);

void widgetTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await tester.runAsync(() => body(tester));
  });
}

void main() {
  late Directory directory;
  late UiSourceHarness harness;
  late TagTranslationModel model;
  late TranslationFakeTransport transport;
  late DateTime now;
  setUp(() async {
    final runtime = UiSourceRuntime()..declaration['tagSystem'] = 'ehtag';
    harness = await UiSourceHarness.create(runtime: runtime);
    directory = await Directory.systemTemp.createTemp('oho-translation-ui-');
    transport = TranslationFakeTransport();
    now = DateTime.utc(2026, 10, 30);
    model = TagTranslationModel(
      clock: () => now,
      isWifi: () async => true,
      preferences: TranslationPreferences(),
      cache: TranslationCache(directory),
      downloader: TranslationDownloader(transport),
    );
    await model.restore();
    await model.update();
  });
  tearDown(() async {
    await model.close();
    await harness.close();
    await directory.delete(recursive: true);
  });

  Widget app(Widget child, {bool service = true}) => ProviderScope(
    overrides: [
      sourceCatalogProvider.overrideWithValue(harness.sources),
      if (service) tagTranslationProvider.overrideWithValue(model),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  );

  widgetTest(
    'same translated tags and rows, long press copies original, original search query',
    (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });
      await tester.pumpWidget(
        app(
          const ComicTags(
            comic: summary,
            compact: false,
            groupLabel: 'Raw group',
          ),
        ),
      );
      expect(find.text('英语'), findsOneWidget);
      expect(find.text('语言'), findsOneWidget);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('英语')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(copied, 'english');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('已复制'), findsOneWidget);
      await tester.tap(find.text('英语'));
      await tester.pumpAndSettle();
      final results = tester.widget<SearchResultsPage>(
        find.byType(SearchResultsPage),
      );
      expect(results.initialQuery, 'language:english\$');
      expect(
        harness.runtime.calls.where((c) => c.$1 == 'resolveInput'),
        isEmpty,
      );
      expect(
        harness.runtime.calls
            .where((c) => c.$1 == 'search')
            .any((c) => c.$2['query'] == 'language:english\$'),
        isTrue,
      );
    },
  );

  widgetTest(
    'compact width measures translation; disabling live reverts text',
    (tester) async {
      await tester.pumpWidget(app(const ComicTags(comic: summary)));
      expect(find.text('英语'), findsOneWidget);
      final translatedWidth = tester.getSize(find.byType(TagPill)).width;
      await model.setEnabled(false);
      await tester.pump();
      expect(find.text('english'), findsOneWidget);
      expect(
        tester.getSize(find.byType(TagPill)).width,
        isNot(translatedWidth),
      );
    },
  );

  widgetTest('missing resource or source declaration renders raw', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const ComicTags(comic: summary), service: false),
    );
    expect(find.text('english'), findsOneWidget);
    harness.sources.model.clearDescription('example.demo');
    harness.sources.notifyListeners();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const ComicTags(comic: summary)));
    expect(find.text('english'), findsOneWidget);
    expect(find.text('英语'), findsNothing);
  });

  widgetTest(
    'settings toggle, metadata, copyable attribution and manual update',
    (tester) async {
      await tester.pumpWidget(app(const TagTranslationSettingsPage()));
      expect(find.text('手动更新'), findsOneWidget);
      expect(find.byType(SelectableText), findsWidgets);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(model.enabled, isFalse);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '手动更新'),
      );
      expect(button.onPressed, isNull);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(model.enabled, isTrue);
      final calls = transport.calls;
      await tester.tap(find.text('手动更新'));
      await model.update();
      await tester.pumpAndSettle();
      expect(transport.calls, calls + 1);
    },
  );

  widgetTest(
    'foreground resume checks weekly once and removal unregisters observer',
    (tester) async {
      final settings = await ReaderSettingsModel.load(harness.preferences);
      await tester.pumpWidget(
        OhoApp(readerSettings: settings, tagTranslation: model),
      );
      await tester.pumpAndSettle();
      now = now.add(const Duration(days: 8));
      final calls = transport.calls;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await model.checkForUpdates();
      expect(transport.calls, calls + 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await model.checkForUpdates();
      expect(transport.calls, calls + 1);
      await tester.pumpWidget(const SizedBox());
      now = now.add(const Duration(days: 8));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(transport.calls, calls + 1);
      settings.dispose();
    },
  );

  widgetTest(
    'App shell settings route reaches translation page and null service is safe',
    (tester) async {
      final settings = await ReaderSettingsModel.load(harness.preferences);
      await tester.pumpWidget(OhoApp(readerSettings: settings));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标签翻译'));
      await tester.pumpAndSettle();
      expect(find.byType(TagTranslationSettingsPage), findsOneWidget);
      expect(find.text('翻译服务未初始化，标签显示原文。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      settings.dispose();
    },
  );
}
