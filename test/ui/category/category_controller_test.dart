import 'package:oho/app/providers.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/categories/categories.dart';
import 'package:oho/ui/category/category_controller.dart';
import 'package:oho/ui/category/category_list_controller.dart';

import '../../support/category_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CategoryFixture fixture;
  late CategoryService catalog;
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
    catalog = CategoryService(
      fixture.sources,
      await CategoryCatalogModel.load(fixture.sources.model),
    );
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
    'Pagination caches previous pages; refresh starts at page one',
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
      expect(fixture.calls.last.args['page'], 1);
    },
  );

  test(
    'Next-page and refresh failures stay on target and retry correct page',
    () async {
      final entry = await openList();
      final provider = categoryListControllerProvider(entry);
      final controller = container.read(provider.notifier);
      fixture.onList = (_, _) => throw StateError('offline');
      await controller.next();
      expect(container.read(provider).current, isNull);
      expect(container.read(provider).index, 1);
      expect(container.read(provider).error, contains('offline'));
      fixture.onList = null;
      await controller.retry();
      expect(fixture.calls.last.args['page'], 2);
      expect(container.read(provider).index, 1);
      fixture.onList = (_, _) => throw StateError('offline');
      await controller.refresh();
      expect(container.read(provider).index, 0);
      fixture.onList = null;
      await controller.retry();
      expect(fixture.calls.last.args['page'], 1);
      expect(container.read(provider).index, 0);
    },
  );

  test(
    'Direct jumps retain the explicit total across cached navigation',
    () async {
      final entry = await openList();
      final provider = categoryListControllerProvider(entry);
      final controller = container.read(provider.notifier);
      fixture.onList = (source, args) => {
        ...fixture.page(source, args) as Map,
        'totalPages': 5,
      };
      await controller.refresh();
      final calls = fixture.calls.length;
      await controller.jumpTo(5);
      expect(fixture.calls, hasLength(calls + 1));
      expect(fixture.calls.last.args['page'], 5);
      expect(container.read(provider).index, 4);
      await controller.jumpTo(1);
      expect(container.read(provider).totalPages, 5);
    },
  );

  test('Rebuilding a category list discards the old in-flight page', () async {
    final entry = await openList();
    final provider = categoryListControllerProvider(entry);
    final pending = Completer<Object?>();
    fixture.onList = (_, _) => pending.future;
    final old = container.read(provider.notifier).next();
    await Future<void>.delayed(Duration.zero);
    fixture.onList = null;
    container.invalidate(provider);
    await settle();
    expect(container.read(provider).index, 0);
    pending.complete(
      fixture.page(entry.source.id, {'target': entry.target, 'page': 2}),
    );
    await old;
    expect(container.read(provider).index, 0);
    expect(container.read(provider).pages, hasLength(1));
    expect(container.read(provider).error, isNull);
  });

  test(
    'A catalog dependency rebuild invalidates the old list request',
    () async {
      final entry = await openList();
      final provider = categoryListControllerProvider(entry);
      final pending = Completer<Object?>();
      fixture.onList = (_, _) => pending.future;
      final old = container.read(provider.notifier).next();
      await Future<void>.delayed(Duration.zero);
      fixture.onList = null;
      container.invalidate(categoryCatalogProvider);
      await container.read(categoryCatalogProvider.future);
      await settle();
      pending.complete(
        fixture.page(entry.source.id, {'target': entry.target, 'page': 2}),
      );
      await old;
      expect(container.read(provider).index, 0);
      expect(container.read(provider).pages, hasLength(1));
      expect(container.read(provider).error, isNull);
    },
  );

  test('Empty unknown-total results stay on the requested page', () async {
    final entry = await openList();
    final provider = categoryListControllerProvider(entry);
    fixture.onList = (_, _) => {'items': []};
    final controller = container.read(provider.notifier);
    await controller.refresh();
    await controller.jumpTo(30);
    expect(container.read(provider).index, 29);
    expect(container.read(provider).current!.items, isEmpty);
    expect(container.read(provider).canNext, isTrue);
  });
}
