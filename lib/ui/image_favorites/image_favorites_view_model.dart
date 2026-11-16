import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/preferences/image_favorites_preferences.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/image_favorites_repository.dart';
import 'package:oho/data/services/images/save_image.dart';
import 'package:oho/domain/image_favorite.dart';

final imageFavoritesProvider = StreamProvider.autoDispose<List<ImageFavorite>>(
  (ref) => ref.watch(imageFavoritesRepositoryProvider).watch(),
  dependencies: [imageFavoritesRepositoryProvider],
);

final imageSaveDestinationProvider =
    Provider<Future<ImageSaveDestination?> Function()>(
      (ref) => ImageSaveDestination.pick,
    );

final imageFavoritesViewModelProvider = Provider.autoDispose((ref) {
  final model = ImageFavoritesViewModel(
    repository: ref.watch(imageFavoritesRepositoryProvider),
    preferences: ImageFavoritesPreferences(ref.watch(preferencesStoreProvider)),
    pickDestination: ref.watch(imageSaveDestinationProvider),
  );
  ref.onDispose(model.dispose);
  return model;
}, dependencies: [imageFavoritesRepositoryProvider]);

class ImageBatchResult {
  const ImageBatchResult(this.succeeded, this.failed);
  final int succeeded;
  final int failed;
}

class ImageFavoritesViewModel extends ChangeNotifier {
  ImageFavoritesViewModel({
    required this.repository,
    required this.preferences,
    required this.pickDestination,
  }) {
    ready = _loadLayout();
  }

  final ImageFavoritesRepository repository;
  final ImageFavoritesPreferences preferences;
  final Future<ImageSaveDestination?> Function() pickDestination;
  late final Future<void> ready;
  bool _disposed = false;
  bool _layoutChanged = false;
  Future<void> _layoutWrite = Future.value();
  bool masonry = false;
  String? sourceId;
  String? comicKey;
  bool selecting = false;
  final Set<String> _selected = {};
  Set<String> get selected => UnmodifiableSetView(_selected);
  bool busy = false;
  int completed = 0;
  int total = 0;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadLayout() async {
    try {
      final value = await preferences.loadMasonry();
      if (!_disposed && !_layoutChanged) {
        masonry = value;
        _changed();
      }
    } catch (_) {
      // Unavailable preferences must not prevent browsing saved images.
    }
  }

  Future<void> toggleLayout() async {
    masonry = !masonry;
    _layoutChanged = true;
    final value = masonry;
    _changed();
    final write = _layoutWrite.then((_) => preferences.setMasonry(value));
    _layoutWrite = write.catchError((Object _) {});
    await write;
  }

  List<ImageFavorite> filter(List<ImageFavorite> items) => items
      .where(
        (item) =>
            (sourceId == null || item.comic.sourceId == sourceId) &&
            (comicKey == null || item.comic.identity.key == comicKey),
      )
      .toList();

  void setSource(String? value, List<ImageFavorite> items) {
    if (selecting || busy) return;
    sourceId = value;
    if (comicKey != null &&
        !items.any(
          (item) =>
              item.comic.identity.key == comicKey &&
              (value == null || item.comic.sourceId == value),
        )) {
      comicKey = null;
    }
    _changed();
  }

  void setComic(String? value) {
    if (selecting || busy) return;
    comicKey = value;
    _changed();
  }

  void toggleSelecting() {
    if (busy) return;
    selecting = !selecting;
    _selected.clear();
    _changed();
  }

  void toggle(String key) {
    if (busy) return;
    if (!_selected.remove(key)) _selected.add(key);
    _changed();
  }

  void selectAll(List<ImageFavorite> items) {
    if (busy) return;
    _selected.addAll(items.map((item) => item.key));
    _changed();
  }

  void clearSelection() {
    if (busy) return;
    _selected.clear();
    _changed();
  }

  void invertSelection(List<ImageFavorite> items) {
    if (busy) return;
    final inverted = items
        .map((item) => item.key)
        .where((key) => !_selected.contains(key))
        .toSet();
    _selected
      ..clear()
      ..addAll(inverted);
    _changed();
  }

  Future<ImageBatchResult?> runBatch(
    List<ImageFavorite> items, {
    required bool remove,
  }) async {
    if (busy) return null;
    final targets = items
        .where((item) => _selected.contains(item.key))
        .toList();
    if (targets.isEmpty) return null;
    busy = true;
    completed = 0;
    total = targets.length;
    _changed();
    var succeeded = 0;
    final failed = <String>{};
    try {
      final destination = remove ? null : await pickDestination();
      if (!remove && destination == null) return null;
      for (final item in targets) {
        try {
          if (remove) {
            await repository.remove(item);
          } else {
            await destination!.save(await repository.image(item));
          }
          succeeded++;
        } catch (_) {
          failed.add(item.key);
        }
        completed++;
        _changed();
      }
      if (remove) {
        _selected
          ..clear()
          ..addAll(failed);
        if (failed.isEmpty) selecting = false;
      }
      return ImageBatchResult(succeeded, failed.length);
    } finally {
      busy = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
