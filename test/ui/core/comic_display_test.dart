import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

class _Sources extends ChangeNotifier implements SourceRegistry {
  bool get listening => hasListeners;
  bool available = true;
  bool disposed = false;
  SourceDisplay declaration = SourceDisplay.fromJson({
    'fields': {
      'tags': {'label': 'Tags', 'type': 'text', 'action': 'search'},
    },
    'list': {
      'tags': ['tags'],
    },
    'detail': ['tags'],
    'capabilities': {},
  });
  @override
  SourceDisplay? display(String id) => declaration;
  @override
  String? tagSystem(String id) => 'ehtag';
  @override
  List<SearchSource> get searchable =>
      available ? [const SearchSource('site', 'Site', 'revision')] : [];
  @override
  List<CategorySource> get categorySources => [];
  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Translation extends ChangeNotifier implements TagTranslationRepository {
  bool get listening => hasListeners;
  String translated = 'Translated';
  bool disposed = false;
  @override
  String label(ComicTag tag, {required String? tagSystem}) => translated;
  @override
  String groupLabel(
    String original,
    List<ComicTag> tags, {
    required String? tagSystem,
  }) => 'Translated group';
  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _comic = ComicSummary(
  sourceId: 'site',
  id: 'comic',
  title: 'Comic',
  fields: {
    'tags': ComicField(
      state: 'value',
      items: [ComicDisplayItem(text: 'Original', query: 'tag:original')],
    ),
  },
);

void main() {
  test(
    'resolved projection preserves feature-owned annotations and actions',
    () {
      final sources = _Sources();
      final translation = _Translation();
      addTearDown(sources.dispose);
      addTearDown(translation.dispose);
      final display = ComicDisplay(sources, translation);
      void open() {}
      final original = ComicListEntry(
        id: 'comic',
        title: 'Comic',
        cover: const SizedBox(),
        onOpen: open,
        summary: _comic,
        identity: _comic.identity,
        isFavorite: true,
        footer: 'Progress',
        coverLabel: 'Reading',
        badge: 'Local',
        chapters: const [ComicChapterSelection('chapter', 'Chapter')],
      );
      final prepared = display.prepare([original]).single;
      expect(prepared.tagLabels, ['Translated']);
      expect(prepared.isFavorite, isTrue);
      expect(prepared.footer, 'Progress');
      expect(prepared.coverLabel, 'Reading');
      expect(prepared.badge, 'Local');
      expect(prepared.onOpen, same(open));
      expect(prepared.chapters, same(original.chapters));
      final tag = prepared.projection!.tags.single;
      expect(display.canOpen(_comic, tag), isTrue);
      expect(display.groupLabel(_comic, 'Tags', [tag]), 'Translated group');
      sources.available = false;
      expect(display.canOpen(_comic, tag), isFalse);
      expect(original.projection, isNull);
      expect(_comic.fields['tags']!.items.single.text, 'Original');
    },
  );

  test('provider follows declaration and translation changes and removes borrowed listeners', () async {
    final sources = _Sources();
    final translation = _Translation();
    final container = ProviderContainer(
      overrides: [
        sourceRegistryProvider.overrideWithValue(sources),
        tagTranslationProvider.overrideWithValue(translation),
      ],
    );
    final subscription = container.listen(comicDisplayProvider, (_, _) {});
    expect(
      container.read(comicDisplayProvider).project(_comic).tags,
      hasLength(1),
    );
    translation.translated = 'Updated';
    translation.notifyListeners();
    await container.pump();
    final display = container.read(comicDisplayProvider);
    expect(
      display.label(_comic, display.project(_comic).tags.single),
      'Updated',
    );
    sources.declaration = SourceDisplay.empty;
    sources.notifyListeners();
    await container.pump();
    expect(container.read(comicDisplayProvider).project(_comic).tags, isEmpty);
    subscription.close();
    container.dispose();
    expect(sources.listening, isFalse);
    expect(translation.listening, isFalse);
    expect(sources.disposed, isFalse);
    expect(translation.disposed, isFalse);
    sources.dispose();
    translation.dispose();
  });
}
