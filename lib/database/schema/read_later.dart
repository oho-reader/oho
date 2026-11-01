import 'package:drift/drift.dart';

@DataClassName('ReadLaterEntry')
class ReadLaterComics extends Table {
  TextColumn get source => text()();
  TextColumn get comicId => text()();
  TextColumn get title => text()();
  TextColumn get summaryJson => text().nullable()();
  TextColumn get coverUrl => text().nullable()();
  IntColumn get addedAtMicros => integer()();

  @override
  Set<Column> get primaryKey => {source, comicId};
}
