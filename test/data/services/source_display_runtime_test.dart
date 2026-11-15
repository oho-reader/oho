import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_display.dart';

void main() {
  test('real JS bridge retains display and opaque list navigation', () async {
    final runtime = await JsfSourceRuntime.start(r'''
      const display = {
        fields: {category: {label: 'Category', type: 'text', action: 'list'}, pages: {label: 'Pages', type: 'text', action: 'none'}},
        list: {tags: ['category'], stats: ['pages']}, detail: ['category', 'pages'],
        capabilities: {getComic: ['category', 'pages'], getList: ['category']}
      };
      const target = {kind: 'private-endpoint', nested: [0, false, null, {id: 'opaque'}]};
      defineSource({
        display, readingMode: 'gallery',
        getGallery() {return {title:'Gallery', pages:[{id:'1'}]};},
        resolveImage() {return {url:'https://example.org/1.jpg'};},
        getComic() {return {id:'1', title:'Title', fields:{
          category:{state:'value', items:[{text:'Category', target}]},
          pages:{state:'value', items:[{text:`${0} pages`}]}
        }};},
        getList({target: input}) {
          if (JSON.stringify(input) !== JSON.stringify(target)) throw new Error('Target changed');
          return {items:[{id:'1', title:'List', fields:{
            category:{state:'value', items:[{text:'Category', target}]},
            pages:{state:'unavailable', reason:'notProvidedByEndpoint'}
          }}], singlePage:true};
        }
      });
    ''', (_, _) async => null);
    addTearDown(runtime.close);
    final display = SourceDisplay.fromJson(
      runtime.description['display'] as Map,
    );
    expect(display.fields['category']!.action, 'list');
    final result = await runtime.invoke('getComic', {'comicId': '1'});
    validateSourceResult(
      'getComic',
      result,
      display: display,
      readingMode: 'gallery',
    );
    final projection = ComicProjection.from(
      ComicSummary.fromJson('fixture', result as Map),
      display,
    );
    expect(projection.stats, '0 pages');
    final page = await runtime.invoke('getList', {
      'target': projection.tags.single.target,
      'page': 1,
    });
    validateSourceResult('getList', page, display: display);
    final listComic = ComicSummary.fromJson(
      'fixture',
      ((page as Map)['items'] as List).single as Map,
    );
    expect(ComicProjection.from(listComic, display).stats, isNull);
    expect(
      ComicProjection.from(listComic, display).tags.single.target,
      projection.tags.single.target,
    );
  });
}
