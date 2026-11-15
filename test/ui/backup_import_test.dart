import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/ui/backup/backup_page.dart';
import 'package:oho/ui/backup/backup_view_model.dart';

class _Preferences implements PreferencesStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _BackupFile extends PlatformFile {
  _BackupFile(this.name, this.bytes);
  @override
  final String name;
  final Uint8List bytes;
  @override
  Uri get uri => Uri.parse('content://downloads/$name');
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int lengthSync() => bytes.length;
  @override
  Future<int> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class _Picker extends FilePickerPlatform {
  _Picker(this.file);
  final PlatformFile file;
  int saves = 0;
  Uint8List? savedBytes;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saves++;
    savedBytes = bytes;
    return Uri.parse('file:///backup.ohofavorites');
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    // Android does not recognize Oho extensions; a ZIP-only MIME filter
    // disables these documents even though they contain valid ZIP archives.
    return type == FileType.any ? file : null;
  }
}

Uint8List _backupBytes(bool favorites) => BackupArchive.encode({
  'type': favorites ? 'oho-favorites-backup' : 'oho-app-backup',
  'createdAt': '2026-11-09T00:00:00Z',
  'data': {
    for (final key in [
      'lists',
      'comics',
      'memberships',
      'views',
      'settings',
      'history',
      'readLater',
      'snapshots',
      'displays',
    ])
      key: <Object>[],
  },
  'preferences': <String, Object?>{},
});

class _ExportModel extends BackupViewModel {
  static String? lastPassword;
  @override
  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
    String? password,
  }) async {
    lastPassword = password;
    return _backupBytes(true);
  }
}

void main() {
  testWidgets('export opens the save picker without a redundant confirmation', (
    tester,
  ) async {
    final originalPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);
    final picker = _Picker(_BackupFile('unused', Uint8List(0)));
    FilePickerPlatform.instance = picker;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [backupViewModelProvider.overrideWith(_ExportModel.new)],
        child: const MaterialApp(home: BackupPage(favoritesOnly: true)),
      ),
    );
    await tester.tap(find.text('导出全部本地收藏'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(picker.saves, 1);
    expect(picker.savedBytes, isNotEmpty);
    expect(find.text('备份已导出'), findsOneWidget);
  });

  testWidgets('app export asks for a confirmed password before saving', (
    tester,
  ) async {
    final originalPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);
    final picker = _Picker(_BackupFile('unused', Uint8List(0)));
    FilePickerPlatform.instance = picker;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [backupViewModelProvider.overrideWith(_ExportModel.new)],
        child: const MaterialApp(home: BackupPage()),
      ),
    );
    await tester.tap(find.text('导出 App 数据'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('设置备份密码'), findsOneWidget);
    expect(picker.saves, 0);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'secret-password');
    await tester.enterText(fields.at(1), 'wrong-password');
    await tester.tap(find.text('确定'));
    await tester.pump();
    expect(find.text('两次输入不一致'), findsOneWidget);
    expect(picker.saves, 0);
    await tester.enterText(fields.at(1), 'secret-password');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(picker.saves, 1);
    expect(_ExportModel.lastPassword, 'secret-password');
  });

  for (final favorites in [false, true]) {
    for (final contents in ['valid', 'wrongKind', 'invalid']) {
      testWidgets('imports custom-extension backup ($favorites, $contents)', (
        tester,
      ) async {
        final originalPicker = FilePickerPlatform.instance;
        addTearDown(() => FilePickerPlatform.instance = originalPicker);
        final extension = favorites ? 'ohofavorites' : 'ohobackup';
        FilePickerPlatform.instance = _Picker(
          _BackupFile(
            'oho-export.$extension',
            contents == 'invalid'
                ? Uint8List.fromList([1, 2, 3])
                : _backupBytes(
                    contents == 'wrongKind' ? !favorites : favorites,
                  ),
          ),
        );
        final database = AppDatabase.withExecutor(NativeDatabase.memory());
        addTearDown(database.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(database),
              preferencesStoreProvider.overrideWithValue(_Preferences()),
            ],
            child: const MaterialApp(home: BackupPage()),
          ),
        );

        await tester.tap(find.text(favorites ? '导入本地收藏' : '导入 App 数据'));
        // The page keeps its indeterminate progress indicator active while
        // the restore confirmation is open, so it cannot settle here.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        if (contents == 'valid') {
          expect(find.text('恢复备份'), findsOneWidget);
          expect(find.text('合并导入'), findsOneWidget);
          final overwrite = find.widgetWithText(FilledButton, '覆盖恢复…');
          final button = tester.widget<FilledButton>(overwrite);
          final colors = Theme.of(tester.element(overwrite)).colorScheme;
          expect(button.style?.backgroundColor?.resolve({}), colors.error);
          expect(button.style?.foregroundColor?.resolve({}), colors.onError);
        } else {
          expect(find.text('恢复备份'), findsNothing);
          expect(find.byType(SnackBar), findsOneWidget);
          expect(find.text('导入失败'), findsOneWidget);
          expect(find.textContaining('请选择对应类型的备份文件'), findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
