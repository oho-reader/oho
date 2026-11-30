import 'dart:async';

import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/read_later_repository.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/favorites.dart';

/// Keeps cache retention tied to business records, not the page loading a cover.
/// Waits for every initial snapshot before releasing restored disk entries.
class ComicCacheRetention {
  ComicCacheRetention(
    this.cache, {
    this.covers,
    FavoritesRepository? favorites,
    HistoryRepository? history,
    ReadLaterRepository? readLater,
    FollowingRepository? following,
    DownloadRepository? downloads,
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
    watch(
      4,
      following?.watch(),
      (value) => {for (final entry in value) entry.comic.identity.key},
    );
    downloads?.addListener(_downloadsChanged);
    _downloadsChanged();
  }

  final ComicCache cache;
  final CoverCache? covers;
  final DownloadRepository? _downloads;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _owners = <Set<String>?>[null, null, null, null, null];
  bool _closed = false;

  void _downloadsChanged() {
    _owners[3] = {
      for (final task in _downloads?.tasks ?? <DownloadTask>[])
        task.content.comic.identity.key,
      for (final content in _downloads?.chapters ?? <ChapterDownloadInfo>[])
        content.comic.identity.key,
    };
    _sync();
  }

  void _sync() {
    if (_closed || _owners.any((keys) => keys == null)) return;
    final keys = {for (final keys in _owners) ...keys!};
    cache.retain(keys);
    covers?.retain(keys);
  }

  Future<void> close() async {
    _closed = true;
    _downloads?.removeListener(_downloadsChanged);
    await Future.wait(
      _subscriptions.map((subscription) => subscription.cancel()),
    );
  }
}
