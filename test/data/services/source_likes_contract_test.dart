import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';

const _script = r'''
let liked = false, count = 0;
defineSource({
  display:{fields:{},list:{},detail:[],capabilities:{getComic:[]}},
  readingMode:'gallery',
  getGallery(){return {title:'Comic',pages:[{id:'1'}]};},
  resolveImage(){return {url:'https://example.org/1.jpg'};},
  getComic(){return {id:'comic',title:'Comic',fields:{},isLiked:liked,likesCount:count};},
  async setLike({comicId,isLiked}){
    if(comicId === 'failure') throw new oho.Error('loginRequired','Login first');
    if(liked !== isLiked) count += isLiked ? 1 : -1;
    liked = isLiked;
    return {isLiked:liked,likesCount:count};
  }
});
''';

void main() {
  test(
    'bridge advertises like hook and retains boolean state and zero count',
    () async {
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) async => null,
      );
      addTearDown(runtime.close);
      validateSourceDescription(runtime.description);
      expect(runtime.description['methods'], contains('setLike'));
      for (final liked in [true, false]) {
        final result = await runtime.invoke('setLike', {
          'comicId': 'comic',
          'isLiked': liked,
        });
        validateSourceResult('setLike', result);
        expect((result as Map)['isLiked'], liked);
        expect(result['likesCount'], liked ? 1 : 0);
        final data =
            await runtime.invoke('getComic', {'comicId': 'comic'}) as Map;
        validateSourceResult(
          'getComic',
          data,
          display: SourceDisplay.empty,
          readingMode: 'gallery',
        );
        final details = ComicDetails.merge(
          ComicSummary.fromJson('site', data),
          data,
        );
        expect(details.isLiked, liked);
        expect(details.likesCount, liked ? 1 : 0);
      }
      await expectLater(
        runtime.invoke('setLike', {'comicId': 'failure', 'isLiked': true}),
        throwsA(
          isA<SourceException>().having((e) => e.code, 'code', 'loginRequired'),
        ),
      );
    },
  );
}
