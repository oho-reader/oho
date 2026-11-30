import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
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
  int recommendationRequests = 0;
  bool hasRecommendations = false;
  String mode = 'gallery';
  Future<Object?> Function() recommendationResponse = () async => {
    'items': <Object?>[],
  };
  Object? coverError;

  @override
  bool supports(String method) =>
      method == 'getRecommendations' && hasRecommendations;

  @override
  Future<Uint8List> readCover(String url) async {
    if (coverError != null) throw coverError!;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  String get readingMode => mode;

  @override
  Future<Object?> call(String method, [Map<String, Object?> args = const {}]) {
    if (method == 'getRecommendations') {
      recommendationRequests++;
      return recommendationResponse();
    }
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
  int version = 0;
  Uint8List? publishedCover;

  @override
  bool ownsCover(ComicIdentity comic) => true;

  @override
  int coverVersion(ComicIdentity comic) => version;

  @override
  Future<void> replaceCover(
    ComicIdentity comic,
    Uint8List? bytes,
    Future<void> Function() commit,
  ) async {
    await commit();
    replacements++;
    version++;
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
  late CoverCache covers;
  late _Downloads downloads;
  late ComicRepository repository;

  setUp(() {
    source = _Source();
    cache = ComicCache();
    covers = CoverCache();
    downloads = _Downloads();
    repository = ComicRepository(
      sources: _Sources(source),
      downloads: downloads,
      cache: cache,
      covers: covers,
    );
  });

  tearDown(() async {
    await covers.close();
    await cache.close();
  });

  test('fresh details carry a complete reusable directory without another source call', () async {
    source.mode = 'chapters';
    source.respond = () async => {
      'id': 'book',
      'title': 'Fresh title',
      'fields': <String, Object?>{},
      'chapters': [
        {'id': 'first', 'title': 'First', 'order': 1},
        {'id': 'second', 'title': 'Second', 'order': 2},
      ],
    };
    final details = await repository.details(_summary);
    final directory = repository.directoryFromDetails(details);
    expect(directory.complete, isTrue);
    expect(await directory.first(), 'first');
    expect(await directory.adjacent('first', 1), 'second');
    await directory.loadAll();
    expect(source.requests, 1);
    expect(details.summary.toJson().containsKey('chapters'), isFalse);
    final direct = repository.directory(_summary.identity);
    await direct.loadAll();
    expect(direct.items.length, 2);
    expect(
      source.requests,
      2,
      reason: 'Directory-only entry point uses one full detail request',
    );
  });

  test(
    'recommendations use an optional independent hook and never reload detail',
    () async {
      expect(
        await repository.supportsRecommendations(_summary.identity),
        isFalse,
      );
      source.hasRecommendations = true;
      expect(
        await repository.supportsRecommendations(_summary.identity),
        isTrue,
      );
      source.recommendationResponse = () async => {
        'items': [
          {
            'id': 'other',
            'title': 'Other comic',
            'fields': <String, Object?>{},
            'readingMode': 'gallery',
          },
        ],
      };
      final result = await repository.recommendations(_summary.identity);
      expect(result.single.id, 'other');
      expect(source.requests, 0);
      expect(source.recommendationRequests, 1);
      final error = StateError('Recommendations unavailable');
      source.recommendationResponse = () async => throw error;
      await expectLater(
        repository.recommendations(_summary.identity),
        throwsA(same(error)),
      );
      expect(source.requests, 0);
    },
  );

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
      final before = repository.coverKey(_summary);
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
      expect(repository.coverKey(_summary), isNot(before));
    },
  );

  test(
    'failed cover staging preserves published cover and refresh epoch',
    () async {
      final before = repository.coverKey(_summary);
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
      expect(repository.coverKey(_summary), before);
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
        await cache.replaceDetails(ComicDetails(_summary));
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
