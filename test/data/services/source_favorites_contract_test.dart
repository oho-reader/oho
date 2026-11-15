import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

const _script = r'''
  let removed = [];
  const fields = {pages: {state:'unavailable', reason:'notProvidedByEndpoint'}};
  defineSource({
    display: {
      fields: {pages:{label:'Pages',type:'text',action:'none'}},
      list:{}, detail:[], capabilities:{getComic:[],getFavoriteComics:[]}
    },
    readingMode:'gallery',
    favorites:{folders:true,state:'none'},
    getGallery(){return {title:'Gallery',pages:[{id:'1'}]};},
    resolveImage(){return {url:'https://example.org/1.jpg'};},
    getComic(){return {id:'comic',title:JSON.stringify(removed),fields};},
    getFavoriteFolders(){return [{id:'shelf',name:'Shelf',capabilities:['remove']}];},
    getFavoriteComics(){return {totalPages:1,items:[
      {id:'comic',favoriteId:'901',title:'Same comic',fields},
      {id:'comic',favoriteId:'902',title:'Same comic',fields}
    ]};},
    removeFavoriteRecords({favoriteIds}){removed=favoriteIds;return null;}
  });
''';

void main() {
  test(
    'bridge retains favorite record identity and exposes exact-record removal',
    () async {
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) async => null,
      );
      addTearDown(runtime.close);
      validateSourceDescription(runtime.description);
      expect(runtime.description['methods'], contains('removeFavoriteRecords'));
      final display = SourceDisplay.fromJson(
        runtime.description['display'] as Map,
      );
      final page = await runtime.invoke('getFavoriteComics', {
        'folderId': 'shelf',
        'page': 1,
      }) as Map;
      validateSourceResult('getFavoriteComics', page, display: display);
      expect(
        (page['items'] as List).map((item) => (item as Map)['favoriteId']),
        ['901', '902'],
      );
      final result = await runtime.invoke('removeFavoriteRecords', {
        'folderId': 'shelf',
        'favoriteIds': ['902'],
      });
      validateSourceResult('removeFavoriteRecords', result);
      final comic =
          await runtime.invoke('getComic', {'comicId': 'comic'}) as Map;
      expect(comic['title'], '["902"]');
      final item = (page['items'] as List).first as Map;
      item['favoriteId'] = '';
      expect(
        () => validateSourceResult('getFavoriteComics', page, display: display),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test(
    'declarations validate read capability independently from membership',
    () async {
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) async => null,
      );
      addTearDown(runtime.close);
      final description = Map<String, Object?>.from(runtime.description);
      description['methods'] = [
        ...description['methods'] as List,
        'getFavoriteStates',
        'setFavorite',
      ];
      description['favorites'] = {
        'folders': true,
        'membership': 'single',
        'state': 'presence',
      };
      validateSourceDescription(description);
      description['favorites'] = {
        'folders': true,
        'membership': 'single',
        'state': 'invented',
      };
      expect(
        () => validateSourceDescription(description),
        throwsA(isA<SourceException>()),
      );
      description['favorites'] = {'folders': true, 'state': 'presence'};
      expect(
        () => validateSourceDescription(description),
        throwsA(isA<SourceException>()),
      );
    },
  );
}
