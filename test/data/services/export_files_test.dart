import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/export_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('oho/export_files');
  final calls = <MethodCall>[];

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return call.method == 'pick' ? 'content://export/tree' : null;
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('picks once and saves each package to that directory', () async {
    final destination = await ExportFiles.pickDirectory();
    expect(destination, isNotNull);
    await destination!.save(File('/cache/first.zip'));
    await destination.save(File('/cache/second.zip'));
    await destination.close();

    expect(calls.map((call) => call.method), [
      'pick',
      'save',
      'save',
      'release',
    ]);
    expect(calls[1].arguments, {
      'directory': 'content://export/tree',
      'path': '/cache/first.zip',
    });
  });

  test('cancelling the directory picker does not save anything', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });

    expect(await ExportFiles.pickDirectory(), isNull);
    expect(calls.map((call) => call.method), ['pick']);
  });
}
