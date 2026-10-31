import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/ui/favorites/favorites_controller.dart';

class ControlledFavorites extends Favorites {
  ControlledFavorites(super.repository) {
    snapshots = StreamController<FavoritesSnapshot>.broadcast(
      onListen: () => subscriptions++,
      onCancel: () => cancellations++,
    );
  }

  late final StreamController<FavoritesSnapshot> snapshots;
  int subscriptions = 0;
  int cancellations = 0;
  final selections = <int?>[];

  @override
  Stream<FavoritesSnapshot> watch() => snapshots.stream;

  @override
  Future<void> rememberList(int? listId) async => selections.add(listId);
}

void main() {
  late AppDatabase database;
  late ControlledFavorites favorites;
  late ProviderContainer container;

  setUp(() {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    favorites = ControlledFavorites(FavoritesRepository(database));
    container = ProviderContainer(
      retry: (count, error) => null,
      overrides: [favoritesProvider.overrideWithValue(favorites)],
    );
  });

  tearDown(() async {
    container.dispose();
    await favorites.snapshots.close();
    await database.close();
  });

  test(
    'First load selects All and every explicit selection is remembered',
    () async {
      container.listen(favoritesControllerProvider, (_, _) {});
      favorites.snapshots.add(
        const FavoritesSnapshot(
          lists: [(id: 1, name: 'A'), (id: 2, name: 'B')],
        ),
      );
      await container.pump();
      expect(container.read(favoritesControllerProvider), isNull);

      await container.read(favoritesControllerProvider.notifier).select(1);
      expect(container.read(favoritesControllerProvider), 1);
      expect(favorites.selections, [1]);

      // A stale query must not undo a selection whose write is in flight.
      favorites.snapshots.add(
        const FavoritesSnapshot(
          lists: [(id: 1, name: 'A'), (id: 2, name: 'B')],
        ),
      );
      await container.pump();
      expect(container.read(favoritesControllerProvider), 1);

      await container.read(favoritesControllerProvider.notifier).select(null);
      expect(container.read(favoritesControllerProvider), isNull);
      expect(favorites.selections, [1, null]);
    },
  );

  test('Reopening restores the last visited folder', () async {
    final subscription = container.listen(
      favoritesControllerProvider,
      (_, _) {},
    );
    favorites.snapshots.add(
      const FavoritesSnapshot(
        lists: [(id: 1, name: 'A'), (id: 2, name: 'B')],
        lastVisitedListId: 2,
      ),
    );
    await container.pump();
    expect(container.read(favoritesControllerProvider), 2);
    await container.read(favoritesControllerProvider.notifier).select(1);
    subscription.close();
    await container.pump();

    container.listen(favoritesControllerProvider, (_, _) {});
    favorites.snapshots.add(
      const FavoritesSnapshot(
        lists: [(id: 1, name: 'A'), (id: 2, name: 'B')],
        lastVisitedListId: 1,
      ),
    );
    await container.pump();
    expect(container.read(favoritesControllerProvider), 1);
  });

  for (final deleted in [1, 2]) {
    test(
      'Deleting folder $deleted selects All even if another folder was open',
      () async {
        container.listen(favoritesControllerProvider, (_, _) {});
        favorites.snapshots.add(
          const FavoritesSnapshot(
            lists: [(id: 1, name: 'A'), (id: 2, name: 'B')],
            lastVisitedListId: 1,
          ),
        );
        await container.pump();
        expect(container.read(favoritesControllerProvider), 1);
        favorites.snapshots.add(
          FavoritesSnapshot(
            lists: [
              if (deleted != 1) (id: 1, name: 'A'),
              if (deleted != 2) (id: 2, name: 'B'),
            ],
          ),
        );
        await container.pump();
        expect(container.read(favoritesControllerProvider), isNull);
      },
    );
  }

  test('A missing remembered folder falls back to All', () async {
    container.listen(favoritesControllerProvider, (_, _) {});
    favorites.snapshots.add(
      const FavoritesSnapshot(
        lists: [(id: 1, name: 'A')],
        lastVisitedListId: 9,
      ),
    );
    await container.pump();
    expect(container.read(favoritesControllerProvider), isNull);
  });

  test(
    'Replacing the data source restores its own last visited folder',
    () async {
      container.listen(favoritesControllerProvider, (_, _) {});
      favorites.snapshots.add(
        const FavoritesSnapshot(
          lists: [(id: 1, name: 'A')],
          lastVisitedListId: 1,
        ),
      );
      await container.pump();
      expect(container.read(favoritesControllerProvider), 1);

      final replacement = ControlledFavorites(FavoritesRepository(database));
      addTearDown(replacement.snapshots.close);
      container.updateOverrides([
        favoritesProvider.overrideWithValue(replacement),
      ]);
      await container.pump();
      replacement.snapshots.add(
        const FavoritesSnapshot(
          lists: [(id: 2, name: 'B')],
          lastVisitedListId: 2,
        ),
      );
      await container.pump();
      expect(container.read(favoritesControllerProvider), 2);
    },
  );

  test(
    'Consumers share one subscription and release it after the last listener',
    () async {
      final first = container.listen(favoritesSnapshotProvider, (_, _) {});
      final second = container.listen(favoritesSnapshotProvider, (_, _) {});
      expect(favorites.subscriptions, 1);
      first.close();
      await container.pump();
      expect(favorites.cancellations, 0);
      second.close();
      await container.pump();
      expect(favorites.cancellations, 1);
    },
  );

  test(
    'A failed query exposes its error and can be explicitly retried',
    () async {
      container.listen(favoritesSnapshotProvider, (_, _) {});
      favorites.snapshots.addError(StateError('query failed'));
      await container.pump();
      expect(container.read(favoritesSnapshotProvider).hasError, isTrue);
      container.invalidate(favoritesSnapshotProvider);
      await container.pump();
      expect(favorites.subscriptions, 2);
      favorites.snapshots.add(const FavoritesSnapshot());
      await container.pump();
      expect(
        container.read(favoritesSnapshotProvider).requireValue.comics,
        isEmpty,
      );
    },
  );
}
