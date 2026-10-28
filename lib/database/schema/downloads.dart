import 'package:drift/drift.dart';

@DataClassName('DownloadTaskRecord')
class DownloadTasks extends Table {
  TextColumn get id => text()();
  TextColumn get metadata => text()();
  TextColumn get state => text()();
  IntColumn get pageCount => integer().withDefault(const Constant(0))();
  TextColumn get error => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('DownloadedChapterRecord')
class DownloadedChapters extends Table {
  TextColumn get id => text()();
  TextColumn get metadata => text()();
  IntColumn get pageCount => integer()();
  @override
  Set<Column> get primaryKey => {id};
}
