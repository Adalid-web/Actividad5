import 'database.dart';
import 'synthetic_seed_repository.dart';

/// Opens the app-local database and applies only idempotent synthetic seed data.
Future<AgroDatabase> openLocalDatabaseWithSeed() async {
  final database = await AgroDatabase.openLocal();
  try {
    await SyntheticSeedRepository(database).seedIfEmpty();
    return database;
  } catch (_) {
    await database.close();
    rethrow;
  }
}

/// Test entry point: memory executor, no path provider or file access.
Future<AgroDatabase> createInMemoryTestDatabase({bool seed = false}) async {
  final database = AgroDatabase.memory();
  try {
    await database.customSelect('PRAGMA foreign_keys').getSingle();
    if (seed) {
      await SyntheticSeedRepository(database).seedIfEmpty();
    }
    return database;
  } catch (_) {
    await database.close();
    rethrow;
  }
}
