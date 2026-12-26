import 'dart:convert';
import 'dart:typed_data';

import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

const String _kp1 = 'MATH-G7-UP-0103';
const String _kp2 = 'MATH-G7-UP-0201';
const String _missingKp = 'KP-NOT-IN-LIBRARY';

Uint8List _jsonBytes(Object? json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

Map<String, dynamic> _knowledgeBase() =>
    jsonDecode(readStudyFixture(validKnowledgeBasePath))
        as Map<String, dynamic>;

Future<void> _importBoth(StudyTestContext context) async {
  final kb = await context.formats.importBytes(
    readStudyFixtureBytes(validKnowledgeBasePath),
  );
  expect(kb.preview.canImport, isTrue, reason: '${kb.preview.errors}');
  final qb = await context.formats.importBytes(
    readStudyFixtureBytes(validQuestionBankPath),
  );
  expect(qb.preview.canImport, isTrue, reason: '${qb.preview.errors}');
}

Future<Map<String, Object?>?> _keyRow(
  StudyTestContext context,
  String id,
) async {
  final rows = await context.data.database.database.query(
    'study_key_knowledge_points',
    where: 'knowledge_point_id = ?',
    whereArgs: [id],
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first;
}

Future<int> _keyCount(StudyTestContext context) async {
  final rows = await context.data.database.database.rawQuery(
    'SELECT COUNT(*) AS c FROM study_key_knowledge_points',
  );
  return rows.first['c']! as int;
}

final Matcher _throwsEmptyId = throwsA(
  isA<ArgumentError>().having((error) => error.message, 'message', 'id 不能为空'),
);

void main() {
  late StudyTestContext context;
  late StudyRepository repository;

  setUp(() async {
    context = await openStudyTestContext();
    repository = context.data.repository;
  });

  tearDown(() async {
    await context.dispose();
  });

  test('重点标记：新增、幂等保留 created_at、UTC ISO 时间与移除', () async {
    await repository.setKnowledgePointKey(
      'KP-A',
      true,
      now: DateTime.parse('2025-03-10T12:00:00+08:00'),
    );
    expect(await repository.isKnowledgePointKey('KP-A'), isTrue);
    expect(await repository.isKnowledgePointKey('KP-B'), isFalse);
    expect(await repository.getKeyKnowledgePointIds(), {'KP-A'});
    expect(
      (await _keyRow(context, 'KP-A'))!['created_at'],
      '2025-03-10T04:00:00.000Z',
    );
    expect(await _keyCount(context), 1);

    // Setting the same mark again (with a later now) keeps the original row.
    await repository.setKnowledgePointKey(
      'KP-A',
      true,
      now: DateTime.utc(2026, 1, 1),
    );
    expect(await _keyCount(context), 1);
    expect(
      (await _keyRow(context, 'KP-A'))!['created_at'],
      '2025-03-10T04:00:00.000Z',
    );

    // The default now is stored as UTC ISO8601.
    await repository.setKnowledgePointKey('KP-B', true);
    final defaultCreatedAt =
        (await _keyRow(context, 'KP-B'))!['created_at']! as String;
    expect(
      defaultCreatedAt,
      matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$')),
    );
    expect(DateTime.parse(defaultCreatedAt).isUtc, isTrue);
    await repository.setKnowledgePointKey(
      'KP-C',
      true,
      now: DateTime.parse('2025-03-10T12:00:00+08:00'),
    );
    expect(
      (await _keyRow(context, 'KP-C'))!['created_at'],
      '2025-03-10T04:00:00.000Z',
    );
    expect(await repository.getKeyKnowledgePointIds(), {
      'KP-A',
      'KP-B',
      'KP-C',
    });

    // Unmarking removes only that row and is a no-op when already absent.
    await repository.setKnowledgePointKey('KP-A', false);
    await repository.setKnowledgePointKey('KP-A', false);
    expect(await repository.isKnowledgePointKey('KP-A'), isFalse);
    expect(await repository.getKeyKnowledgePointIds(), {'KP-B', 'KP-C'});
    expect(await _keyCount(context), 2);

    // Marking again after removal creates a fresh row with the new timestamp.
    await repository.setKnowledgePointKey(
      'KP-A',
      true,
      now: DateTime.utc(2025, 5, 5),
    );
    expect(await repository.isKnowledgePointKey('KP-A'), isTrue);
    expect(
      (await _keyRow(context, 'KP-A'))!['created_at'],
      '2025-05-05T00:00:00.000Z',
    );

    // The returned set is an unmodifiable snapshot.
    final ids = await repository.getKeyKnowledgePointIds();
    expect(() => ids.add('KP-X'), throwsUnsupportedError);
    expect(ids, {'KP-A', 'KP-B', 'KP-C'});
  });

  test('重点标记：可先于知识点写入且只查询标记表', () async {
    // The knowledge point does not exist yet; marking is still allowed.
    await repository.setKnowledgePointKey(
      _kp1,
      true,
      now: DateTime.utc(2025, 3, 10),
    );
    expect(await repository.getKnowledgePoint(_kp1), isNull);
    expect(await repository.isKnowledgePointKey(_kp1), isTrue);
    expect(await repository.getKeyKnowledgePointIds(), {_kp1});
    expect(
      (await _keyRow(context, _kp1))!['created_at'],
      '2025-03-10T00:00:00.000Z',
    );

    // Importing the knowledge point keeps the existing mark and timestamp.
    await _importBoth(context);
    expect(await repository.getKnowledgePoint(_kp1), isNotNull);
    expect(await repository.isKnowledgePointKey(_kp1), isTrue);
    expect(
      (await _keyRow(context, _kp1))!['created_at'],
      '2025-03-10T00:00:00.000Z',
    );

    // A mark for an id that never existed is reported as well: the mark table
    // is never joined against knowledge_points.
    await repository.setKnowledgePointKey(
      _missingKp,
      true,
      now: DateTime.utc(2025, 3, 11),
    );
    expect(await repository.getKnowledgePoint(_missingKp), isNull);
    expect(await repository.isKnowledgePointKey(_missingKp), isTrue);
    expect(await repository.getKeyKnowledgePointIds(), {_kp1, _missingKp});
  });

  test('重点标记：空 id 抛出 ArgumentError 且不写库', () async {
    await expectLater(
      repository.setKnowledgePointKey('', true),
      _throwsEmptyId,
    );
    await expectLater(
      repository.setKnowledgePointKey('', false),
      _throwsEmptyId,
    );
    await expectLater(repository.isKnowledgePointKey(''), _throwsEmptyId);
    expect(await _keyCount(context), 0);
  });

  test('重点标记：导入、更新与重复导入同一 ID 后保留', () async {
    // A mark may be written before the knowledge point is imported.
    await repository.setKnowledgePointKey(
      _kp2,
      true,
      now: DateTime.utc(2025, 3, 10),
    );
    await _importBoth(context);
    expect(
      (await _keyRow(context, _kp2))!['created_at'],
      '2025-03-10T00:00:00.000Z',
    );
    expect(await repository.isKnowledgePointKey(_kp2), isTrue);

    // Import a new mark after the knowledge point already exists.
    await repository.setKnowledgePointKey(
      _kp1,
      true,
      now: DateTime.utc(2025, 3, 11),
    );
    final beforeRepetition = await _keyRow(context, _kp1);

    // Re-importing the identical document is a no-op for data and marks.
    final repeated = await context.formats.importBytes(
      readStudyFixtureBytes(validKnowledgeBasePath),
    );
    expect(repeated.preview.canImport, isTrue);
    expect(repeated.unchanged, 2);
    expect(await _keyRow(context, _kp1), equals(beforeRepetition));
    expect(await repository.isKnowledgePointKey(_kp2), isTrue);

    // Updating the same knowledge point's content must keep the mark and its
    // original created_at.
    final updated = _knowledgeBase();
    final points = (updated['knowledge_points'] as List)
        .cast<Map<String, dynamic>>();
    final first = points.firstWhere((point) => point['id'] == _kp1);
    first['title'] = '有理数及其分类（更新）';
    first['content'] = '更新后的知识点内容。';
    final updateResult = await context.formats.importBytes(_jsonBytes(updated));
    expect(updateResult.preview.canImport, isTrue);
    expect(updateResult.updated, 1);
    expect((await repository.getKnowledgePoint(_kp1))!.title, '有理数及其分类（更新）');
    expect(await repository.isKnowledgePointKey(_kp1), isTrue);
    expect(await _keyRow(context, _kp1), equals(beforeRepetition));
    expect(await repository.isKnowledgePointKey(_kp2), isTrue);
    expect(await repository.getKeyKnowledgePointIds(), {_kp1, _kp2});
  });

  test('重点标记：不进入导出 JSON，清空数据重新导入后仍保留', () async {
    await _importBoth(context);
    final kbBefore = await context.formats.exportKnowledgeBase();
    final qbBefore = await context.formats.exportQuestionBank();

    await repository.setKnowledgePointKey(
      _kp1,
      true,
      now: DateTime.utc(2025, 3, 10),
    );
    await repository.setKnowledgePointKey(
      _kp2,
      true,
      now: DateTime.utc(2025, 3, 11),
    );
    await repository.setKnowledgePointKey(
      _missingKp,
      true,
      now: DateTime.utc(2025, 3, 12),
    );

    // Marking is local state only: both exports stay byte-for-byte identical.
    final kbAfter = await context.formats.exportKnowledgeBase();
    final qbAfter = await context.formats.exportQuestionBank();
    expect(kbAfter, kbBefore);
    expect(qbAfter, qbBefore);
    for (final text in [kbAfter, qbAfter]) {
      expect(text, isNot(contains('study_key_knowledge_points')));
      expect(text, isNot(contains('is_key')));
      expect(text, isNot(contains('isKey')));
      expect(text, isNot(contains('_key')));
    }
    final kbJson = jsonDecode(kbAfter) as Map<String, dynamic>;
    for (final point in (kbJson['knowledge_points'] as List)) {
      final keys = (point as Map<String, dynamic>).keys.toSet();
      expect(keys, isNot(contains('key')));
      expect(keys, isNot(contains('is_key')));
      expect(keys, isNot(contains('key_mark')));
    }
    final qbJson = jsonDecode(qbAfter) as Map<String, dynamic>;
    for (final question in (qbJson['questions'] as List)) {
      final keys = (question as Map<String, dynamic>).keys.toSet();
      expect(keys, isNot(contains('key')));
      expect(keys, isNot(contains('is_key')));
    }

    // Clearing the library data (not the local mark table) and importing the
    // exported documents again keeps every mark and its created_at.
    await clearStudyData(context);
    expect(await repository.countKnowledgePoints(), 0);
    expect(await repository.getKeyKnowledgePointIds(), {
      _kp1,
      _kp2,
      _missingKp,
    });
    final kbReimport = await context.formats.importBytes(utf8.encode(kbAfter));
    final qbReimport = await context.formats.importBytes(utf8.encode(qbAfter));
    expect(
      kbReimport.preview.canImport,
      isTrue,
      reason: '${kbReimport.preview.errors}',
    );
    expect(
      qbReimport.preview.canImport,
      isTrue,
      reason: '${qbReimport.preview.errors}',
    );
    expect(await repository.countKnowledgePoints(), 2);
    expect(await repository.getKeyKnowledgePointIds(), {
      _kp1,
      _kp2,
      _missingKp,
    });
    expect(
      (await _keyRow(context, _kp1))!['created_at'],
      '2025-03-10T00:00:00.000Z',
    );
    expect(
      (await _keyRow(context, _kp2))!['created_at'],
      '2025-03-11T00:00:00.000Z',
    );
    expect(await context.formats.exportKnowledgeBase(), kbBefore);
    expect(await context.formats.exportQuestionBank(), qbBefore);
  });

  test('重点标记：删除知识点时清除，重新导入原 JSON 不会恢复', () async {
    await _importBoth(context);
    await repository.setKnowledgePointKey(
      _kp1,
      true,
      now: DateTime.utc(2025, 3, 10),
    );
    await repository.setKnowledgePointKey(
      _kp2,
      true,
      now: DateTime.utc(2025, 3, 11),
    );
    await repository.setKnowledgePointKey(
      _missingKp,
      true,
      now: DateTime.utc(2025, 3, 12),
    );

    expect(await repository.deleteKnowledgePoint(_kp1), 1);
    expect(await repository.getKnowledgePoint(_kp1), isNull);
    expect(await repository.isKnowledgePointKey(_kp1), isFalse);
    expect(await repository.isKnowledgePointKey(_kp2), isTrue);
    expect(await repository.getKeyKnowledgePointIds(), {_kp2, _missingKp});

    // Re-importing the original document restores the knowledge point and its
    // declarations, but not the local mark.
    final restored = await context.formats.importBytes(
      readStudyFixtureBytes(validKnowledgeBasePath),
    );
    expect(
      restored.preview.canImport,
      isTrue,
      reason: '${restored.preview.errors}',
    );
    expect(restored.inserted, 1);
    final point = await repository.getKnowledgePoint(_kp1);
    expect(point, isNotNull);
    expect(point!.relatedIds, [_kp2]);
    expect(await repository.isKnowledgePointKey(_kp1), isFalse);
    expect(await repository.getKeyKnowledgePointIds(), {_kp2, _missingKp});
    // The untouched mark keeps its original created_at.
    expect(
      (await _keyRow(context, _kp2))!['created_at'],
      '2025-03-11T00:00:00.000Z',
    );
    // The re-imported knowledge point can be marked again with a new time.
    await repository.setKnowledgePointKey(
      _kp1,
      true,
      now: DateTime.utc(2025, 6, 1),
    );
    expect(
      (await _keyRow(context, _kp1))!['created_at'],
      '2025-06-01T00:00:00.000Z',
    );
  });
}
