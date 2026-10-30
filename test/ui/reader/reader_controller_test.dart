import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/ui/reader/reader_controller.dart';

import '../../support/reader_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Controller changes take effect immediately and persist across model reloads', () async {
    final model = await createReaderSettings();
    final container = ProviderContainer(
      overrides: [readerSettingsModelProvider.overrideWithValue(model)],
    );
    addTearDown(container.dispose);
    container.listen(readerControllerProvider, (_, _) {});
    final controller = container.read(readerControllerProvider.notifier);

    final write = controller.setMode(ReadingMode.rightToLeft);
    expect(
      container.read(readerControllerProvider).mode,
      ReadingMode.rightToLeft,
    );
    await write;
    await controller.setPreloadPages(6);
    final restored = await ReaderSettingsModel.load();
    addTearDown(restored.dispose);
    expect(restored.settings.mode, ReadingMode.rightToLeft);
    expect(restored.settings.preloadPages, 6);
    expect(() => controller.setPreloadPages(-1), throwsArgumentError);
  });

  test(
    'Dependency replacement detaches the old model and uses the new settings',
    () async {
      final first = await createReaderSettings();
      final second = await createReaderSettings(
        settings: const ReaderSettings(mode: ReadingMode.continuous),
      );
      final container = ProviderContainer(
        overrides: [readerSettingsModelProvider.overrideWithValue(first)],
      );
      addTearDown(container.dispose);
      container.listen(readerControllerProvider, (_, _) {});

      container.updateOverrides([
        readerSettingsModelProvider.overrideWithValue(second),
      ]);
      await container.pump();
      expect(
        container.read(readerControllerProvider).mode,
        ReadingMode.continuous,
      );
      await first.setMode(ReadingMode.rightToLeft);
      expect(
        container.read(readerControllerProvider).mode,
        ReadingMode.continuous,
      );

      await second.setPreloadPages(7);
      expect(container.read(readerControllerProvider).preloadPages, 7);
    },
  );

  test('Disposing the controller releases its listener without disposing the model', () async {
    final model = await createReaderSettings();
    final container = ProviderContainer(
      overrides: [readerSettingsModelProvider.overrideWithValue(model)],
    );
    try {
      container.read(readerControllerProvider);
    } finally {
      container.dispose();
    }
    await model.setMode(ReadingMode.continuous);
    expect(model.settings.mode, ReadingMode.continuous);
  });
}
