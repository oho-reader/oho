import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/preferences/search_filter_preferences.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

/// Resolves source declarations and translations before widgets render them.
final comicDisplayProvider = Provider<ComicDisplay>((ref) {
  final sources = ref.watch(sourceRegistryProvider);
  final translation = ref.watch(tagTranslationProvider);
  sources?.addListener(ref.invalidateSelf);
  translation?.addListener(ref.invalidateSelf);
  ref.onDispose(() {
    sources?.removeListener(ref.invalidateSelf);
    translation?.removeListener(ref.invalidateSelf);
  });
  return ComicDisplay(sources, translation);
}, dependencies: [sourceRegistryProvider, tagTranslationProvider]);

class ComicDisplay {
  const ComicDisplay(this._sources, this._translation);

  final SourceRegistry? _sources;
  final TagTranslationRepository? _translation;

  String label(ComicSummary comic, ComicDisplayEntry item) =>
      _translation?.label(
        item.toComicTag(),
        tagSystem: _sources?.tagSystem(comic.sourceId),
      ) ??
      item.text!;

  String groupLabel(
    ComicSummary comic,
    String group,
    List<ComicDisplayEntry> items,
  ) =>
      _translation?.groupLabel(group, [
        for (final item in items) item.toComicTag(),
      ], tagSystem: _sources?.tagSystem(comic.sourceId)) ??
      group;

  bool canOpen(ComicSummary comic, ComicDisplayEntry item) =>
      (item.action == 'search' &&
          item.query != null &&
          (_sources?.searchable.any((s) => s.id == comic.sourceId) ?? false)) ||
      (item.action == 'list' &&
          item.target != null &&
          (_sources?.categorySources.any((s) => s.id == comic.sourceId) ??
              false));

  ComicProjection project(ComicSummary comic) => ComicProjection.from(
    comic,
    comic.sourceId == 'local'
        ? importedComicDisplay
        : _sources?.display(comic.sourceId) ?? SourceDisplay.empty,
    label: (item) => label(comic, item),
  );

  bool hides(SearchFilterPreferences settings, ComicSummary comic) =>
      settings.hides(comic, display: _sources?.display(comic.sourceId));

  List<ComicListEntry> prepare(List<ComicListEntry> entries) => [
    for (final entry in entries) _prepare(entry),
  ];

  ComicListEntry _prepare(ComicListEntry entry) {
    final comic = entry.summary;
    if (comic == null) return entry;
    final projection = project(comic);
    return entry.copyWith(
      projection: projection,
      tagLabels: [for (final item in projection.tags) label(comic, item)],
    );
  }
}
