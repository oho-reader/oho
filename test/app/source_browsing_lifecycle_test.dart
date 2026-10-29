import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/categories.dart';
import 'package:oho/models/reader.dart';
import 'package:oho/ui/category/category_controller.dart';
import 'package:oho/ui/explore/explore_controller.dart';

import '../support/category_fixture.dart';
import '../support/reader_settings.dart';

void main() {
  late CategoryFixture fixture;
  late CategoryCatalog categories;
  late ReaderSettingsModel settings;
  var closed = false;

  setUp(() async {
    closed = false;
    settings = await createReaderSettings();
    fixture = CategoryFixture();
    fixture.settings.add({
      'key': 'baseUrl',
      'label': '服务器',
      'type': 'textfield',
      'default': '',
    });
    await fixture.initialize();
    for (final source in [...fixture.sources.installed]) {
      await fixture.sources.remove(source.manifest.id);
    }
    categories = await CategoryCatalog.load(fixture.sources);
    Future<void> requireConfigured() async {
      final url = await fixture.host!('settings.get', {'key': 'baseUrl'});
      if (url == '') throw StateError('服务器尚未配置');
    }

    fixture.onList = (source, args) async {
      await requireConfigured();
      return fixture.page(source, args);
    };
    fixture.onCategories = (source) async {
      await requireConfigured();
      return fixture.categories[source]!;
    };
  });

  tearDown(() async {
    if (!closed) {
      categories.dispose();
      await fixture.close();
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(NavigationDestination, name));
    await settle(tester);
  }

  void testFlow(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              exploreCatalogProvider.overrideWith(
                (ref) async => fixture.explore,
              ),
              categoryCatalogProvider.overrideWith((ref) async => categories),
            ],
            child: OhoApp(readerSettings: settings, sources: fixture.sources),
          ),
        );
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        final closing = () async {
          await categories.saved;
          categories.dispose();
          await fixture.close();
          closed = true;
        }();
        for (var i = 0; i < 100 && !closed; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(closed, isTrue);
        await closing;
      }
    });
  }

  testFlow(
    'Import and configure while browsing tabs are hidden makes no content requests',
    (tester) async {
      await tab(tester, 'Explore');
      await tab(tester, 'Category');
      await tab(tester, 'Home');
      final installing = fixture.install('alpha', ['latest']);
      await settle(tester);
      await installing;
      expect(
        fixture.calls,
        isEmpty,
        reason: 'hidden Explore must not load an unconfigured source',
      );
      expect(
        fixture.categoryCalls,
        isEmpty,
        reason: 'hidden Category must not load an unconfigured source',
      );
      final configuring = fixture.sources.setSetting(
        'alpha',
        'baseUrl',
        'https://configured.example',
      );
      await settle(tester);
      await configuring;
      expect(fixture.calls, isEmpty);
      expect(fixture.categoryCalls, isEmpty);
      await tab(tester, 'Explore');
      expect(find.text('alpha latest first 0'), findsOneWidget);
      expect(fixture.calls, hasLength(1));
      await tab(tester, 'Category');
      expect(find.text('排行'), findsOneWidget);
      expect(fixture.categoryCalls, ['alpha']);
      expect(find.textContaining('服务器尚未配置'), findsNothing);
    },
  );

  testFlow('Settings route covering Explore defers requests until returning', (
    tester,
  ) async {
    await tab(tester, 'Explore');
    await tester.tap(find.byTooltip('设置'));
    await settle(tester);
    final installing = fixture.install('alpha', ['latest']);
    await settle(tester);
    await installing;
    expect(fixture.calls, isEmpty);
    final configuring = fixture.sources.setSetting(
      'alpha',
      'baseUrl',
      'https://configured.example',
    );
    await settle(tester);
    await configuring;
    expect(fixture.calls, isEmpty);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('alpha latest first 0'), findsOneWidget);
    expect(fixture.calls, hasLength(1));
  });

  testFlow('Reentering a page retries an earlier unconfigured-source error', (
    tester,
  ) async {
    final installing = fixture.install('alpha', ['latest']);
    await settle(tester);
    await installing;
    await tab(tester, 'Explore');
    expect(find.textContaining('服务器尚未配置'), findsOneWidget);
    await tab(tester, 'Category');
    expect(find.textContaining('服务器尚未配置'), findsOneWidget);
    await tab(tester, 'Home');
    final configuring = fixture.sources.setSetting(
      'alpha',
      'baseUrl',
      'https://configured.example',
    );
    await settle(tester);
    await configuring;
    await tab(tester, 'Explore');
    expect(find.text('alpha latest first 0'), findsOneWidget);
    await tab(tester, 'Category');
    expect(find.text('排行'), findsOneWidget);
    expect(find.textContaining('服务器尚未配置'), findsNothing);
  });
}
