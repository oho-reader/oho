import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _chapter = {'id': 'first', 'title': 'First', 'order': 1};
Map<String, Object?> _detail(Object? chapters) => {
  'id': 'book',
  'title': 'Comic',
  'fields': <String, Object?>{},
  'chapters': chapters,
};

void main() {
  test(
    'detail requires the complete directory for its effective reading mode',
    () {
      validateSourceResult(
        'getComic',
        _detail([_chapter]),
        display: SourceDisplay.empty,
      );
      validateSourceResult(
        'getComic',
        _detail([]),
        display: SourceDisplay.empty,
      );
      for (final chapters in [
        null,
        {},
        [_chapter, _chapter],
        [
          {..._chapter, 'order': 2},
          {'id': 'second', 'title': 'Second', 'order': 1},
        ],
        [
          {..._chapter, 'order': double.infinity},
        ],
        [
          {..._chapter, 'title': ''},
        ],
        [
          {
            ..._chapter,
            'group': {'id': 'group', 'title': 'First name'},
          },
          {
            'id': 'second',
            'title': 'Second',
            'order': 2,
            'group': {'id': 'group', 'title': 'Other name'},
          },
        ],
      ]) {
        expect(
          () => validateSourceResult(
            'getComic',
            _detail(chapters),
            display: SourceDisplay.empty,
          ),
          throwsA(isA<SourceException>()),
        );
      }
      final gallery = _detail(null)..remove('chapters');
      validateSourceResult(
        'getComic',
        gallery,
        display: SourceDisplay.empty,
        readingMode: 'gallery',
      );
      expect(
        () => validateSourceResult(
          'getComic',
          {...gallery, 'chapters': []},
          display: SourceDisplay.empty,
          readingMode: 'gallery',
        ),
        throwsA(isA<SourceException>()),
      );
      expect(
        () => validateSourceResult(
          'getComic',
          {...gallery, 'related': []},
          display: SourceDisplay.empty,
          readingMode: 'gallery',
        ),
        throwsA(isA<SourceException>()),
      );
      validateSourceResult(
        'getComic',
        {
          ..._detail([_chapter]),
          'readingMode': 'chapters',
        },
        display: SourceDisplay.empty,
        readingMode: 'gallery',
      );
    },
  );

  test(
    'legacy directory hook is rejected, not advertised as a compatibility path',
    () async {
      await expectLater(
        JsfSourceRuntime.start('''
      defineSource({
        getComic(){return {};}, getChapter(){return {};}, getChapters(){return {};},
        resolveImage(){return {};}
      });
    ''', (_, _) async => null),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test('real source validates unified details and independently observes recommendation snapshots', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final content = ComicSnapshotRepository(ComicSnapshotsStore(database));
    final source = await SourceInstance.create(
      const SourceManifest({
        'id': 'fixture',
        'name': 'Fixture',
        'version': '0.1.0',
        'apiVersion': 1,
      }),
      r'''
      defineSource({
        display: {
          fields:{pages:{label:'Pages',type:'text',action:'none'}},
          list:{stats:['pages']},detail:['pages'],
          capabilities:{getComic:['pages'],getRecommendations:[]}
        },
        getComic({comicId}){return {id:comicId,title:'Comic',
          fields:{pages:{state:'value',items:[{text:'42 P'}]}},
          chapters:[{id:'first',title:'First',order:1}]};},
        getChapter(){return {title:'First',pages:[{id:'1'}]};},
        resolveImage(){return {url:'https://example.org/image.jpg'};},
        getRecommendations({comicId}){
          if(comicId === 'fail') throw new oho.Error('requestFailed','Recommendations unavailable');
          return {items:[{id:'recommended',title:'Recommendation',fields:{pages:
            comicId === 'invalid' ? {state:'value',items:[{text:'999 P'}]}
              : {state:'unavailable',reason:'notProvidedByEndpoint'}}}]};
        }
      });
      ''',
      store: SourcesStore(database),
      secrets: _Secrets(),
      cookies: CookieJar(),
      runtimeFactory: JsfSourceRuntime.start,
      nextRequestSequence: content.beginRequest,
      onResult: (method, result, sequence) =>
          content.observeResult('fixture', method, result, sequence),
    );
    addTearDown(source.close);
    expect(source.supports('getRecommendations'), isTrue);
    expect(source.supports('getChapters'), isFalse);
    final [detail, recommendations] = await Future.wait([
      source.call('getComic', {'comicId': 'book'}),
      source.call('getRecommendations', {'comicId': 'book'}),
    ]);
    expect((detail as Map)['chapters'], hasLength(1));
    expect(detail['readingMode'], 'chapters');
    expect(
      ((recommendations as Map)['items'] as List).single['readingMode'],
      'chapters',
    );
    final saved = await content.load(const ComicIdentity('fixture', 'book'));
    expect(saved!.toJson().containsKey('chapters'), isFalse);
    expect(
      (await content.load(const ComicIdentity('fixture', 'recommended')))!
          .title,
      'Recommendation',
    );
    for (final id in ['fail', 'invalid']) {
      await expectLater(
        source.call('getRecommendations', {'comicId': id}),
        throwsA(isA<SourceException>()),
      );
    }
    expect(
      (await source.call('getComic', {'comicId': 'book'}) as Map)['title'],
      'Comic',
    );
  });
}
