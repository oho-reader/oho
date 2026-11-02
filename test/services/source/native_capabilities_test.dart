import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/source/host.dart';
import 'package:oho/services/source/image.dart';

void main() {
  late SourceHost host;
  setUp(() {
    host = SourceHost(
      read: (_, _) async => null,
      write: (_, _, _) async {},
      cookies: CookieJar(),
      composeImage: SourceImageHost().call,
    );
  });
  tearDown(() => host.close());
  Future<Uint8List> hex(String text) async =>
      await host.call('crypto.encode', {'text': text, 'encoding': 'hex'})
          as Uint8List;

  test(
    'HTTP optional deadline bounds auxiliary work and rejects invalid budgets',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final arrived = Completer<void>();
      server.listen((request) {
        if (!arrived.isCompleted) arrived.complete();
        // Deliberately leave the response pending until the client cancels it.
      });
      addTearDown(() => server.close(force: true));
      final url = 'http://127.0.0.1:${server.port}/';
      for (final invalid in [0, -1, 25001, 1.5, '10']) {
        await expectLater(
          host.call('http.request', {'url': url, 'timeoutMs': invalid}),
          throwsA(
            isA<SourceException>().having((e) => e.code, 'code', 'invalidData'),
          ),
        );
      }
      final response = host.call('http.request', {
        'url': url,
        'timeoutMs': 300,
      });
      final check = expectLater(
        response,
        throwsA(
          isA<SourceException>().having((e) => e.code, 'code', 'timeout'),
        ),
      );
      await arrived.future.timeout(const Duration(seconds: 2));
      await check;
      expect(await host.call('settings.get', {'key': 'stillAlive'}), isNull);
    },
  );

  test(
    'Crypto worker is shared, bounded and survives an individual host closing',
    () async {
      final second = SourceHost(
        read: (_, _) async => null,
        write: (_, _, _) async {},
        cookies: CookieJar(),
      );
      addTearDown(second.close);
      final jobs = [
        for (var i = 0; i < 4; i++) host.call('crypto.encode', {'text': 'abc'}),
      ];
      await expectLater(
        host.call('crypto.encode', {'text': 'overflow'}),
        throwsA(isA<SourceException>().having((e) => e.code, 'code', 'busy')),
      );
      final values = await Future.wait(jobs);
      expect(values, everyElement(Uint8List.fromList([97, 98, 99])));
      await host.close();
      expect(
        await second.call('crypto.decode', {'bytes': values.first}),
        'abc',
      );
      await second.close();
      final reopened = SourceHost(
        read: (_, _) async => null,
        write: (_, _, _) async {},
        cookies: CookieJar(),
      );
      addTearDown(reopened.close);
      expect(
        await reopened.call('crypto.encode', {'text': 'abc'}),
        values.first,
      );
    },
  );

  test('MD5 and codecs have explicit raw byte semantics', () async {
    final bytes =
        await host.call('crypto.encode', {'text': 'abc'}) as Uint8List;
    final digest = await host.call('crypto.md5', {'bytes': bytes});
    expect(
      await host.call('crypto.decode', {'bytes': digest, 'encoding': 'hex'}),
      '900150983cd24fb0d6963f7d28e17f72',
    );
    expect(
      await host.call('crypto.decode', {'bytes': bytes, 'encoding': 'base64'}),
      'YWJj',
    );
    expect(
      await host.call('crypto.encode', {'text': 'YWJj', 'encoding': 'base64'}),
      bytes,
    );
    for (final encoding in ['base64', 'hex']) {
      await expectLater(
        host.call('crypto.encode', {'text': '?', 'encoding': encoding}),
        throwsA(isA<SourceException>()),
      );
    }
    await expectLater(
      host.call('crypto.md5', {
        'bytes': [1, 2],
      }),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      host.call('crypto.md5', {'bytes': Uint8List(8 * 1024 * 1024 + 1)}),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      host.call('crypto.decode', {
        'bytes': Uint8List.fromList([255]),
      }),
      throwsA(isA<SourceException>()),
    );
  });

  test('AES ECB NIST vector, explicit padding and no derivation', () async {
    final key = await hex('000102030405060708090a0b0c0d0e0f');
    final encrypted = await hex('69c4e0d86a7b0430d8cdb78070b4c55a');
    expect(
      await host.call('crypto.aesEcbDecrypt', {
        'bytes': encrypted,
        'key': key,
        'padding': 'none',
      }),
      await hex('00112233445566778899aabbccddeeff'),
    );
    for (final vector in [
      [
        '000102030405060708090a0b0c0d0e0f1011121314151617',
        'dda97ca4864cdfe06eaf70a0ec0d7191',
      ],
      [
        '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
        '8ea2b7ca516745bfeafc49904b496089',
      ],
    ]) {
      expect(
        await host.call('crypto.aesEcbDecrypt', {
          'bytes': await hex(vector[1]),
          'key': await hex(vector[0]),
          'padding': 'none',
        }),
        await hex('00112233445566778899aabbccddeeff'),
      );
    }
    // AES-128 zero key, full PKCS#7 padding block (OpenSSL known vector).
    expect(
      await host.call('crypto.aesEcbDecrypt', {
        'bytes': await hex('0143db63ee66b0cdff9f69917680151e'),
        'key': Uint8List(16),
      }),
      isEmpty,
    );
    await expectLater(
      host.call('crypto.aesEcbDecrypt', {'bytes': encrypted, 'key': key}),
      throwsA(isA<SourceException>()),
    );
    for (final args in [
      {'bytes': Uint8List(15), 'key': key},
      {'bytes': encrypted, 'key': Uint8List(15)},
      {'bytes': encrypted, 'key': key, 'padding': 'zero'},
    ]) {
      await expectLater(
        host.call('crypto.aesEcbDecrypt', args),
        throwsA(isA<SourceException>()),
      );
    }
  });

  test(
    'Static WebP input supports info and compose; animated WebP is rejected',
    () async {
      final original = img.Image(width: 2, height: 3, numChannels: 4)
        ..setPixelRgba(0, 0, 10, 20, 30, 128);
      final bytes = img.encodeWebP(original);
      expect(await host.call('image.info', {'bytes': bytes}), {
        'width': 2,
        'height': 3,
      });
      final result = await host.call('image.compose', {
        'bytes': bytes,
        'width': 2,
        'height': 3,
        'format': 'png',
        'pieces': [
          {'sx': 0, 'sy': 0, 'width': 2, 'height': 3, 'dx': 0, 'dy': 0},
        ],
      }) as Uint8List;
      expect(img.decodePng(result)!.getPixel(0, 0).a, 128);
      original.addFrame(img.Image(width: 2, height: 3));
      await expectLater(
        host.call('image.info', {'bytes': img.encodeWebP(original)}),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test('PNG composition preserves transparency', () async {
    final original = img.Image(width: 2, height: 1, numChannels: 4)
      ..setPixelRgba(0, 0, 255, 0, 0, 0)
      ..setPixelRgba(1, 0, 0, 255, 0, 128);
    final bytes = await host.call('image.compose', {
      'bytes': img.encodePng(original),
      'width': 2,
      'height': 1,
      'format': 'png',
      'pieces': [
        {'sx': 0, 'sy': 0, 'width': 2, 'height': 1, 'dx': 0, 'dy': 0},
      ],
    }) as Uint8List;
    final output = img.decodePng(bytes)!;
    expect(output.getPixel(0, 0).a, 0);
    expect(output.getPixel(1, 0).a, 128);
  });

  test(
    'Image info and compose preserve nondivisible bands and final encoding',
    () async {
      final image = img.Image(width: 3, height: 7);
      for (var y = 0; y < 7; y++) {
        for (var x = 0; x < 3; x++) {
          image.setPixelRgb(x, y, y * 30, x * 50, 0);
        }
      }
      final bytes = img.encodePng(image);
      expect(await host.call('image.info', {'bytes': bytes}), {
        'width': 3,
        'height': 7,
      });
      // Original bands [0..1], [2..3], [4..6]; reverse, retaining remainder.
      final args = <String, Object?>{
        'bytes': bytes,
        'width': 3,
        'height': 7,
        'format': 'png',
        'pieces': [
          {'sx': 0, 'sy': 4, 'width': 3, 'height': 3, 'dx': 0, 'dy': 0},
          {'sx': 0, 'sy': 2, 'width': 3, 'height': 2, 'dx': 0, 'dy': 3},
          {'sx': 0, 'sy': 0, 'width': 3, 'height': 2, 'dx': 0, 'dy': 5},
        ],
      };
      final output = img.decodePng(
        await host.call('image.compose', args) as Uint8List,
      )!;
      expect(
        [for (var y = 0; y < 7; y++) output.getPixel(0, y).r],
        [120, 150, 180, 60, 90, 0, 30],
      );
      final jpeg = await host.call('image.compose', {
        ...args,
        'format': 'jpeg',
      }) as Uint8List;
      expect(img.decodeJpg(jpeg)!.height, 7);
      expect(await host.call('image.info', {'bytes': jpeg}), {
        'width': 3,
        'height': 7,
      });
      await expectLater(
        host.call('image.compose', {...args, 'width': 32769}),
        throwsA(isA<SourceException>()),
      );
      await expectLater(
        host.call('image.compose', {...args, 'width': 10000, 'height': 10000}),
        throwsA(isA<SourceException>()),
      );
      await expectLater(
        host.call('image.compose', {
          ...args,
          'pieces': [
            {'sx': 0, 'sy': 6, 'width': 3, 'height': 2, 'dx': 0, 'dy': 0},
          ],
        }),
        throwsA(isA<SourceException>()),
      );
      await expectLater(
        host.call('image.info', {
          'bytes': Uint8List.fromList(utf8.encode('not an image')),
        }),
        throwsA(isA<SourceException>()),
      );
      await expectLater(
        host.call('image.info', {'bytes': img.encodeGif(image)}),
        throwsA(isA<SourceException>()),
      );
    },
  );
}
