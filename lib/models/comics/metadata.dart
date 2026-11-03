import 'dart:convert';

import '../../database/repositories/comic_metadata.dart';
import 'comics.dart';

/// Refreshes local library snapshots without creating or moving any records.
class ComicMetadata {
  ComicMetadata(this._repository);
  final ComicMetadataRepository _repository;

  Future<void> replace(ComicSummary summary) => _repository.replace(
    source: summary.sourceId,
    id: summary.id,
    title: summary.title,
    coverUrl: summary.coverUrl,
    json: jsonEncode(summary.toJson()),
  );
}
