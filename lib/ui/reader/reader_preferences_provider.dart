import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/reader.dart';

final readerSettingsProvider =
    NotifierProvider<ReaderPreferencesNotifier, ReaderSettings>(
      ReaderPreferencesNotifier.new,
    );

/// Both reader entrances observe the same application-owned settings model.
class ReaderPreferencesNotifier extends Notifier<ReaderSettings> {
  @override
  ReaderSettings build() {
    final model = ref.watch(readerPreferencesProvider);
    void onChanged() => state = model.settings;
    model.addListener(onChanged);
    ref.onDispose(() => model.removeListener(onChanged));
    return model.settings;
  }

  Future<void> setMode(ReadingMode mode) =>
      ref.read(readerPreferencesProvider).setMode(mode);

  Future<void> setPreloadPages(int count) =>
      ref.read(readerPreferencesProvider).setPreloadPages(count);

  Future<void> setTapToTurn(bool enabled) =>
      ref.read(readerPreferencesProvider).setTapToTurn(enabled);

  Future<void> setDoubleTapZoom(bool enabled) =>
      ref.read(readerPreferencesProvider).setDoubleTapZoom(enabled);

  Future<void> setLongPressZoom(bool enabled) =>
      ref.read(readerPreferencesProvider).setLongPressZoom(enabled);
}
