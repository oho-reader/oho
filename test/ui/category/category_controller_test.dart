import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/categories.dart';
import 'package:oho/ui/category/category_controller.dart';
import 'package:oho/ui/category/category_list_controller.dart';

import '../../support/category_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CategoryFixture fixture;
  late CategoryCatalog catalog;
  late ProviderContainer container;

  Future<void> settle() async {
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(Duration.zero);
      await container.pump();
    }
  }

  setUp(() async {
    fixture = CategoryFixture();
    await fixture.initialize();
    catalog = await CategoryCatalog.load(fixture.sources);
    container = ProviderContainer(
      overrides: [categoryCatalogProvider.overrideWith((ref) async => catalog)],
    );
    container.listen(categoryControllerProvider, (_, _) {});
    await container.read(categoryCatalogProvider.future);
    await settle();
  });
  tearDown(() async {
    container.dispose();
    await catalog.saved;
    catalog.dispose();
    await fixture.close();
  });

  test('Switching source ignores an old in-flight category response', () async {
    final pending = Completer<Object?>();
    fixture.onCategories = (source) =>
        source == 'alpha' ? pending.future : fixture.categories[source]!;
    final controller = container.read(categoryControllerProvider.notifier);
    final old = controller.refresh();
    controller.select('beta');
    await settle();
    expect(container.read(categoryControllerProvider).source!.id, 'beta');
    expect(
      container
          .read(categoryControllerProvider)
          .groups
          .single
          .items
          .single
          .title,
      '爱情',
    );
    pending.complete(fixture.categories['alpha']);
    await old;
    expect(
      container
          .read(categoryControllerProvider)
          .groups
          .single
          .items
          .single
          .title,
      '爱情',
    );
  });

  test(
    'Category failure retries and disabling selected source falls back',
    () async {
      fixture.onCategories = (_) => throw StateError('offline');
      final controller = container.read(categoryControllerProvider.notifier);
      await controller.refresh();
      expect(
        container.read(categoryControllerProvider).error,
        contains('offline'),
      );
      fixture.onCategories = null;
      await controller.refresh();
      expect(container.read(categoryControllerProvider).error, isNull);
      await fixture.sources.setEnabled('alpha', false);
      await settle();
      expect(container.read(categoryControllerProvider).source!.id, 'beta');
    },
  );

  Future<CategoryEntry> openList() async {
    final entry = container
        .read(categoryControllerProvider)
        .groups
        .first
        .items
        .single;
    container.listen(categoryListControllerProvider(entry), (_, _) {});
    await settle();
    return entry;
  }

  test(
    'Pagination caches previous pages; refresh starts at null cursor',
    () async {
      final entry = await openList();
      final provider = categoryListControllerProvider(entry);
      final controller = container.read(provider.notifier);
      await controller.next();
      expect(container.read(provider).index, 1);
      expect(container.read(provider).canNext, isFalse);
      controller.previous();
      await controller.next();
      expect(fixture.calls, hasLength(2));
      await controller.refresh();
      expect(container.read(provider).index, 0);
      expect(container.read(provider).pages, hasLength(1));
      expect(fixture.calls.last.args['cursor'], isNull);
    },
  );

  test(
    'Next-page and refresh failures retain items and retry correct request',
    () async {
      final entry = await openList();
      final provider = categoryListControllerProvider(entry);
      final controller = container.read(provider.notifier);
      fixture.onList = (_, _) => throw StateError('offline');
      await controller.next();
      expect(container.read(provider).current!.items, isNotEmpty);
      expect(container.read(provider).failedIndex, 1);
      fixture.onList = null;
      await controller.retry();
      expect(fixture.calls.last.args['cursor'], 'second');
      expect(container.read(provider).index, 1);
      fixture.onList = (_, _) => throw StateError('offline');
      await controller.refresh();
      expect(container.read(provider).index, 1);
      fixture.onList = null;
      await controller.retry();
      expect(fixture.calls.last.args['cursor'], isNull);
      expect(container.read(provider).index, 0);
    },
  );

  test(
    'Repeated cursors or entirely duplicate pages terminate pagination',
    () async {
      final entry = await openList();
      final provider = categoryListControllerProvider(entry);
      fixture.onList = (source, args) =>
          fixture.page(source, {'target': args['target'], 'cursor': null});
      await container.read(provider.notifier).next();
      expect(container.read(provider).index, 0);
      expect(container.read(provider).canNext, isFalse);
    },
  );
}
