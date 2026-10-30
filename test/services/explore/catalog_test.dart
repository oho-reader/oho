import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/services/explore/explore.dart';
import 'package:oho/models/sources/sources.dart';

import '../../support/explore_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // These are host integration tests against a local server, not widget images.
  HttpOverrides.global = null;
  late ExploreFixture fixture;
  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
  });
  tearDown(() => fixture.close());

  test('Columns are independently identified and interleaved order survives reload', () async {
    final catalog = fixture.explore;
    expect(catalog.entries.map((entry) => entry.label), [
      'alpha · latest',
      'alpha · popular',
      'beta · latest',
    ]);
    expect(catalog.entries.map((entry) => entry.key).toSet(), hasLength(3));
    await catalog.reorder(2, 1);
    final reordered = catalog.entries.map((entry) => entry.key).toList();
    final reloaded = ExploreService(
      fixture.sources,
      await ExploreCatalogModel.load(fixture.sources.model),
    );
    expect(reloaded.entries.map((entry) => entry.key), reordered);
    await reloaded.saved;
    reloaded.dispose();

    await fixture.sources.setEnabled('alpha', false);
    expect(catalog.entries.map((entry) => entry.label), ['beta · latest']);
    await fixture.sources.setEnabled('alpha', true);
    expect(catalog.entries.map((entry) => entry.key), reordered);
    await fixture.install('alpha', ['latest', 'popular', 'new'], replace: true);
    expect(catalog.entries.map((entry) => entry.label), [
      'alpha · latest',
      'beta · latest',
      'alpha · popular',
      'alpha · new',
    ]);
  });

  test('Moving visible columns preserves a disabled column slot', () async {
    await fixture.sources.setEnabled('beta', false);
    await fixture.explore.reorder(0, 1);
    await fixture.sources.setEnabled('beta', true);
    expect(fixture.explore.entries.map((entry) => entry.label), [
      'alpha · popular',
      'alpha · latest',
      'beta · latest',
    ]);
  });

  test(
    'List requests preserve target, opaque cursor and declared filter defaults',
    () async {
      final entry = fixture.explore.entries.first;
      final page = await fixture.explore.getPage(entry, null);
      expect(fixture.calls.single.args, {
        'target': {'kind': 'latest'},
        'cursor': null,
        'filters': {'sort': 'new'},
      });
      expect(page.items.first.authors, ['Author 0']);
      expect(page.items.first.tagNames, ['Adventure']);
      expect(page.items.first.coverUrl, isNull);
      final last = await fixture.explore.getPage(entry, page.nextCursor);
      expect(fixture.calls.last.args['cursor'], 'second');
      expect(last.nextCursor, isNull);
      expect(last.totalPages, 2);
    },
  );

  for (final change in ['replacement', 'disable']) {
    test(
      'Explore rejects a result when source $change invalidates its revision during the request',
      () async {
        final entry = fixture.explore.entries.first;
        final started = Completer<void>();
        final response = Completer<Object?>();
        fixture.onList = (_, _) {
          started.complete();
          return response.future;
        };
        final pending = fixture.explore.getPage(entry, null);
        await started.future;
        if (change == 'replacement') {
          await fixture.install('alpha', ['latest', 'popular'], replace: true);
        } else {
          await fixture.sources.setEnabled('alpha', false);
        }
        final rejected = expectLater(
          pending,
          throwsA(
            isA<SourceException>().having((e) => e.code, 'code', 'notFound'),
          ),
        );
        response.complete(fixture.page('alpha', fixture.calls.single.args));
        await rejected;
      },
    );
  }

  test('Explore rejects stale revisions and unknown column keys before calling a source', () async {
    final entry = fixture.explore.entries.first;
    final missing = SourceExplore(entry.manifest, {
      'id': 'missing',
      'title': 'Missing',
      'target': entry.target,
    }, entry.revision);
    await expectLater(
      fixture.explore.getPage(missing, null),
      throwsA(isA<SourceException>()),
    );
    expect(fixture.calls, isEmpty);
    await fixture.install('alpha', ['latest', 'popular'], replace: true);
    await expectLater(
      fixture.explore.getPage(entry, null),
      throwsA(isA<SourceException>()),
    );
    expect(fixture.calls, isEmpty);
  });

  test(
    'Cover reads use resolved headers, source cookies and image transforms',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <HttpRequest>[];
      server.listen((request) async {
        requests.add(request);
        request.response.add([1, 2, 3]);
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/cover';
      final plugin = await fixture.sources.load('beta');
      await fixture.host!('cookies.set', {
        'url': url,
        'cookies': [
          {'name': 'session', 'value': 'secret'},
        ],
      });
      fixture.resolveCover = (_) => {
        'url': url,
        'headers': {'X-Cover': 'yes'},
        'transform': {'kind': 'test'},
      };
      final bytes = await plugin.readCover(url);
      expect(bytes, [9, 1, 2, 3]);
      expect(requests.single.headers.value('X-Cover'), 'yes');
      expect(requests.single.cookies.single.value, 'secret');
      expect(fixture.transformContext, {'kind': 'test'});
    },
  );

  test('Thumbnail cache shares in-flight work and bytes, but invalidates source replacements', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var downloads = 0;
    server.listen((request) async {
      downloads++;
      request.response.add([1, 2, 3]);
      await request.response.close();
    });
    final comic = ComicSummary.fromJson('alpha', {
      'id': 'cover',
      'title': 'Cover',
      'coverUrl': 'http://127.0.0.1:${server.port}/cover',
    });
    final first = fixture.explore.readCover(comic);
    expect(fixture.explore.readCover(comic), same(first));
    final bytes = await first;
    expect(await fixture.explore.readCover(comic), same(bytes));
    expect(fixture.explore.cachedCover(comic), same(bytes));
    expect(downloads, 1);
    await fixture.install('alpha', ['latest', 'popular'], replace: true);
    expect(fixture.explore.cachedCover(comic), isNull);
    await fixture.explore.readCover(comic);
    expect(downloads, 2);
  });

  test('Cover HTTP errors are failures rather than encoded images', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = 403;
      await request.response.close();
    });
    final plugin = await fixture.sources.load('alpha');
    await expectLater(
      plugin.readCover('http://127.0.0.1:${server.port}/missing'),
      throwsA(
        isA<SourceException>().having((e) => e.code, 'code', 'requestFailed'),
      ),
    );
  });
}
