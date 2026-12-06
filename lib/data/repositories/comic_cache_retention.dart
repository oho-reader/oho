import 'dart:async';

import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/read_later_repository.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/domain/download.dart';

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
    void watch(int index, Stream<Set<String>>? stream) {
      if (stream == null) {
        _owners[index] = {};
        return;
      }
      _subscriptions.add(
        stream.listen((keys) {
          _owners[index] = keys;
          _sync();
        }, onError: onError),
      );
    }

    watch(0, favorites?.watchKeys());
    watch(1, history?.watchKeys());
    watch(2, readLater?.watchKeys());
    watch(4, following?.watchKeys());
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
