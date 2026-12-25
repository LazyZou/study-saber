import 'dart:io';

import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

void main() {
  late StudyTestContext context;

  setUp(() async {
    context = await openStudyTestContext();
  });

  tearDown(() async {
    await context.dispose();
  });

  test('创建版本 2 的全部学习库表和索引', () async {
    final db = context.data.database.database;
    final tableRows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final tables = tableRows.map((row) => row['name']! as String).toSet();
    expect(
      tables,
      containsAll(<String>{
        'study_schema_migrations',
        'knowledge_points',
        'question_papers',
        'questions',
        'question_kp_links',
        'study_assets',
        'ai_generations',
        'study_note_links',
      }),
    );
    final versionRows = await db.rawQuery('PRAGMA user_version');
    expect(StudyDatabase.currentVersion, 2);
    expect(versionRows.first['user_version'], 2);
    final migrations = await db.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2]);
    final foreignKeys = await db.rawQuery('PRAGMA foreign_keys');
    expect(foreignKeys.first['foreign_keys'], 1);

    final indexes = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' "
      "AND name LIKE 'idx_study_%'",
    );
    expect(indexes.length, greaterThanOrEqualTo(9));
    expect(
      indexes.map((row) => row['name']! as String).toSet(),
      contains('idx_study_note_links_item'),
    );
    final noteIndex = await db.rawQuery(
      "SELECT tbl_name FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_study_note_links_item'",
    );
    expect(noteIndex.single['tbl_name'], 'study_note_links');
  });

  test('不支持降级或未注册的目标版本', () async {
    final db = context.data.database.database;
    await expectLater(
      StudyMigrations.migrate(db, from: 2, to: 0),
      throwsStateError,
    );
    await expectLater(
      StudyMigrations.migrate(db, from: 2, to: 1),
      throwsStateError,
    );
    await expectLater(
      StudyMigrations.migrate(db, from: 2, to: 3),
      throwsStateError,
    );
    // Re-applying the current version is still a valid no-op.
    await StudyMigrations.migrate(db, from: 2, to: 2);
  });

  test('从 0 直接迁移到当前版本会依次执行 v1 和 v2', () async {
    final factory = StudyDatabase.defaultFactory();
    final db = await factory.openDatabase(
      ':memory:',
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(db.close);
    await StudyMigrations.migrate(
      db,
      from: 0,
      to: StudyDatabase.currentVersion,
    );
    final migrations = await db.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2]);
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    expect(
      tables.map((row) => row['name']),
      containsAll(<String>['study_note_links', 'knowledge_points']),
    );
    await expectLater(
      StudyMigrations.migrate(db, from: 2, to: 3),
      throwsStateError,
    );
  });

  test('study_note_links 只接受合法 item_type 且不要求条目存在', () async {
    final db = context.data.database.database;
    Map<String, Object?> row(String type, String id) => {
      'note_path': '/note',
      'item_type': type,
      'item_id': id,
      'created_at': '2025-01-01T00:00:00.000Z',
    };

    await db.insert('study_note_links', row('knowledge_point', 'MISSING-KP'));
    await db.insert('study_note_links', row('question', 'MISSING-Q'));
    await expectLater(
      db.insert('study_note_links', row('other', 'X')),
      throwsA(anything),
    );
    // The composite primary key rejects the same link twice.
    await expectLater(
      db.insert('study_note_links', row('knowledge_point', 'MISSING-KP')),
      throwsA(anything),
    );
    // Deliberately no foreign key to knowledge_points/questions.
    final foreignKeyRows = await db.rawQuery(
      'PRAGMA foreign_key_list(study_note_links)',
    );
    expect(foreignKeyRows, isEmpty);
  });

  test('外键和 adopted 唯一索引生效', () async {
    final db = context.data.database.database;
    await expectLater(
      db.insert('questions', {
        'id': 'Q-ORPHAN',
        'paper_id': 'P-MISSING',
        'type': 'other',
        'stem': 'orphan',
        'options_json': '[]',
        'knowledge_point_ids_json': '[]',
        'asset_ids_json': '[]',
        'created_at': '2025-01-01T00:00:00Z',
        'updated_at': '2025-01-01T00:00:00Z',
      }),
      throwsA(anything),
    );

    await db.insert('question_papers', {
      'id': 'P-1',
      'title': '试卷',
      'grade': '七年级',
      'subject': '数学',
      'created_at': '2025-01-01T00:00:00Z',
      'updated_at': '2025-01-01T00:00:00Z',
    });
    await db.insert('questions', {
      'id': 'Q-1',
      'paper_id': 'P-1',
      'type': 'other',
      'stem': '题目',
      'options_json': '[]',
      'knowledge_point_ids_json': '[]',
      'asset_ids_json': '[]',
      'created_at': '2025-01-01T00:00:00Z',
      'updated_at': '2025-01-01T00:00:00Z',
    });
    Map<String, Object?> generation(String id) => {
      'id': id,
      'question_id': 'Q-1',
      'model': 'test',
      'prompt_version': '1',
      'generated_at': '2025-01-01T00:00:00Z',
      'raw_response': '{}',
      'answer': '',
      'explanation_markdown': '',
      'suggested_links_json': '[]',
      'insufficient_basis': 0,
      'adopted': 1,
      'created_at': '2025-01-01T00:00:00Z',
    };

    await db.insert('ai_generations', generation('AI-1'));
    await expectLater(
      db.insert('ai_generations', generation('AI-2')),
      throwsA(anything),
    );
  });

  test('从版本 1 升级到版本 2 保留旧数据并启用 note_links', () async {
    final dir = await Directory.systemTemp.createTemp(
      'saber_study_upgrade_test_',
    );
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final paths = StudyStoragePaths(dir.path);
    final factory = StudyDatabase.defaultFactory();

    // Build a real version-1 database using the legacy migration only.
    final legacy = await factory.openDatabase(
      paths.databasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await StudyMigrations.migrate(db, from: 0, to: 1);
        },
      ),
    );
    await legacy.insert('study_assets', {
      'id': 'ASSET-LEGACY',
      'sha256': 'legacy-sha',
      'mime': 'image/png',
      'byte_size': 12,
      'local_path': 'assets/legacy.png',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('knowledge_points', {
      'id': 'KP-LEGACY',
      'grade': '七年级',
      'subject': '数学',
      'chapter_path_json': '["第一章"]',
      'title': '旧知识点',
      'content': '旧内容',
      'keywords_json': '[]',
      'prerequisite_ids_json': '[]',
      'related_ids_json': '[]',
      'asset_ids_json': '[]',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    expect(
      (await legacy.rawQuery('PRAGMA user_version')).first['user_version'],
      1,
    );
    final legacyTables = await legacy.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    expect(
      legacyTables.map((row) => row['name']),
      isNot(contains('study_note_links')),
    );
    await legacy.close();

    // Reopening through StudyDatabase runs v1 -> v2 and bumps user_version.
    final upgraded = await StudyDatabase.open(paths, databaseFactory: factory);
    addTearDown(upgraded.close);
    final db = upgraded.database;
    expect((await db.rawQuery('PRAGMA user_version')).first['user_version'], 2);
    final migrations = await db.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2]);
    expect((await db.rawQuery('PRAGMA foreign_keys')).first['foreign_keys'], 1);

    final assets = await db.query(
      'study_assets',
      where: 'id = ?',
      whereArgs: ['ASSET-LEGACY'],
    );
    expect(assets, hasLength(1));
    expect(assets.single['sha256'], 'legacy-sha');
    expect(assets.single['local_path'], 'assets/legacy.png');
    final knowledgePoints = await db.query(
      'knowledge_points',
      where: 'id = ?',
      whereArgs: ['KP-LEGACY'],
    );
    expect(knowledgePoints, hasLength(1));
    expect(knowledgePoints.single['title'], '旧知识点');
    expect(knowledgePoints.single['content'], '旧内容');

    final indexes = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_study_note_links_item'",
    );
    expect(indexes, hasLength(1));

    // The new table is usable through the repository after the upgrade,
    // including references to items missing from the legacy library.
    final repository = StudyRepository(upgraded);
    const notePath = '/2025-03-10 学习笔记';
    await repository.addNoteLinks(notePath, const [
      StudyNoteReference(
        itemType: StudyNoteItemType.knowledgePoint,
        itemId: 'KP-LEGACY',
      ),
      StudyNoteReference(
        itemType: StudyNoteItemType.question,
        itemId: 'Q-MISSING',
      ),
    ], now: DateTime.utc(2025, 3, 10, 12));
    final links = await repository.getNoteLinks(notePath);
    expect(links, hasLength(2));
    expect(links.map((link) => link.createdAt).toSet(), {
      '2025-03-10T12:00:00.000Z',
    });
    expect(
      links.map((link) => '${link.itemType.wireName}:${link.itemId}').toSet(),
      {'knowledge_point:KP-LEGACY', 'question:Q-MISSING'},
    );
    final reverse = await repository.getLinksForItem(
      StudyNoteItemType.knowledgePoint,
      'KP-LEGACY',
    );
    expect(reverse, hasLength(1));
    expect(reverse.single.notePath, notePath);
  });
}
