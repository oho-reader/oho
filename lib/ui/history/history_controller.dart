import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/history/history.dart';

final historyEntriesProvider = StreamProvider.autoDispose<List<HistoryEntry>>((
  ref,
) {
  return ref.watch(historyProvider)?.watch() ?? Stream.value(const []);
}, dependencies: [historyProvider]);
