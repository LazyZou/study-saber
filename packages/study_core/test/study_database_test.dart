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

  test('创建版本 1 的全部学习库表和索引', () async {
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
      }),
    );
    final versionRows = await db.rawQuery('PRAGMA user_version');
    expect(versionRows.first['user_version'], 1);
    final migrations = await db.query('study_schema_migrations');
    expect(migrations.map((row) => row['version']), [1]);
    final foreignKeys = await db.rawQuery('PRAGMA foreign_keys');
    expect(foreignKeys.first['foreign_keys'], 1);

    final indexes = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' "
      "AND name LIKE 'idx_study_%'",
    );
    expect(indexes.length, greaterThanOrEqualTo(7));
  });

  test('不支持降级或未注册的目标版本', () async {
    final db = context.data.database.database;
    await expectLater(
      StudyMigrations.migrate(db, from: 1, to: 0),
      throwsStateError,
    );
    await expectLater(
      StudyMigrations.migrate(db, from: 1, to: 2),
      throwsStateError,
    );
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
}
