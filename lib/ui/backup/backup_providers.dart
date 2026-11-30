import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_coordinator.dart';
import 'package:oho/ui/following/following_view_model.dart';

final backupCoordinatorProvider = Provider<BackupCoordinator>(
  (ref) => BackupCoordinator(
    ref.watch(backupRepositoryProvider),
    waitForPendingSaves: () async {
      if (ref.exists(imageFavoritesRepositoryProvider)) {
        await ref.read(imageFavoritesRepositoryProvider).saved;
      }
    },
    pruneImageFavorites: () async {
      if (ref.exists(imageFavoritesRepositoryProvider)) {
        await ref.read(imageFavoritesRepositoryProvider).prune();
      }
    },
    restoreSourceDisplays: () async {
      await ref.read(sourceRepositoryProvider)?.registry.restoreDisplays();
    },
    invalidateAfterRestore: () => ref.invalidate(followingViewModelProvider),
  ),
  dependencies: [
    backupRepositoryProvider,
    followingViewModelProvider,
    sourceRepositoryProvider,
    imageFavoritesRepositoryProvider,
  ],
);
