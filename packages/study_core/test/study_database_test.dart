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

  test('创建版本 3 的全部学习库表和索引', () async {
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
        'study_key_knowledge_points',
      }),
    );
    final versionRows = await db.rawQuery('PRAGMA user_version');
    expect(StudyDatabase.currentVersion, 3);
    expect(versionRows.first['user_version'], 3);
    final migrations = await db.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2, 3]);
    final foreignKeys = await db.rawQuery('PRAGMA foreign_keys');
    expect(foreignKeys.first['foreign_keys'], 1);

    final indexes = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' "
      "AND name LIKE 'idx_study_%'",
    );
    expect(indexes.length, greaterThanOrEqualTo(10));
    expect(
      indexes.map((row) => row['name']! as String).toSet(),
      containsAll(<String>[
        'idx_study_note_links_item',
        'idx_study_key_kps_created',
      ]),
    );
    final noteIndex = await db.rawQuery(
      "SELECT tbl_name FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_study_note_links_item'",
    );
    expect(noteIndex.single['tbl_name'], 'study_note_links');
    final keyIndex = await db.rawQuery(
      "SELECT tbl_name FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_study_key_kps_created'",
    );
    expect(keyIndex.single['tbl_name'], 'study_key_knowledge_points');
    final keyIndexColumns = await db.rawQuery(
      'PRAGMA index_info(idx_study_key_kps_created)',
    );
    expect(keyIndexColumns.map((row) => row['name']), ['created_at']);
    final keyColumns = await db.rawQuery(
      'PRAGMA table_info(study_key_knowledge_points)',
    );
    expect(keyColumns.map((row) => row['name']), [
      'knowledge_point_id',
      'created_at',
    ]);
    expect(
      keyColumns
          .where((row) => row['pk'] == 1)
          .map((row) => row['name'])
          .toList(),
      ['knowledge_point_id'],
    );
    // A TEXT PRIMARY KEY is not reported as `NOT NULL` by `table_info`, so
    // only the timestamp column is checked here.
    expect(keyColumns.last['notnull'], 1);
    // Deliberately no foreign key: marks may reference missing items and are
    // cleaned up explicitly by the repository.
    final keyForeignKeys = await db.rawQuery(
      'PRAGMA foreign_key_list(study_key_knowledge_points)',
    );
    expect(keyForeignKeys, isEmpty);
  });

  test('不支持降级或未注册的目标版本', () async {
    final db = context.data.database.database;
    await expectLater(
      StudyMigrations.migrate(db, from: 3, to: 0),
      throwsStateError,
    );
    await expectLater(
      StudyMigrations.migrate(db, from: 3, to: 2),
      throwsStateError,
    );
    await expectLater(
      StudyMigrations.migrate(db, from: 3, to: 4),
      throwsStateError,
    );
    // Re-applying the current version is still a valid no-op.
    await StudyMigrations.migrate(db, from: 3, to: 3);
  });

  test('从 0 直接迁移到当前版本会依次执行 v1、v2 和 v3', () async {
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
    expect(migrations.map((row) => row['version']), [1, 2, 3]);
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    expect(
      tables.map((row) => row['name']),
      containsAll(<String>[
        'study_note_links',
        'knowledge_points',
        'study_key_knowledge_points',
      ]),
    );
    final keyColumns = await db.rawQuery(
      'PRAGMA table_info(study_key_knowledge_points)',
    );
    expect(keyColumns, hasLength(2));
    await expectLater(
      StudyMigrations.migrate(db, from: 3, to: 4),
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

  test('从版本 1 升级到当前版本保留旧数据并启用 note_links 与重点标记', () async {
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
    expect(
      legacyTables.map((row) => row['name']),
      isNot(contains('study_key_knowledge_points')),
    );
    await legacy.close();

    // Reopening through StudyDatabase runs v1 -> v2 -> v3 and bumps
    // user_version.
    final upgraded = await StudyDatabase.open(paths, databaseFactory: factory);
    addTearDown(upgraded.close);
    final db = upgraded.database;
    expect((await db.rawQuery('PRAGMA user_version')).first['user_version'], 3);
    final migrations = await db.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2, 3]);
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

    // The v3 table is also usable through the repository after the upgrade,
    // including a mark for an item missing from the legacy library.
    await repository.setKnowledgePointKey(
      'KP-LEGACY',
      true,
      now: DateTime.utc(2025, 4, 1),
    );
    await repository.setKnowledgePointKey('KP-MISSING', true);
    expect(await repository.isKnowledgePointKey('KP-LEGACY'), isTrue);
    expect(await repository.isKnowledgePointKey('KP-MISSING'), isTrue);
    expect(await repository.getKeyKnowledgePointIds(), {
      'KP-LEGACY',
      'KP-MISSING',
    });
    final keyRows = await db.query(
      'study_key_knowledge_points',
      where: 'knowledge_point_id = ?',
      whereArgs: ['KP-LEGACY'],
    );
    expect(keyRows.single['created_at'], '2025-04-01T00:00:00.000Z');
  });

  test('从版本 2 升级到版本 3 保留全部旧数据并启用重点标记', () async {
    final dir = await Directory.systemTemp.createTemp(
      'saber_study_v2_upgrade_test_',
    );
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final paths = StudyStoragePaths(dir.path);
    final factory = StudyDatabase.defaultFactory();

    // Build a real version-2 database using only the legacy migrations.
    final legacy = await factory.openDatabase(
      paths.databasePath,
      options: OpenDatabaseOptions(
        version: 2,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await StudyMigrations.migrate(db, from: 0, to: 2);
        },
      ),
    );
    addTearDown(() async {
      if (legacy.isOpen) await legacy.close();
    });

    await legacy.insert('study_assets', {
      'id': 'ASSET-V2',
      'sha256': 'v2-sha',
      'mime': 'image/png',
      'byte_size': 12,
      'local_path': 'assets/v2.png',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('knowledge_points', {
      'id': 'KP-V2-1',
      'grade': '七年级',
      'subject': '数学',
      'chapter_path_json': '["第一章"]',
      'title': '旧知识点一',
      'content': '旧内容一',
      'keywords_json': '["旧关键词"]',
      'difficulty': 2,
      'prerequisite_ids_json': '[]',
      'related_ids_json': '["KP-V2-2"]',
      'asset_ids_json': '[]',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('knowledge_points', {
      'id': 'KP-V2-2',
      'grade': '七年级',
      'subject': '数学',
      'chapter_path_json': '["第一章"]',
      'title': '旧知识点二',
      'content': '旧内容二',
      'keywords_json': '[]',
      'difficulty': 3,
      'prerequisite_ids_json': '["KP-V2-1"]',
      'related_ids_json': '[]',
      'asset_ids_json': '[]',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('question_papers', {
      'id': 'PAPER-V2',
      'title': '旧试卷',
      'grade': '七年级',
      'subject': '数学',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('questions', {
      'id': 'Q-V2',
      'paper_id': 'PAPER-V2',
      'type': 'short_answer',
      'stem': '旧题干',
      'options_json': '[]',
      'answer': '旧答案',
      'explanation': '旧解析',
      'knowledge_point_ids_json': '["KP-V2-1","KP-V2-2"]',
      'asset_ids_json': '["ASSET-V2"]',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('question_kp_links', {
      'question_id': 'Q-V2',
      'knowledge_point_id': 'KP-V2-1',
      'source': 'imported',
      'status': 'confirmed',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('question_kp_links', {
      'question_id': 'Q-V2',
      'knowledge_point_id': 'KP-V2-2',
      'source': 'manual',
      'status': 'confirmed',
      'reason': '旧人工关联',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('ai_generations', {
      'id': 'AI-V2',
      'question_id': 'Q-V2',
      'model': 'legacy-model',
      'prompt_version': '1',
      'generated_at': '2025-01-01T00:00:00.000Z',
      'raw_response': '{}',
      'answer': '旧AI答案',
      'explanation_markdown': '旧AI解析',
      'suggested_links_json': '[]',
      'insufficient_basis': 0,
      'adopted': 1,
      'created_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('study_note_links', {
      'note_path': '/旧笔记',
      'item_type': 'knowledge_point',
      'item_id': 'KP-V2-1',
      'created_at': '2025-01-01T00:00:00.000Z',
    });
    await legacy.insert('study_note_links', {
      'note_path': '/旧笔记',
      'item_type': 'question',
      'item_id': 'Q-V2',
      'created_at': '2025-01-01T00:00:00.000Z',
    });

    expect(
      (await legacy.rawQuery('PRAGMA user_version')).first['user_version'],
      2,
    );
    final legacyTables = await legacy.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    expect(
      legacyTables.map((row) => row['name']),
      isNot(contains('study_key_knowledge_points')),
    );
    final legacyMigrations = await legacy.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(legacyMigrations.map((row) => row['version']), [1, 2]);
    await legacy.close();

    // Reopening through StudyDatabase runs only v2 -> v3 and bumps
    // user_version.
    final upgraded = await StudyDatabase.open(paths, databaseFactory: factory);
    addTearDown(upgraded.close);
    final db = upgraded.database;
    expect((await db.rawQuery('PRAGMA user_version')).first['user_version'], 3);
    expect((await db.rawQuery('PRAGMA foreign_keys')).first['foreign_keys'], 1);
    final migrations = await db.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2, 3]);

    // Every old row is still present and unchanged.
    final assets = await db.query('study_assets');
    expect(assets, hasLength(1));
    expect(assets.single['id'], 'ASSET-V2');
    expect(assets.single['sha256'], 'v2-sha');
    expect(assets.single['local_path'], 'assets/v2.png');
    final knowledgePoints = await db.query('knowledge_points', orderBy: 'id');
    expect(knowledgePoints.map((row) => row['id']), ['KP-V2-1', 'KP-V2-2']);
    expect(knowledgePoints.first['title'], '旧知识点一');
    expect(knowledgePoints.first['content'], '旧内容一');
    expect(knowledgePoints.first['related_ids_json'], '["KP-V2-2"]');
    expect(knowledgePoints.last['prerequisite_ids_json'], '["KP-V2-1"]');
    final papers = await db.query('question_papers');
    expect(papers.single['title'], '旧试卷');
    final questions = await db.query('questions');
    expect(questions, hasLength(1));
    expect(questions.single['stem'], '旧题干');
    expect(questions.single['answer'], '旧答案');
    expect(
      questions.single['knowledge_point_ids_json'],
      '["KP-V2-1","KP-V2-2"]',
    );
    final links = await db.query(
      'question_kp_links',
      orderBy: 'knowledge_point_id',
    );
    expect(links.map((row) => row['knowledge_point_id']), [
      'KP-V2-1',
      'KP-V2-2',
    ]);
    expect(links.map((row) => row['source']), ['imported', 'manual']);
    expect(links.last['reason'], '旧人工关联');
    final generations = await db.query('ai_generations');
    expect(generations, hasLength(1));
    expect(generations.single['id'], 'AI-V2');
    final noteLinks = await db.query('study_note_links', orderBy: 'item_type');
    expect(noteLinks, hasLength(2));
    expect(noteLinks.map((row) => row['note_path']).toSet(), {'/旧笔记'});

    // The new table and its index exist with the expected shape.
    final keyColumns = await db.rawQuery(
      'PRAGMA table_info(study_key_knowledge_points)',
    );
    expect(keyColumns.map((row) => row['name']), [
      'knowledge_point_id',
      'created_at',
    ]);
    expect(
      await db.rawQuery('PRAGMA foreign_key_list(study_key_knowledge_points)'),
      isEmpty,
    );
    final keyIndexes = await db.rawQuery(
      "SELECT tbl_name FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_study_key_kps_created'",
    );
    expect(keyIndexes.single['tbl_name'], 'study_key_knowledge_points');

    // The new table is usable through the repository after the upgrade.
    final repository = StudyRepository(upgraded);
    await repository.setKnowledgePointKey(
      'KP-V2-1',
      true,
      now: DateTime.utc(2025, 5, 1, 8),
    );
    await repository.setKnowledgePointKey('KP-NOT-IMPORTED', true);
    expect(await repository.isKnowledgePointKey('KP-V2-1'), isTrue);
    expect(await repository.isKnowledgePointKey('KP-V2-2'), isFalse);
    expect(await repository.getKeyKnowledgePointIds(), {
      'KP-V2-1',
      'KP-NOT-IMPORTED',
    });
    final keyRows = await db.query(
      'study_key_knowledge_points',
      orderBy: 'knowledge_point_id',
    );
    expect(keyRows, hasLength(2));
    expect(
      keyRows.firstWhere(
        (row) => row['knowledge_point_id'] == 'KP-V2-1',
      )['created_at'],
      '2025-05-01T08:00:00.000Z',
    );

    // Old data is still intact after using the new table.
    expect(await repository.getKnowledgePoint('KP-V2-1'), isNotNull);
    expect(await repository.getQuestion('Q-V2'), isNotNull);
    expect(await repository.countAiGenerations(), 1);
  });
}
