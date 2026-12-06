import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/settings/reader_settings_page.dart';

import '../../helpers/memory_preferences.dart';

void main() {
  testWidgets('reader exposes three independent persisted gesture switches', (
    tester,
  ) async {
    final preferences = await ReaderPreferences.load(
      store: MemoryPreferences(),
    );
    addTearDown(preferences.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [readerPreferencesProvider.overrideWithValue(preferences)],
        child: const MaterialApp(home: ReaderSettingsPage()),
      ),
    );
    final switches = find.byType(SwitchListTile);
    expect(switches, findsNWidgets(3));
    expect(tester.widget<SwitchListTile>(switches.at(0)).value, isFalse);
    expect(tester.widget<SwitchListTile>(switches.at(1)).value, isTrue);
    expect(tester.widget<SwitchListTile>(switches.at(2)).value, isFalse);
    await tester.tap(find.text('点击翻页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('双击缩放'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('长按缩放'));
    await tester.pumpAndSettle();
    await preferences.saved;
    expect(preferences.settings.tapToTurn, isTrue);
    expect(preferences.settings.doubleTapZoom, isFalse);
    expect(preferences.settings.longPressZoom, isTrue);
    expect(tester.widget<SwitchListTile>(switches.at(0)).value, isTrue);
    expect(tester.widget<SwitchListTile>(switches.at(1)).value, isFalse);
    expect(tester.widget<SwitchListTile>(switches.at(2)).value, isTrue);
    expect(tester.widget<SwitchListTile>(switches.at(0)).subtitle, isNull);
    expect(tester.widget<SwitchListTile>(switches.at(2)).subtitle, isNull);
  });

  testWidgets('reader mode uses dropdown control and persists selection', (
    tester,
  ) async {
    final preferences = await ReaderPreferences.load(
      store: MemoryPreferences(),
    );
    addTearDown(preferences.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [readerPreferencesProvider.overrideWithValue(preferences)],
        child: const MaterialApp(home: ReaderSettingsPage()),
      ),
    );
    final dropdown = find.byType(DropdownButtonFormField<ReadingMode>);
    expect(dropdown, findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(ReadingMode.continuous.label).last);
    await tester.pumpAndSettle();
    await preferences.saved;
    expect(preferences.settings.mode, ReadingMode.continuous);
  });
}
