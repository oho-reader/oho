import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/domain/source.dart';

const _script = r'''
defineSource({
  display: {fields: {}, list: {}, detail: [], capabilities: {getComic: []}},
  readingMode: 'gallery',
  getGallery() { return {title: 'Test', pages: [{id: '1'}]}; },
  resolveImage() { return {url: 'https://example.org/1.jpg'}; },
  async getComic() {
    const bytes = await oho.crypto.encode('fixture');
    return {id: '1', title: check(bytes), fields: {}};
  },
  async transformImage({bytes, context}) {
    if (context.operation === 'nested') {
      const part = bytes.subarray(1, bytes.length - 1);
      return {parts: [part, new Uint8Array(0)],
        metadata: {name: 'image', enabled: true, missing: null, count: 2,
          '$jsf.type': 'source-defined', paths: ['bytes'], buffers: [1]}};
    }
    if (context.operation === 'error') throw new oho.Error('fixtureError', 'Fixture failure');
    if (context.roundTrip) {
      check(bytes, context.length);
      const info = await oho.image.info(bytes);
      return oho.image.compose({bytes, width: info.width, height: info.height,
        pieces: [{sx: 0, sy: 0, width: info.width, height: info.height, dx: 0, dy: 0}]});
    }
    return {title: check(bytes), nested: check(context.items[0].bytes)};
  },
});
function check(bytes, length = 4 * 1024 * 1024) {
  if (!(bytes instanceof Uint8Array)) throw new Error('Expected Uint8Array');
  if (bytes.length !== length || bytes[0] !== 17 || bytes[bytes.length - 1] !== 239)
    throw new Error('Corrupted bytes');
  return 'ok';
}
''';

Uint8List _bytes([int length = 4 * 1024 * 1024]) => Uint8List(length)
  ..first = 17
  ..last = 239;

void main() {
  test(
    'host failure provenance survives concurrent JavaScript calls',
    () async {
      var calls = 0;
      final runtime = await JsfSourceRuntime.start(_script, (_, _) async {
        final operation = 'op-${++calls}';
        await Future<void>.delayed(const Duration(milliseconds: 10));
        throw SourceException(
          'timeout',
          'HTTP request timed out',
          diagnosticOperation: operation,
        );
      });
      addTearDown(runtime.close);
      final origins = <String?>[];
      await Future.wait([
        for (var i = 0; i < 2; i++)
          () async {
            try {
              await runtime.invoke('getComic', {});
              fail('Expected a source failure');
            } on SourceException catch (error) {
              expect(error.code, 'timeout');
              origins.add(error.diagnosticOperation);
            }
          }(),
      ]);
      expect(origins.toSet(), {'op-1', 'op-2'});
    },
  );

  test(
    'timeout terminates the runtime instead of accepting more work',
    () async {
      final host = Completer<Object?>();
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) => host.future,
        timeout: const Duration(seconds: 1),
      );
      addTearDown(() async {
        host.complete(null);
        await runtime.close();
      });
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
        runtime.invoke('getGallery', {}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'runtimeClosed',
          ),
        ),
      );
    },
  );

  test(
    'close settles active and queued image calls and is idempotent',
    () async {
      final entered = Completer<void>();
      final host = Completer<Object?>();
      final runtime = await JsfSourceRuntime.start(_script, (_, _) {
        entered.complete();
        return host.future;
      });
      addTearDown(() async {
        host.complete(null);
        await runtime.close();
      });
      final calls = [
        for (var i = 0; i < 3; i++)
          expectLater(
            runtime.invoke('transformImage', {
              'bytes': _bytes(),
              'context': {'roundTrip': true},
            }),
            throwsA(
              isA<SourceException>().having(
                (error) => error.code,
                'code',
                anyOf('cancelled', 'runtimeClosed'),
              ),
            ),
          ),
      ];
      await entered.future;
      await runtime.close();
      await Future.wait(calls);
      await runtime.close();
    },
  );

  test(
    'large nested image bytes enter the bounded JS heap without JSON expansion',
    () async {
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) async => null,
      );
      addTearDown(runtime.close);
      for (var i = 0; i < 3; i++) {
        expect(
          await runtime.invoke('transformImage', {
            'bytes': _bytes(),
            'context': {
              'items': [
                {'bytes': _bytes()},
              ],
            },
          }),
          {'title': 'ok', 'nested': 'ok'},
        );
      }
    },
  );

  for (final size in [4, 16]) {
    test(
      '${size}MiB image bytes survive the complete transform round trip',
      () async {
        final length = size * 1024 * 1024;
        final runtime = await JsfSourceRuntime.start(_script, (
          method,
          args,
        ) async {
          final bytes = args['bytes'] as Uint8List;
          expect(bytes.length, length);
          expect(bytes.first, 17);
          expect(bytes.last, 239);
          if (method == 'image.info') return {'width': 2048, 'height': 2048};
          expect(method, 'image.compose');
          expect(args['width'], 2048);
          expect(args['height'], 2048);
          return bytes;
        });
        addTearDown(runtime.close);
        for (var i = 0; i < 5; i++) {
          final result = await runtime.invoke('transformImage', {
            'bytes': _bytes(length),
            'context': {'roundTrip': true, 'length': length},
          }) as Uint8List;
          expect(result.length, length);
          expect(result.first, 17);
          expect(result.last, 239);
        }
      },
    );
  }

  test('concurrent large transforms do not compete for the JS heap', () async {
    final runtime = await JsfSourceRuntime.start(_script, (method, args) async {
      if (method == 'image.info') return {'width': 2048, 'height': 2048};
      return args['bytes'];
    });
    addTearDown(runtime.close);
    const length = 16 * 1024 * 1024;
    final results = await Future.wait([
      for (var i = 0; i < 3; i++)
        runtime.invoke('transformImage', {
          'bytes': _bytes(length),
          'context': {'roundTrip': true, 'length': length},
        }),
    ]);
    for (final result in results.cast<Uint8List>()) {
      expect(result.length, length);
      expect(result.first, 17);
      expect(result.last, 239);
    }
  });

  test(
    'nested binary views preserve their range and source-defined JSON',
    () async {
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) async => null,
      );
      addTearDown(runtime.close);
      final results = await Future.wait([
        for (var i = 0; i < 3; i++)
          runtime.invoke('transformImage', {
            'bytes': Uint8List.fromList([17, i, 42, 239]),
            'context': {'operation': 'nested'},
          }),
      ]);
      for (var i = 0; i < results.length; i++) {
        final result = results[i] as Map;
        final parts = result['parts'] as List;
        expect(parts[0], isA<Uint8List>());
        expect(parts[0], [i, 42]);
        expect(parts[1], isA<Uint8List>());
        expect(parts[1], isEmpty);
        expect(result['metadata'], {
          'name': 'image',
          'enabled': true,
          'missing': null,
          'count': 2,
          r'$jsf.type': 'source-defined',
          'paths': ['bytes'],
          'buffers': [1],
        });
      }
    },
  );

  test(
    'source errors survive transfer and do not poison subsequent calls',
    () async {
      final runtime = await JsfSourceRuntime.start(
        _script,
        (_, _) async => null,
      );
      addTearDown(runtime.close);
      await expectLater(
        runtime.invoke('transformImage', {
          'bytes': Uint8List(0),
          'context': {'operation': 'error'},
        }),
        throwsA(
          predicate(
            (error) =>
                error.toString().contains('fixtureError: Fixture failure'),
          ),
        ),
      );
      final result = await runtime.invoke('transformImage', {
        'bytes': Uint8List.fromList([1, 42, 2]),
        'context': {'operation': 'nested'},
      }) as Map;
      expect((result['parts'] as List).first, [42]);
    },
  );

  test('large host response bytes retain Uint8Array semantics', () async {
    final runtime = await JsfSourceRuntime.start(_script, (method, args) async {
      expect(method, 'crypto.encode');
      expect(args, {'text': 'fixture', 'encoding': 'utf8'});
      return _bytes();
    });
    addTearDown(runtime.close);
    for (var i = 0; i < 3; i++) {
      expect(await runtime.invoke('getComic', {}), {
        'id': '1',
        'title': 'ok',
        'fields': <String, Object?>{},
      });
    }
  });
}
