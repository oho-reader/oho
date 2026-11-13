import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('validated source observations update canonical content without enriching responses', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final content = ComicSnapshotRepository(ComicSnapshotsStore(database));
    var observations = 0;
    final source = await SourceInstance.create(
      const SourceManifest({
        'id': 'fixture',
        'name': 'Fixture',
        'version': '0.1.0',
        'apiVersion': 1,
      }),
      r'''
      const value = text => ({state:'value', items:[{text}]});
      defineSource({
        display: {
          fields:{pages:{label:'Pages', type:'text', action:'none'}},
          list:{stats:['pages']}, detail:['pages'],
          capabilities:{getComic:['pages'], search:['pages']}
        },
        readingMode:'gallery',
        getGallery(){return {title:'Fixture', pages:[{id:'1'}]};},
        resolveImage(){return {url:'https://example.org/1.jpg'};},
        getComic({comicId}){return {id:comicId === 'wrong' ? 'other' : comicId, title:'Detail', observed:comicId !== 'cached', fields:{pages:value('42 P')}};},
        search({query}) {
          if(query === 'failed') throw new oho.Error('requestFailed','Failed');
          return {items:[{id:'1', title:'Search', observed:query !== 'cached',
            fields: query === 'invalid' ? {} : {pages:query === 'cached' ? value('999 P') : {state:'unavailable',reason:'absentInResponse'}}}]};
        }
      });
      ''',
      store: SourcesStore(database),
      secrets: _Secrets(),
      cookies: CookieJar(),
      runtimeFactory: JsfSourceRuntime.start,
      nextRequestSequence: content.beginRequest,
      onResult: (method, result, sequence) async {
        observations++;
        await content.observeResult('fixture', method, result, sequence);
      },
    );
    addTearDown(source.close);
    await source.call('getComic', {'comicId': '1'});
    expect(
      (await content.load(const ComicIdentity('fixture', '1')))!.readingMode,
      'gallery',
    );
    final page =
        await source.call('search', {'query': 'missing', 'page': 1}) as Map;
    final response = ComicSummary.fromJson(
      'fixture',
      (page['items'] as List).single as Map,
    );
    expect(ComicProjection.from(response, source.display).stats, isNull);
    expect(
      ComicProjection.from(
        (await content.load(const ComicIdentity('fixture', '1')))!,
        source.display,
      ).stats,
      '42 P',
    );
    await source.call('search', {'query': 'cached', 'page': 1});
    expect(
      ComicProjection.from(
        (await content.load(const ComicIdentity('fixture', '1')))!,
        source.display,
      ).stats,
      '42 P',
    );
    final beforeFailure = observations;
    for (final query in ['failed', 'invalid']) {
      await expectLater(
        source.call('search', {'query': query, 'page': 1}),
        throwsA(isA<SourceException>()),
      );
    }
    await expectLater(
      source.call('getComic', {'comicId': 'wrong'}),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      source.call('getComic', {'comicId': 'cached'}),
      throwsA(isA<SourceException>()),
    );
    expect(observations, beforeFailure);
    expect(await content.load(const ComicIdentity('fixture', 'other')), isNull);
  });
}
