import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/source.dart';

const _summary = ComicSummary(sourceId: 'site', id: 'book', title: 'Old title');

class _Source implements SourceInstance {
  Future<Object?> Function() respond = () async => {
    'id': 'book',
    'title': 'Fresh title',
    'fields': <String, Object?>{},
  };
  int requests = 0;
  Object? coverError;

  @override
  Future<Uint8List> readCover(String url) async {
    if (coverError != null) throw coverError!;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  String get readingMode => 'gallery';

  @override
  Future<Object?> call(String method, [Map<String, Object?> args = const {}]) {
    expect(method, 'getComic');
    requests++;
    return respond();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registry implements SourceRegistry {
  @override
  List<CategorySource> get categorySources => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources implements SourceRepository {
  _Sources(this.plugin);
  final _Source plugin;

  @override
  SourceRegistry get registry => _Registry();

  @override
  Future<SourceInstance> load(String id) async => plugin;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downloads implements DownloadRepository {
  int replacements = 0;
  Uint8List? publishedCover;

  @override
  Future<void> replaceCover(
    ComicIdentity comic,
    Uint8List? bytes,
    Future<void> Function() commit,
  ) async {
    await commit();
    replacements++;
    publishedCover = bytes;
  }

  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) => [
    ChapterDownloadInfo(
      'download',
      _summary,
      const ChapterInfo(id: 'chapter', title: 'Chapter', order: 0),
      1,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Source source;
  late ComicCache cache;
  late _Downloads downloads;
  late ComicRepository repository;

  setUp(() {
    source = _Source();
    cache = ComicCache();
    downloads = _Downloads();
    repository = ComicRepository(
      sources: _Sources(source),
      downloads: downloads,
      cache: cache,
    );
  });

  tearDown(() async {
    await cache.close();
  });

  for (final code in ['notFound', 'requestFailed']) {
    test('$code remains an error when downloaded chapters exist', () async {
      final error = SourceException(code, 'Unavailable');
      source.respond = () async => throw error;
      cache.rememberDetails('site', _summary.toJson());
      await expectLater(
        repository.details(_summary, previousDetails: ComicDetails(_summary)),
        throwsA(same(error)),
      );
      expect(source.requests, 1);
    });
  }

  test(
    'every detail request uses only fresh response display fields',
    () async {
      final stale = ComicSummary.fromJson('site', {
        'id': 'book',
        'title': 'Stale title',
        'coverUrl': 'https://old.invalid/cover',
        'readingMode': 'chapters',
        'fields': {
          'author': {
            'state': 'value',
            'items': [
              {'text': 'Old author'},
            ],
          },
        },
      });
      cache.rememberDetails('site', stale.toJson());
      source.respond = () async => {
        'id': 'book',
        'title': 'Fresh title',
        'fields': {
          'author': {'state': 'unavailable', 'reason': 'notProvidedByEndpoint'},
        },
      };
      for (var request = 0; request < 2; request++) {
        final result = await repository.details(
          stale,
          previousDetails: ComicDetails(stale),
        );
        expect(result.summary.title, 'Fresh title');
        expect(result.summary.coverUrl, isNull);
        expect(result.readingMode, 'gallery');
        expect(result.summary.fields['author']!.state, 'unavailable');
      }
      expect(source.requests, 2);
    },
  );

  test(
    'manual refresh stages covers without replacing canonical content',
    () async {
      final before = repository.thumbnailKey(_summary);
      source.respond = () async => {
        'id': 'book',
        'title': 'Fresh title',
        'coverUrl': 'https://fresh.invalid/cover',
        'fields': <String, Object?>{},
      };
      final result = await repository.refreshInformation(_summary);
      expect(result.details.summary.title, 'Fresh title');
      expect(result.directory.complete, isTrue);
      expect(downloads.replacements, 1);
      expect(downloads.publishedCover, [1, 2, 3]);
      expect(repository.thumbnailKey(_summary), isNot(before));
    },
  );

  test(
    'failed cover staging preserves published cover and refresh epoch',
    () async {
      final before = repository.thumbnailKey(_summary);
      final error = StateError('Cover unavailable');
      source.coverError = error;
      source.respond = () async => {
        'id': 'book',
        'title': 'Fresh title',
        'coverUrl': 'https://fresh.invalid/cover',
        'fields': <String, Object?>{},
      };
      await expectLater(
        repository.refreshInformation(_summary),
        throwsA(same(error)),
      );
      expect(downloads.replacements, 0);
      expect(repository.thumbnailKey(_summary), before);
    },
  );

  for (final byIdentity in [false, true]) {
    test(
      'cache epoch never substitutes another response: $byIdentity',
      () async {
        final pending = Completer<Object?>();
        source.respond = () => pending.future;
        final request = byIdentity
            ? repository.detailsByIdentity(_summary.identity)
            : repository.details(_summary);
        await Future<void>.delayed(Duration.zero);
        await cache.replaceDetails(ComicDetails(_summary), '', null);
        pending.complete({
          'id': 'book',
          'title': 'Fresh title',
          'fields': <String, Object?>{},
        });
        final result = await request;
        expect(result.summary.title, 'Fresh title');
        expect(result.readingMode, 'gallery');
      },
    );
  }
}
