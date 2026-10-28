import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/models/sources.dart';

const _source = r'''
/* @oho-source
{"id":"test.foundation","name":"Native integration test","version":"1","apiVersion":1}
*/
defineSource({
  settings: [{key:'token', type:'textfield', label:'Token', secret:true}],
  async getComic({comicId}) {
    const response = await oho.http.request({url:comicId, responseType:'json'});
    return {id:'native', title:response.body.title};
  },
  getChapters() {return {items:[], nextCursor:null};},
  getChapter() {return {title:'Native', pages:[{id:'1'}]};},
  resolveImage() {return {url:'https://example.org/image.jpg'};},
  async onAction() {
    await oho.storage.set('count', ((await oho.storage.get('count')) || 0) + 1);
    await oho.secrets.set('session', 'private');
    return {token:await oho.settings.get('token'), session:await oho.secrets.get('session')};
  },
  transformImage({bytes}) {return new Uint8Array([bytes[0],255]);},
});
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Native engine, HTTP, secure storage and restart work together', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'oho_source_native_',
      );
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'title': 'Native HTTP works'}));
        await request.response.close();
      });
      var catalog = SourceCatalog(SourcesRepository(database), directory);
      try {
        await catalog.initialize();
        await catalog.install(
          await SourceImport.read(
            'native.js',
            Stream.value(utf8.encode(_source)),
          ),
        );
        expect(catalog.installed.single.error, isNull);
        await catalog.setSetting('test.foundation', 'token', 'native-secret');
        final plugin = await catalog.load('test.foundation');
        final comic = await plugin.call('getComic', {
          'comicId': 'http://${server.address.host}:${server.port}/comic',
        });
        expect((comic as Map)['title'], 'Native HTTP works');
        expect(await plugin.call('onAction'), {
          'token': 'native-secret',
          'session': 'private',
        });
        expect(
          await plugin.call('transformImage', {
            'bytes': Uint8List.fromList([42]),
            'context': {},
          }),
          Uint8List.fromList([42, 255]),
        );
        await catalog.close();
        catalog = SourceCatalog(SourcesRepository(database), directory);
        await catalog.initialize();
        expect(
          await (await catalog.load('test.foundation')).settingValue('token'),
          'native-secret',
        );
        await catalog.remove('test.foundation');
        expect(catalog.installed, isEmpty);
      } finally {
        await catalog.close();
        await server.close(force: true);
        await database.close();
        await directory.delete(recursive: true);
      }
    });
  });
}
