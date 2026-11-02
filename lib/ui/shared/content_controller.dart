import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/comics/comics.dart';
import '../local/local_controller.dart';

final readingContentProvider = FutureProvider<ComicsService>(
  (ref) async {
    final catalog = ref.watch(localCatalogProvider);
    final comics = await ref.watch(localComicsProvider.future);
    return ComicsService(
      local: catalog,
      sources: ref.watch(sourceCatalogProvider),
      downloads: ref.watch(downloadsProvider),
      localRecords: comics,
      cache: ref.watch(sharedComicCacheProvider),
    );
  },
  dependencies: [
    localCatalogProvider,
    sourceCatalogProvider,
    downloadsProvider,
    localComicsProvider,
    sharedComicCacheProvider,
  ],
);
