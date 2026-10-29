import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/source/api.dart';
import 'package:oho/services/source/jsf_runtime.dart';

void main() {
  test(
    'Native bootstrap exposes dynamic categories and routes opaque targets',
    () async {
      final runtime = await JsfSourceRuntime.start(
        '''
      defineSource({
        getComic: () => ({id: '1', title: 'Comic'}),
        getChapters: () => ({items: [], nextCursor: null}),
        getChapter: () => ({title: 'Chapter', pages: [{id: '1'}]}),
        resolveImage: () => ({url: 'https://example.org/1.jpg'}),
        async getCategories() {
          const name = await oho.storage.get('category');
          return [{title: '主题', items: [{title: name,
            target: {kind: 'tag', id: 'adventure'}}]}];
        },
        async getList({target, cursor, filters}) {
          return {items: [{id: target.id, title: target.kind}], nextCursor: null};
        },
      });
    ''',
        (method, args) async {
          expect(method, 'store.get');
          expect(args['key'], 'category');
          return '冒险';
        },
      );
      addTearDown(runtime.close);
      validateSourceDescription(runtime.description);
      expect(runtime.description['methods'], contains('getCategories'));
      final groups = await runtime.invoke('getCategories', {}) as List;
      validateSourceResult('getCategories', groups);
      final item = ((groups.single as Map)['items'] as List).single as Map;
      expect(item['title'], '冒险');
      final page = await runtime.invoke('getList', {
        'target': item['target'],
        'cursor': null,
        'filters': {},
      }) as Map;
      validateSourceResult('getList', page);
      expect((page['items'] as List).single, {
        'id': 'adventure',
        'title': 'tag',
      });
    },
  );
}
