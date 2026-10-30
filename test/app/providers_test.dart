import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/app/shell.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/models/reader/reader.dart';

import '../support/reader_settings.dart';

void main() {
  testWidgets(
    'Application scope exposes the shared database and updates injected dependencies',
    (tester) async {
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final first = await createReaderSettings();
      final second = await createReaderSettings();
      await tester.pumpWidget(
        OhoApp(readerSettings: first, database: database),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppShell)),
      );
      expect(container.read(databaseProvider), same(database));
      expect(container.read(readerSettingsModelProvider), same(first));

      await tester.pumpWidget(
        OhoApp(readerSettings: second, database: database),
      );
      await tester.pumpAndSettle();
      expect(container.read(databaseProvider), same(database));
      expect(container.read(readerSettingsModelProvider), same(second));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      // Disposing the scope must not close resources owned by the application.
      await second.setMode(ReadingMode.continuous);
      expect(second.settings.mode, ReadingMode.continuous);
      await database.open();
      expect(await database.select(database.localComics).get(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
