import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'study_test_support.dart';

const String _targetKpId = 'KP-TARGET';

const List<String> _expectedOrderIds = [
  'Q-P03-ONLY',
  'Q-P04-ONLY',
  'Q-P05-ONLY',
  'Q-P01-ORDER-0',
  'Q-P01-TIE-A',
  'Q-P01-TIE-B',
  'Q-P01-NULL',
  'Q-P02-ONLY',
  'Q-P06-ONLY',
];

Uint8List _jsonBytes(Object? json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

Map<String, dynamic> _knowledgeBase() {
  final json = jsonDecode(
    readStudyFixture(validKnowledgeBasePath),
  ) as Map<String, dynamic>;
  final points = json['knowledge_points'] as List;
  final template = points.first as Map<String, dynamic>;
  points.add({
    ...template,
    'id': _targetKpId,
    'title': '目标知识点',
    'content': '用于反查题目。',
  });
  points.add({
    ...template,
    'id': 'KP-OTHER',
    'title': '其他知识点',
    'content': '不应返回该知识点的题目。',
  });
  return json;
}

Map<String, dynamic> _link(
  String knowledgePointId,
  String source,
  String status,
) {
  return {
    'knowledge_point_id': knowledgePointId,
    'source': source,
    'status': status,
  };
}

Map<String, dynamic> _question(
  String id,
  String paperId, {
  int? order,
  List<String> knowledgePointIds = const [],
  Map<String, dynamic>? personal,
}) {
  return {
    'id': id,
    'paper_id': paperId,
    'type': 'short_answer',
    if (order != null) 'order': order,
    'stem': '题目 $id',
    'knowledge_point_ids': knowledgePointIds,
    if (personal != null) 'personal': personal,
  };
}

Map<String, dynamic> _questionBank() {
  return {
    'schema_version': '1.0',
    'type': 'question_bank',
    'papers': [
      {
        'id': 'P-01',
        'title': '小写年级排在小写字母前',
        'grade': 'a-grade',
        'subject': 'Zeta',
      },
      {
        'id': 'P-02',
        'title': '大写年级应排在小写 a 之后',
        'grade': 'B-grade',
        'subject': 'Alpha',
      },
      {
        'id': 'P-03',
        'title': '小写学科排在 Math 之前',
        'grade': 'A-GRADE',
        'subject': 'english',
      },
      {
        'id': 'P-04',
        'title': '同学科第一张试卷',
        'grade': 'a-grade',
        'subject': 'math',
      },
      {
        'id': 'P-05',
        'title': '同学科第二张试卷',
        'grade': 'A-Grade',
        'subject': 'Math',
      },
      {'id': 'P-06', 'title': '后续年级', 'grade': 'C-grade', 'subject': 'Math'},
    ],
    'questions': [
      _question(
        'Q-P01-ORDER-0',
        'P-01',
        order: 0,
        knowledgePointIds: const [_targetKpId],
      ),
      _question(
        'Q-P01-TIE-A',
        'P-01',
        order: 2,
        personal: {
          'links': [_link(_targetKpId, 'manual', 'confirmed')],
        },
      ),
      _question(
        'Q-P01-TIE-B',
        'P-01',
        order: 2,
        personal: {
          'links': [_link(_targetKpId, 'ai', 'confirmed')],
        },
      ),
      _question('Q-P01-NULL', 'P-01', knowledgePointIds: const [_targetKpId]),
      _question(
        'Q-P02-ONLY',
        'P-02',
        order: 1,
        knowledgePointIds: const [_targetKpId],
      ),
      _question(
        'Q-EXCLUDE-SUGGESTED',
        'P-02',
        order: 2,
        personal: {
          'links': [_link(_targetKpId, 'ai', 'suggested')],
        },
      ),
      _question(
        'Q-EXCLUDE-IGNORED',
        'P-02',
        order: 3,
        personal: {
          'links': [_link(_targetKpId, 'ai', 'ignored')],
        },
      ),
      _question(
        'Q-P03-ONLY',
        'P-03',
        order: 1,
        knowledgePointIds: const [_targetKpId],
      ),
      _question(
        'Q-P04-ONLY',
        'P-04',
        order: 1,
        knowledgePointIds: const [_targetKpId],
      ),
      _question(
        'Q-P05-ONLY',
        'P-05',
        order: 1,
        knowledgePointIds: const [_targetKpId],
      ),
      _question(
        'Q-P06-ONLY',
        'P-06',
        order: 1,
        knowledgePointIds: const [_targetKpId],
      ),
      _question(
        'Q-OTHER-KP',
        'P-06',
        order: 2,
        knowledgePointIds: const ['KP-OTHER'],
      ),
      _question('Q-UNLINKED', 'P-06', order: 3),
      _question(
        'Q-ORPHAN-KP',
        'P-06',
        order: 4,
        personal: {
          'links': [_link('KP-MISSING', 'ai', 'confirmed')],
        },
      ),
    ],
  };
}

Future<void> _importData(StudyTestContext context) async {
  final kbResult = await context.formats.importBytes(
    _jsonBytes(_knowledgeBase()),
  );
  expect(
    kbResult.preview.canImport,
    isTrue,
    reason: '${kbResult.preview.errors}',
  );

  final qbResult = await context.formats.importBytes(
    _jsonBytes(_questionBank()),
  );
  expect(
    qbResult.preview.canImport,
    isTrue,
    reason: '${qbResult.preview.errors}',
  );
  expect(qbResult.preview.errors, isEmpty);
}

void main() {
  late StudyTestContext context;

  setUp(() async {
    context = await openStudyTestContext();
  });

  tearDown(() async {
    await context.dispose();
  });

  test('按已确认关联反查题目，排序与 listQuestions 一致', () async {
    await _importData(context);
    final repo = context.data.repository;

    final questions = await repo.listQuestionsForKnowledgePoint(
      _targetKpId,
      limit: 500,
    );

    expect(
      questions.map((question) => question.id).toList(),
      _expectedOrderIds,
    );
    final allQuestions = await repo.listQuestions(limit: 500);
    final expectedInGlobalOrder = allQuestions
        .map((question) => question.id)
        .where(_expectedOrderIds.contains)
        .toList();
    expect(
      questions.map((question) => question.id).toList(),
      expectedInGlobalOrder,
    );
    expect(questions.every((question) => question.personal == null), isTrue);
  });

  test('limit/offset 分页并归一化边界', () async {
    await _importData(context);
    final repo = context.data.repository;

    Future<List<String>> ids({int limit = 50, int offset = 0}) async {
      final questions = await repo.listQuestionsForKnowledgePoint(
        _targetKpId,
        limit: limit,
        offset: offset,
      );
      return questions.map((question) => question.id).toList();
    }

    expect(await ids(limit: 2), _expectedOrderIds.sublist(0, 2));
    expect(await ids(limit: 2, offset: 2), _expectedOrderIds.sublist(2, 4));
    expect(await ids(limit: 3, offset: 5), _expectedOrderIds.sublist(5, 8));
    expect(await ids(limit: 2, offset: 8), _expectedOrderIds.sublist(8));
    expect(await ids(limit: 2, offset: 9), isEmpty);

    expect(await ids(limit: 0), [_expectedOrderIds.first]);
    expect(await ids(limit: -10, offset: -5), [_expectedOrderIds.first]);
    expect(await ids(limit: 1000), _expectedOrderIds);
  });

  test('只返回 confirmed 关联，包含 imported/manual/AI', () async {
    await _importData(context);
    final repo = context.data.repository;

    final questions = await repo.listQuestionsForKnowledgePoint(
      _targetKpId,
      limit: 100,
    );
    final ids = questions.map((question) => question.id).toSet();
    expect(
      ids,
      containsAll(<String>['Q-P01-ORDER-0', 'Q-P01-TIE-A', 'Q-P01-TIE-B']),
    );
    expect(ids, isNot(contains('Q-EXCLUDE-SUGGESTED')));
    expect(ids, isNot(contains('Q-EXCLUDE-IGNORED')));
    expect(ids, isNot(contains('Q-OTHER-KP')));
    expect(ids, isNot(contains('Q-UNLINKED')));
    expect(ids, isNot(contains('Q-ORPHAN-KP')));

    final rows = await context.data.database.database.query(
      'question_kp_links',
      columns: ['question_id', 'source', 'status'],
      where: 'knowledge_point_id = ?',
      whereArgs: const [_targetKpId],
    );
    final byQuestion = {
      for (final row in rows)
        row['question_id']! as String: (
          row['source']! as String,
          row['status']! as String,
        ),
    };
    expect(byQuestion['Q-P01-ORDER-0'], ('imported', 'confirmed'));
    expect(byQuestion['Q-P01-TIE-A'], ('manual', 'confirmed'));
    expect(byQuestion['Q-P01-TIE-B'], ('ai', 'confirmed'));
  });

  test('知识点不存在时返回空，即使存在孤立的 confirmed 关联', () async {
    await _importData(context);
    final repo = context.data.repository;
    final orphanLinks = await context.data.database.database.query(
      'question_kp_links',
      where: "knowledge_point_id = 'KP-MISSING' AND status = 'confirmed'",
    );
    expect(orphanLinks, hasLength(1));

    expect(await repo.listQuestionsForKnowledgePoint('KP-MISSING'), isEmpty);
    expect(await repo.listQuestionsForKnowledgePoint('KP-NOT-IN-DB'), isEmpty);
  });
}
