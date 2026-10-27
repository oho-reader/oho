import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics.dart';
import '../local/local_controller.dart';

final readingContentProvider = FutureProvider.autoDispose<ReadingContent>((
  ref,
) async {
  final catalog = ref.watch(localCatalogProvider);
  final comics = await ref.watch(localComicsProvider.future);
  return ReadingContent.from(catalog, comics);
});
