import 'package:drift/drift.dart';

@DataClassName('HistoryEntry')
class ReadingHistory extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get chapterId => text()();
  IntColumn get chapterNumber => integer()();
  BoolColumn get hasMultipleChapters => boolean()();
  TextColumn get title => text()();
  TextColumn get comicTitle => text().nullable()();
  TextColumn get summaryJson => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  IntColumn get pageCount => integer()();
  IntColumn get pageIndex => integer()();
  RealColumn get pageOffset => real()();
  BoolColumn get completed => boolean()();
  IntColumn get lastReadAtMicros => integer()();

  @override
  Set<Column> get primaryKey => {source, comicId};
}
