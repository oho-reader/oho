import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/remote_source.dart';

class SourceRepositoriesStore {
  SourceRepositoriesStore(this._database);
  final AppDatabase _database;

  Future<List<SourceRepositoryConfig>> list() async => [
    for (final row
        in await (_database.select(_database.sourceRepositories)..orderBy([
              (row) => OrderingTerm.asc(row.addedAt),
              (row) => OrderingTerm.asc(row.url),
            ]))
            .get())
      SourceRepositoryConfig(
        url: row.url,
        name: row.name,
        description: row.description,
        homepage: row.homepage,
        addedAt: row.addedAt,
      ),
  ];

  Future<void> save(SourceRepositoryConfig config) => _database
      .into(_database.sourceRepositories)
      .insertOnConflictUpdate(
        SourceRepositoryRecord(
          url: config.url,
          name: config.name,
          description: config.description,
          homepage: config.homepage,
          addedAt: config.addedAt,
        ),
      );

  Future<void> remove(String url) => (_database.delete(
    _database.sourceRepositories,
  )..where((row) => row.url.equals(url))).go();

  Future<void> replaceAll(List<SourceRepositoryConfig> configs) =>
      _database.transaction(() async {
        await _database.delete(_database.sourceRepositories).go();
        for (final config in configs) {
          await save(config);
        }
      });
}
