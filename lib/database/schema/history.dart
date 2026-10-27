import 'package:drift/drift.dart';

@DataClassName('HistoryEntry')
class ReadingHistory extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get chapterId => text()();
  TextColumn get title => text()();
  IntColumn get pageCount => integer()();
  IntColumn get pageIndex => integer()();
  RealColumn get pageOffset => real()();
  BoolColumn get completed => boolean()();
  IntColumn get lastReadAtMicros => integer()();

  @override
  Set<Column> get primaryKey => {source, comicId};
}
