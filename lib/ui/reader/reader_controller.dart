import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/reader/reader.dart';

final readerControllerProvider =
    NotifierProvider<ReaderController, ReaderSettings>(ReaderController.new);

/// Both reader entrances observe the same application-owned settings model.
class ReaderController extends Notifier<ReaderSettings> {
  @override
  ReaderSettings build() {
    final model = ref.watch(readerSettingsModelProvider);
    void onChanged() => state = model.settings;
    model.addListener(onChanged);
    ref.onDispose(() => model.removeListener(onChanged));
    return model.settings;
  }

  Future<void> setMode(ReadingMode mode) =>
      ref.read(readerSettingsModelProvider).setMode(mode);

  Future<void> setPreloadPages(int count) =>
      ref.read(readerSettingsModelProvider).setPreloadPages(count);
}
