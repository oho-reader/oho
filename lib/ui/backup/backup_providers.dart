import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/ui/following/following_view_model.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_coordinator.dart';

final backupCoordinatorProvider = Provider<BackupCoordinator>(
  (ref) => BackupCoordinator(
    ref.watch(backupRepositoryProvider),
    waitForPendingSaves: () async {
      await Future.wait([
        if (ref.exists(followingPreferencesProvider))
          ref.read(followingPreferencesProvider).saved,
        if (ref.exists(imageFavoritesRepositoryProvider))
          ref.read(imageFavoritesRepositoryProvider).saved,
        ref.read(themePreferencesProvider).saved,
        ref.read(homePreferencesProvider).saved,
        ref.read(comicCardPreferencesProvider).saved,
        ref.read(readerPreferencesProvider).saved,
        if (ref.exists(searchRepositoryProvider))
          (await ref.read(searchRepositoryProvider.future))?.saved ??
              Future<void>.value(),
        if (ref.exists(categoryRepositoryProvider))
          (await ref.read(categoryRepositoryProvider.future))?.saved ??
              Future<void>.value(),
        if (ref.exists(exploreRepositoryProvider))
          (await ref.read(exploreRepositoryProvider.future))?.saved ??
              Future<void>.value(),
        if (ref.exists(favoritePreferencesProvider))
          (await ref.read(favoritePreferencesProvider.future)).saved,
        if (ref.exists(searchFilterPreferencesProvider))
          (await ref.read(searchFilterPreferencesProvider.future)).saved,
        if (ref.exists(commentFilterPreferencesProvider))
          (await ref.read(commentFilterPreferencesProvider.future)).saved,
      ]);
    },
    pruneImageFavorites: () async {
      if (ref.exists(imageFavoritesRepositoryProvider)) {
        await ref.read(imageFavoritesRepositoryProvider).prune();
      }
    },
    restoreSourceDisplays: () async {
      await ref.read(sourceRepositoryProvider)?.registry.restoreDisplays();
    },
    reloadSettings: () async {
      await Future.wait([
        ref.read(themePreferencesProvider).reload(),
        ref.read(homePreferencesProvider).reload(),
        ref.read(comicCardPreferencesProvider).reload(),
        ref.read(readerPreferencesProvider).reload(),
        ref.read(downloadRepositoryProvider)?.reloadPreferences() ??
            Future<void>.value(),
        ref.read(tagTranslationProvider)?.reloadPreference() ??
            Future<void>.value(),
      ]);
    },
    invalidateLazySettings: () {
      // Replacement models remain lazy and own late-result cleanup.
      ref.invalidate(followingViewModelProvider);
      ref.invalidate(favoritePreferencesProvider);
      ref.invalidate(searchFilterPreferencesProvider);
      ref.invalidate(commentFilterPreferencesProvider);
      ref.invalidate(searchRepositoryProvider);
      ref.invalidate(categoryRepositoryProvider);
      ref.invalidate(exploreRepositoryProvider);
    },
  ),
  dependencies: [
    backupRepositoryProvider,
    followingViewModelProvider,
    sourceRepositoryProvider,
    imageFavoritesRepositoryProvider,
  ],
);
