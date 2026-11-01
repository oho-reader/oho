import 'dart:convert';

import '../../database/repositories/read_later.dart';
import '../comics/comics.dart';

/// A persistent reading queue, independent of favorites and reading history.
class ReadLater {
  ReadLater(this._repository);
  final ReadLaterRepository _repository;

  Stream<List<ComicSummary>> watch() => _repository.watch().map(
    (rows) => [
      for (final row in rows)
        row.summaryJson != null
            ? ComicSummary.fromJson(
                row.source,
                jsonDecode(row.summaryJson!) as Map,
              )
            : ComicSummary(
                sourceId: row.source,
                id: row.comicId,
                title: row.title,
                coverUrl: row.coverUrl,
              ),
    ],
  );

  Future<void> add(ComicSummary comic) => _repository.add(
    source: comic.sourceId,
    comicId: comic.id,
    title: comic.title,
    coverUrl: comic.coverUrl,
    summaryJson: jsonEncode(comic.toJson()),
  );

  Future<void> delete(Iterable<ComicIdentity> comics) => _repository.delete(
    comics.map((comic) => (source: comic.source, id: comic.id)),
  );
}
