import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'study_migrations.dart';

/// File-system locations for the learning library. It is deliberately separate
/// from Saber's notes and note asset files.
class StudyStoragePaths {
  const StudyStoragePaths(this.rootDirectory);

  final String rootDirectory;

  String get databasePath => p.join(rootDirectory, 'study.db');
  String get assetsDirectory => p.join(rootDirectory, 'assets');
}

class StudyDatabase {
  StudyDatabase._(this.database, this.paths);

  final Database database;
  final StudyStoragePaths paths;

  static const int currentVersion = 1;

  /// Desk/stub/test default. The Flutter shell must pass `sqflite`'s platform
  /// factory on Android/iOS instead of this FFI factory.
  static DatabaseFactory defaultFactory() {
    ffi.sqfliteFfiInit();
    return ffi.databaseFactoryFfi;
  }

  static Future<StudyDatabase> open(
    StudyStoragePaths paths, {
    DatabaseFactory? databaseFactory,
  }) async {
    await Directory(paths.rootDirectory).create(recursive: true);
    await Directory(paths.assetsDirectory).create(recursive: true);
    final factory = databaseFactory ?? defaultFactory();
    final database = await factory.openDatabase(
      paths.databasePath,
      options: OpenDatabaseOptions(
        version: currentVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await StudyMigrations.migrate(db, from: 0, to: version);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await StudyMigrations.migrate(db, from: oldVersion, to: newVersion);
        },
      ),
    );
    return StudyDatabase._(database, paths);
  }

  Future<void> close() => database.close();
}
