// The native JS runtime is bundled only for Android and iOS.
@TestOn('android || ios')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/source/api.dart';
import 'package:oho/services/source/jsf_runtime.dart';

import '../../support/source_fixture.dart';

const minimalSource = '''
defineSource({
  async getComic({comicId}) { return {id: comicId, title: 'Title'}; },
  async getChapters() { return {items: [], nextCursor: null}; },
  async getChapter() { return {title: 'Chapter', pages: [{id:'1'}]}; },
  async resolveImage() { return {url: 'https://example.org/1.jpg'}; },
});
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Protocol fixture loads and calls async host; hooks use ordinary data',
    () async {
      const script = sourceFixture;
      final state = <String, Object?>{};
      final runtime = await JsfSourceRuntime.start(script, (
        method,
        args,
      ) async {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        switch (method) {
          case 'settings.get':
            return 'https://example.org';
          case 'store.get':
            return state[args['key']];
          case 'store.set':
            state[args['key']! as String] = args['value'];
            return null;
          default:
            throw const SourceException('unsupported', 'Unavailable');
        }
      });
      addTearDown(runtime.close);
      expect(runtime.description['methods'], contains('search'));
      final comic = await runtime.invoke('getComic', {'comicId': 'demo'});
      expect((comic as Map)['id'], 'demo');
      final chapter = await runtime.invoke('getChapter', {
        'comicId': 'demo',
        'chapterId': 'main',
      });
      final pages = (chapter as Map)['pages'] as List;
      final image = await runtime.invoke('resolveImage', {
        'comicId': 'demo',
        'chapterId': 'main',
        'pageIndex': 0,
        'page': pages.first,
      });
      expect((image as Map)['url'], 'https://example.org/demo/1.jpg');
      await runtime.invoke('onAction', {'key': 'test'});
      expect(state['testCount'], 1);
      expect(await runtime.invoke('getSettings', {}), isA<List>());
    },
  );

  test(
    'Script errors and host errors preserve codes across engine adapter',
    () async {
      final runtime = await JsfSourceRuntime.start(
        '''
      defineSource({
        getComic() { throw new oho.Error('loginRequired', 'Log in'); },
        getChapters() {}, getChapter() {}, resolveImage() {},
        async search() { return await oho.storage.get('key'); },
      });
    ''',
        (_, _) async =>
            throw const SourceException('verificationRequired', 'Verify'),
      );
      addTearDown(runtime.close);
      await expectLater(
        runtime.invoke('getComic', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'loginRequired',
          ),
        ),
      );
      await expectLater(
        runtime.invoke('search', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'verificationRequired',
          ),
        ),
      );
      await expectLater(
        runtime.invoke('getList', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'unsupported',
          ),
        ),
      );
    },
  );

  test(
    'Separate runtimes do not share globals; bytes survive the bridge',
    () async {
      final script = '''
      let count = 0;
      defineSource({
        getComic() { return {id: '1', title: String(++count)}; },
        getChapters() {}, getChapter() {}, resolveImage() {},
        async transformImage({bytes}) {
          const data = await oho.storage.get('bytes');
          return new Uint8Array([bytes[0], data[1], 255]);
        },
      });
    ''';
      final first = await JsfSourceRuntime.start(
        script,
        (_, _) async => Uint8List.fromList([1, 2]),
      );
      final second = await JsfSourceRuntime.start(script, (_, _) async => null);
      addTearDown(first.close);
      addTearDown(second.close);
      expect((await first.invoke('getComic', {}) as Map)['title'], '1');
      expect((await first.invoke('getComic', {}) as Map)['title'], '2');
      expect((await second.invoke('getComic', {}) as Map)['title'], '1');
      expect(
        await first.invoke('transformImage', {
          'bytes': Uint8List.fromList([42]),
        }),
        Uint8List.fromList([42, 2, 255]),
      );
    },
  );

  test('Invalid plugins fail without a persistent worker', () async {
    for (final script in [
      'not valid javascript !!!',
      'defineSource({})',
      '$minimalSource\ndefineSource({});',
    ]) {
      await expectLater(
        JsfSourceRuntime.start(script, (_, _) async => null),
        throwsA(isA<SourceException>()),
      );
    }
  });

  test(
    'Async timeout terminates runtime and closing cancels pending calls',
    () async {
      final script = minimalSource.replaceFirst(
        "return {id: comicId, title: 'Title'};",
        'return new Promise(() => {});',
      );
      final runtime = await JsfSourceRuntime.start(
        script,
        (_, _) async => null,
        timeout: const Duration(milliseconds: 250),
      );
      await expectLater(
        runtime.invoke('getComic', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'timeout',
          ),
        ),
      );
      await expectLater(
        runtime.invoke('getComic', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'runtimeClosed',
          ),
        ),
      );
      await runtime.close();
      final another = await JsfSourceRuntime.start(
        script,
        (_, _) async => null,
      );
      final cancelled = expectLater(
        another.invoke('getComic', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'cancelled',
          ),
        ),
      );
      await another.close();
      await cancelled;
    },
  );

  test('Infinite JavaScript does not block the Flutter isolate', () async {
    final script = minimalSource.replaceFirst(
      "return {id: comicId, title: 'Title'};",
      'while (true) {}',
    );
    final runtime = await JsfSourceRuntime.start(
      script,
      (_, _) async => null,
      timeout: const Duration(seconds: 5),
    );
    addTearDown(runtime.close);
    var responsive = false;
    final invocation = expectLater(
      runtime.invoke('getComic', {}),
      throwsA(isA<SourceException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    responsive = true;
    expect(responsive, isTrue);
    await invocation;
  });
}
