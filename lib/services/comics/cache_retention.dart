import 'dart:async';

import '../../models/favorites/favorites.dart';
import '../../models/history/history.dart';
import '../../models/read_later/read_later.dart';
import '../downloads/downloads.dart';
import 'cache.dart';

/// Keeps cache retention tied to business records, not the page loading a cover.
/// Waits for every initial snapshot before releasing restored disk entries.
class ComicCacheRetention {
  ComicCacheRetention(
    this.cache, {
    Favorites? favorites,
    History? history,
    ReadLater? readLater,
    DownloadService? downloads,
    required void Function(Object, StackTrace) onError,
  }) : _downloads = downloads {
    void watch<T>(int index, Stream<T>? stream, Set<String> Function(T) keys) {
      if (stream == null) {
        _owners[index] = {};
        return;
      }
      _subscriptions.add(
        stream.listen((value) {
          _owners[index] = keys(value);
          _sync();
        }, onError: onError),
      );
    }

    watch(
      0,
      favorites?.watch(),
      (value) => {for (final comic in value.comics) comic.identity.key},
    );
    watch(
      1,
      history?.watch(),
      (value) => {for (final comic in value) comic.identity.key},
    );
    watch(
      2,
      readLater?.watch(),
      (value) => {for (final comic in value) comic.identity.key},
    );
    downloads?.addListener(_downloadsChanged);
    _downloadsChanged();
  }

  final ComicCache cache;
  final DownloadService? _downloads;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _owners = <Set<String>?>[null, null, null, null];
  bool _closed = false;

  void _downloadsChanged() {
    _owners[3] = {
      for (final task in _downloads?.tasks ?? <DownloadTask>[])
        task.content.comic.identity.key,
      for (final content in _downloads?.chapters ?? <DownloadContent>[])
        content.comic.identity.key,
    };
    _sync();
  }

  void _sync() {
    if (_closed || _owners.any((keys) => keys == null)) return;
    cache.retain({for (final keys in _owners) ...keys!});
  }

  Future<void> close() async {
    _closed = true;
    _downloads?.removeListener(_downloadsChanged);
    await Future.wait(
      _subscriptions.map((subscription) => subscription.cancel()),
    );
  }
}
