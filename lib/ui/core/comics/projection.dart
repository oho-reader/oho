import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/domain/source_display.dart';

/// Resolves the source-owned plan, not a detail cache or page-specific override.
ComicProjection projectComic(
  ComicSummary comic,
  SourceRegistry? sources, {
  String Function(ComicDisplayEntry)? label,
}) => ComicProjection.from(
  comic,
  comic.sourceId == 'local'
      ? importedComicDisplay
      : sources?.display(comic.sourceId) ?? SourceDisplay.empty,
  label: label,
);
