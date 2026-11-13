import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';

class _Sources extends ChangeNotifier implements SourceRepository {
  @override
  List<InstalledSource> installed = [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('source names include Local when the source catalog is unavailable', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(sourceNamesProvider), {'local': 'Local'});
  });

  test('source labels follow installation, renaming and removal', () async {
    final sources = _Sources();
    addTearDown(sources.dispose);
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(sourceNamesProvider, (_, _) {});
    addTearDown(subscription.close);
    expect(container.read(sourceNamesProvider)['site'], isNull);
    for (final name in ['Site', 'Renamed']) {
      sources.installed = [
        InstalledSource(
          SourceManifest({'id': 'site', 'name': name}),
          enabled: true,
        ),
      ];
      sources.notifyListeners();
      await container.pump();
      expect(container.read(sourceNamesProvider)['site'], name);
      expect(container.read(sourceNamesProvider)['local'], 'Local');
    }
    sources.installed = [];
    sources.notifyListeners();
    await container.pump();
    expect(container.read(sourceNamesProvider)['site'], isNull);
  });
}
