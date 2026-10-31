import 'package:drift/drift.dart';

/// Metadata belongs to local imports; image files live in the private directory.
class LocalComics extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  IntColumn get pageCount =>
      integer().customConstraint('NOT NULL CHECK (page_count > 0)')();
  DateTimeColumn get importedAt => dateTime()();
  TextColumn get chapters => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
