import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (Platform.isWindows) {
    final config = File('.dart_tool/package_config.json');
    final packages =
        (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
    final jsf = packages.cast<Map>().singleWhere(
      (package) => package['name'] == 'jsf',
    );
    final root = Directory.fromUri(
      config.absolute.uri.resolve(jsf['rootUri'] as String),
    ).uri;
    // JSF later opens by basename. Windows reuses this preloaded module without
    // requiring a PATH change, a copied binary, or a Windows app target.
    DynamicLibrary.open(root.resolve('windows/jsf.dll').toFilePath());
  }
  await testMain();
}
