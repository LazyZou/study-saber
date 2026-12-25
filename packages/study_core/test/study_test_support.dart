import 'dart:io';
import 'dart:typed_data';

import 'package:study_core/study_core.dart';

/// Tests are run from `packages/study_core`; format docs live at the repo root.
const String studyDocsRoot = '../../docs/study/formats';
const String knowledgeBaseSchemaPath =
    '$studyDocsRoot/knowledge_base.schema.json';
const String questionBankSchemaPath =
    '$studyDocsRoot/question_bank.schema.json';
const String validKnowledgeBasePath =
    '$studyDocsRoot/examples/valid-knowledge-base.json';
const String validQuestionBankPath =
    '$studyDocsRoot/examples/valid-question-bank.json';

String readStudyFixture(String relativePath) =>
    File(relativePath).readAsStringSync();

Uint8List readStudyFixtureBytes(String relativePath) =>
    File(relativePath).readAsBytesSync();

StudyValidator loadStudyValidatorFromDocs() {
  return StudyValidator.fromSchemaText(
    knowledgeBaseSchemaText: File(knowledgeBaseSchemaPath).readAsStringSync(),
    questionBankSchemaText: File(questionBankSchemaPath).readAsStringSync(),
  );
}

/// Small pure-Dart equivalent of the Flutter `StudyDataLayer` composition root.
class StudyTestData {
  StudyTestData({
    required this.database,
    required this.repository,
    required this.assetStore,
    required this.formats,
  });

  final StudyDatabase database;
  final StudyRepository repository;
  final StudyAssetStore assetStore;
  final StudyImportExportService formats;

  Future<void> close() => database.close();
}

class StudyTestContext {
  StudyTestContext(this.directory, this.data);

  final Directory directory;
  final StudyTestData data;

  StudyImportExportService get formats => data.formats;

  Future<void> dispose() async {
    await data.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}

Future<StudyTestContext> openStudyTestContext({
  Directory? directory,
  StudyDebugBeforeCommit? debugBeforeCommit,
  DateTime Function()? now,
}) async {
  final dir =
      directory ?? await Directory.systemTemp.createTemp('saber_study_test_');
  final paths = StudyStoragePaths(dir.path);
  final database = await StudyDatabase.open(paths);
  final repository = StudyRepository(database);
  final assetStore = StudyAssetStore(paths.assetsDirectory);
  final formats = StudyImportExportService(
    database: database,
    repository: repository,
    assetStore: assetStore,
    validator: loadStudyValidatorFromDocs(),
    now: now ?? () => DateTime.utc(2025, 3, 10, 12),
    debugBeforeCommit: debugBeforeCommit,
  );
  return StudyTestContext(
    dir,
    StudyTestData(
      database: database,
      repository: repository,
      assetStore: assetStore,
      formats: formats,
    ),
  );
}

/// Simulates "clear the study database" for round-trip tests without touching
/// migrations or Saber's own data. Attachments are removed too.
Future<void> clearStudyData(StudyTestContext context) async {
  final db = context.data.database.database;
  await db.transaction((txn) async {
    await txn.delete('ai_generations');
    await txn.delete('question_kp_links');
    await txn.delete('questions');
    await txn.delete('question_papers');
    await txn.delete('knowledge_points');
    await txn.delete('study_assets');
  });
  final assetsDir = Directory(context.data.assetStore.directoryPath);
  if (await assetsDir.exists()) {
    await for (final entity in assetsDir.list()) {
      if (entity is File) await entity.delete();
    }
  }
}
