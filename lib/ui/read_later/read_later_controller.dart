import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';

final readLaterEntriesProvider = StreamProvider.autoDispose<List<ComicSummary>>(
  (ref) => ref.watch(readLaterProvider)?.watch() ?? Stream.value(const []),
  dependencies: [readLaterProvider],
);
