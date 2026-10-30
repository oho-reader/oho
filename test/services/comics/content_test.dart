import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/repositories/local.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/services/reader/reader.dart';
import 'package:oho/models/sources/api.dart';

import '../../support/explore_fixture.dart';
import '../../support/local_archive.dart';

Map chapter(int i) => {'id': '$i', 'title': 'Chapter $i', 'order': i};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test('Local and source comics share details, directory, cover, reading and progress interfaces', () async {
    final fixture = ExploreFixture();
    await fixture.initialize();
    addTearDown(fixture.close);
    final local = LocalComicsService(
      LocalComicsModel(LocalCatalogRepository(fixture.database)),
      Directory('${fixture.directory.path}/comics'),
    );
    await local.initialize();
    final imported = await local.importArchive(
      'Local.cbz',
      Stream.value(
        comicZip({
          '1.png': [7, 8],
        }),
      ),
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.add([7, 8]);
      await request.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}/page';
    final remote = ComicSummary(
      sourceId: 'alpha',
      id: imported.id,
      title: 'Remote',
      coverUrl: url,
    );
    fixture.onContent = (method, args) {
      switch (method) {
        case 'getComic':
          return {'id': imported.id, 'title': 'Remote', 'coverUrl': url};
        case 'getChapters':
          return {
            'items': [
              {'id': 'main', 'title': 'Remote', 'order': 1},
            ],
            'nextCursor': null,
          };
        case 'getChapter':
          return {
            'title': 'Remote',
            'pages': [
              {'id': '1'},
            ],
          };
        case 'resolveImage':
          return {'url': url};
        default:
          throw StateError(method);
      }
    };
    final comics = ComicsService(local: local, sources: fixture.sources);
    final history = History(HistoryRepository(fixture.database));
    for (final summary in [imported.summary, remote]) {
      final details = await comics.details(summary);
      expect(details.summary.identity.key, summary.identity.key);
      expect(details.summary.title, summary.title);
      final directory = comics.directory(summary.identity);
      final first = await directory.first();
      expect(first, 'main');
      expect(directory.complete, isTrue);
      expect(await directory.adjacent(first, 1), isNull);
      final chapter = await comics.chapter(summary.identity, first);
      expect(chapter.title, summary.title);
      expect(chapter.pageCount, 1);
      expect(await chapter.readPage(0), [7, 8]);
      expect(await comics.cover(summary), [7, 8]);
      expect(await comics.thumbnail(summary), [7, 8]);
      // Entries without a saved cover URL resolve source details first.
      expect(
        await comics.thumbnail(
          ComicSummary(
            sourceId: summary.sourceId,
            id: summary.id,
            title: summary.title,
          ),
        ),
        [7, 8],
      );
      final session = await ReadingSession.prepare(
        comic: summary.identity,
        loadChapter: (id) => comics.chapter(summary.identity, id),
        directory: directory,
        history: history,
      );
      session.progress.report(const ReadingPosition(pageOffset: 0.25));
      await session.progress.flush();
      final resumed = await ReadingSession.prepare(
        comic: summary.identity,
        loadChapter: (id) => comics.chapter(summary.identity, id),
        directory: directory,
        history: history,
      );
      expect(resumed.chapter.title, summary.title);
      expect(resumed.position.pageOffset, 0.25);
    }
    expect((await history.find(imported.summary.identity))!.title, 'Local');
    expect((await history.find(remote.identity))!.title, 'Remote');
    await local.delete({imported.id});
    await expectLater(
      comics.details(imported.summary),
      throwsA(isA<SourceException>()),
    );
    await expectLater(comics.chapter(remote.identity, 'main'), completes);
  });

  test('Missing optional covers return no image instead of throwing', () async {
    final fixture = ExploreFixture();
    await fixture.initialize();
    addTearDown(fixture.close);
    const summary = ComicSummary(
      sourceId: 'alpha',
      id: 'coverless',
      title: 'No cover',
    );
    final comics = ComicsService(sources: fixture.sources);
    expect(await comics.cover(summary), isNull);
    for (final data in [
      {'id': 'coverless', 'title': 'No cover'},
      {'id': 'coverless', 'title': 'No cover', 'coverUrl': null},
    ]) {
      fixture.onContent = (method, args) {
        expect(method, 'getComic');
        return data;
      };
      expect(await comics.thumbnail(summary), isNull);
    }
  });

  test(
    'Details preserve omitted summary and detail fields, but null clears them',
    () {
      final summary = ComicSummary.fromJson('source', {
        'id': 'comic',
        'title': 'Summary',
        'coverUrl': 'https://example.org/cover',
        'tags': [
          {'kind': 'author', 'name': 'Author'},
          {'kind': 'genre', 'name': 'Tag'},
        ],
      });
      final details = ComicDetails.merge(summary, {
        'id': 'comic',
        'title': 'Detail',
        'description': 'Description',
        'status': '连载中',
      });
      expect(details.summary.authors, ['Author']);
      expect(details.summary.tagNames, ['Tag']);
      final refreshed = ComicDetails.merge(details.summary, {
        'id': 'comic',
        'title': 'Updated',
      }, previousDetails: details);
      expect(refreshed.description, 'Description');
      expect(refreshed.status, '连载中');
      final cleared = ComicDetails.merge(refreshed.summary, {
        'id': 'comic',
        'title': 'Updated',
        'tags': null,
        'coverUrl': null,
        'description': null,
        'status': null,
      }, previousDetails: refreshed);
      expect(cleared.summary.authors, isEmpty);
      expect(cleared.summary.coverUrl, isNull);
      expect(cleared.description, isNull);
      expect(cleared.status, isNull);
      expect(
        () => ComicDetails.merge(summary, {'id': 'wrong', 'title': 'Wrong'}),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test(
    'Source tag groups, semantics, targets and ordering survive detail merges',
    () {
      final tags = [
        {
          'kind': 'parody',
          'name': 'Series',
          'group': '原作',
          'target': {'kind': 'tag', 'id': 'series'},
        },
        {'kind': 'author', 'name': 'Artist', 'group': '制作'},
        {'kind': 'custom', 'name': 'Other series', 'group': '原作'},
        {'kind': 'custom', 'name': 'Ungrouped'},
      ];
      final summary = ComicSummary.fromJson('first-source', {
        'id': 'comic',
        'title': 'Title',
        'tags': tags,
      });
      final merged = ComicDetails.merge(summary, {
        'id': 'comic',
        'title': 'Updated',
      });
      expect(merged.summary.tags.map((tag) => tag.toJson()), tags);
      expect(merged.summary.tagGroups.keys, ['原作', '制作', '标签']);
      expect(merged.summary.tagGroups['原作']!.map((tag) => tag.name), [
        'Series',
        'Other series',
      ]);
      final other = ComicSummary.fromJson('second-source', {
        'id': 'comic',
        'title': 'Title',
        'tags': [
          {'kind': 'author', 'name': 'Artist', 'group': 'artist'},
        ],
      });
      expect(other.tagGroups.keys, ['artist']);
      expect(
        ComicDetails.merge(merged.summary, {
          'id': 'comic',
          'title': 'Title',
          'tags': [],
        }).summary.tagGroups,
        isEmpty,
      );
    },
  );

  test('Directory shares concurrent requests and reads adjacent chapters across opaque pages', () async {
    final gate = Completer<Map>();
    final calls = <String?>[];
    final directory = ComicDirectoryService((cursor) async {
      calls.add(cursor);
      return cursor == null
          ? await gate.future
          : {
              'items': [chapter(3)],
              'nextCursor': null,
            };
    });
    final first = directory.loadNext();
    final second = directory.loadNext();
    expect(first, same(second));
    gate.complete({
      'items': [chapter(1), chapter(2)],
      'nextCursor': 'opaque',
    });
    await first;
    expect(await directory.first(), '1');
    expect(await directory.adjacent('1', -1), isNull);
    expect(await directory.adjacent('2', 1), '3');
    expect(await directory.adjacent('3', 1), isNull);
    expect(calls, [null, 'opaque']);
    expect(directory.complete, isTrue);
    await expectLater(
      directory.adjacent('removed', 1),
      throwsA(isA<SourceException>()),
    );
  });

  test('Failed pagination preserves previous pages and can retry', () async {
    var fail = true;
    final directory = ComicDirectoryService((cursor) async {
      if (cursor == null) {
        return {
          'items': [chapter(1)],
          'nextCursor': 'two',
        };
      }
      if (fail) throw StateError('offline');
      return {
        'items': [chapter(2)],
        'nextCursor': null,
      };
    });
    await directory.loadNext();
    await expectLater(directory.loadNext(), throwsStateError);
    expect(directory.items.map((c) => c.id), ['1']);
    fail = false;
    await directory.loadAll();
    expect(directory.items.map((c) => c.id), ['1', '2']);
  });

  test('Directory rejects repeated cursors, duplicate IDs and cross-page reverse order atomically', () async {
    for (final invalid in [
      {
        'items': [chapter(2)],
        'nextCursor': 'two',
      },
      {
        'items': [chapter(1)],
        'nextCursor': null,
      },
      {
        'items': [chapter(0)],
        'nextCursor': null,
      },
      {'items': [], 'nextCursor': 'three'},
    ]) {
      final directory = ComicDirectoryService(
        (cursor) async => cursor == null
            ? {
                'items': [chapter(1)],
                'nextCursor': 'two',
              }
            : invalid,
      );
      await directory.loadNext();
      await expectLater(directory.loadNext(), throwsA(isA<SourceException>()));
      expect(directory.items.map((c) => c.id), ['1']);
      expect(directory.complete, isFalse);
    }
    final empty = ComicDirectoryService(
      (_) async => {'items': [], 'nextCursor': null},
    );
    await expectLater(empty.first(), throwsA(isA<SourceException>()));
  });

  test('Source result boundary enforces finite ascending chapter order and unique IDs', () {
    for (final items in [
      [chapter(2), chapter(1)],
      [chapter(1), chapter(1)],
      [
        {'id': 'one', 'title': 'One', 'order': double.infinity},
      ],
    ]) {
      expect(
        () => validateSourceResult('getChapters', {
          'items': items,
          'nextCursor': null,
        }),
        throwsA(isA<SourceException>()),
      );
    }
  });

  test('Online chapter retries re-resolve original pages and use headers, cookies and transforms', () async {
    final fixture = ExploreFixture();
    await fixture.initialize();
    addTearDown(fixture.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final url = 'http://127.0.0.1:${server.port}/page';
    var requests = 0;
    var resolutions = 0;
    final seen = <Map<String, Object?>>[];
    server.listen((request) async {
      requests++;
      expect(request.headers.value('X-Image'), 'yes');
      expect(request.cookies.single.value, 'secret');
      if (requests == 1) {
        request.response.statusCode = 403;
      } else {
        request.response.add([1, 2, 3]);
      }
      await request.response.close();
    });
    await fixture.sources.load('alpha');
    // The last initialized fixture host belongs to beta; load its chapter below.
    await fixture.host!('cookies.set', {
      'url': url,
      'cookies': [
        {'name': 'session', 'value': 'secret'},
      ],
    });
    fixture.onContent = (method, args) {
      if (method == 'getChapter') {
        return {
          'title': 'Chapter',
          'pages': [
            {'id': 'page', 'token': 'original'},
          ],
        };
      }
      if (method == 'resolveImage') {
        resolutions++;
        seen.add(args);
        return {
          'url': url,
          'headers': {'X-Image': 'yes'},
          'transform': {'kind': 'image'},
        };
      }
      throw StateError(method);
    };
    final catalog = ComicsService(sources: fixture.sources);
    final loaded = await catalog.chapter(
      const ComicIdentity('beta', 'comic'),
      'main',
    );
    expect(loaded.pageCount, 1);
    await expectLater(loaded.readPage(0), throwsA(isA<SourceException>()));
    expect(await loaded.readPage(0), [9, 1, 2, 3]);
    expect(resolutions, 2);
    expect(seen.last, {
      'comicId': 'comic',
      'chapterId': 'main',
      'pageIndex': 0,
      'page': {'id': 'page', 'token': 'original'},
    });
    expect(fixture.transformContext, {'kind': 'image'});
    await expectLater(loaded.readPage(1), throwsRangeError);
  });
}
