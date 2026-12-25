import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'package:saber/study/data/study_storage_resolver.dart';
import 'package:saber/study/formats/study_schema_assets.dart';
import 'package:study_core/study_core.dart';

/// Composition root for the study data layer. Stage 1 has no UI dependency on
/// it yet; later screens should share this single instance.
class StudyDataLayer {
  StudyDataLayer._({
    required this.database,
    required this.repository,
    required this.assetStore,
    required this.formats,
  });

  final StudyDatabase database;
  final StudyRepository repository;
  final StudyAssetStore assetStore;
  final StudyImportExportService formats;

  static DatabaseFactory defaultFactory() {
    if (Platform.isAndroid || Platform.isIOS) {
      return sqflite.databaseFactory;
    }
    ffi.sqfliteFfiInit();
    return ffi.databaseFactoryFfi;
  }

  static Future<StudyDataLayer> openAt({
    required String rootDirectory,
    required StudyValidator validator,
    DatabaseFactory? databaseFactory,
    DateTime Function()? now,
    StudyDebugBeforeCommit? debugBeforeCommit,
  }) async {
    final database = await StudyDatabase.open(
      StudyStoragePaths(rootDirectory),
      databaseFactory: databaseFactory ?? defaultFactory(),
    );
    final repository = StudyRepository(database);
    final assetStore = StudyAssetStore(
      StudyStoragePaths(rootDirectory).assetsDirectory,
    );
    return StudyDataLayer._(
      database: database,
      repository: repository,
      assetStore: assetStore,
      formats: StudyImportExportService(
        database: database,
        repository: repository,
        assetStore: assetStore,
        validator: validator,
        now: now,
        debugBeforeCommit: debugBeforeCommit,
      ),
    );
  }

  /// Production entry point. Resolves the application support directory and
  /// loads the schemas bundled from `docs/study/formats/` via rootBundle.
  static Future<StudyDataLayer> openDefault({
    StudyStorageResolver? storageResolver,
  }) async {
    final validator = await StudySchemaAssets.load(rootBundle);
    final storage = await (storageResolver ?? StudyStorageResolver()).resolve();
    return openAt(rootDirectory: storage.rootDirectory, validator: validator);
  }

  Future<void> close() => database.close();
}
