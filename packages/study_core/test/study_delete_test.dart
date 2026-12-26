import 'dart:convert';

import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

const String _t0 = '2025-01-01T00:00:00.000Z';
const String _t1 = '2025-01-02T00:00:00.000Z';

const List<StudyNoteReference> _noteKp1 = [
  StudyNoteReference(
    itemType: StudyNoteItemType.knowledgePoint,
    itemId: 'KP-1',
  ),
];

final Matcher _throwsEmptyId = throwsA(
  isA<ArgumentError>().having((error) => error.message, 'message', 'id 不能为空'),
);

Future<void> _insertKp(
  StudyTestContext context,
  String id, {
  List<String> prerequisite = const [],
  List<String> related = const [],
  String title = '知识点',
}) async {
  await context.data.database.database.insert('knowledge_points', {
    'id': id,
    'grade': '七年级',
    'subject': '数学',
    'textbook_version': '人教版',
    'volume': '上册',
    'chapter_path_json': jsonEncode(['第一章']),
    'title': title,
    'summary': '摘要',
    'content': '内容 $id',
    'keywords_json': jsonEncode(['关键词']),
    'difficulty': 1,
    'prerequisite_ids_json': jsonEncode(prerequisite),
    'related_ids_json': jsonEncode(related),
    'asset_ids_json': '[]',
    'source': '测试',
    'created_at': _t0,
    'updated_at': _t1,
  });
}

Future<void> _insertPaper(StudyTestContext context, String id) async {
  await context.data.database.database.insert('question_papers', {
    'id': id,
    'title': '试卷 $id',
    'grade': '七年级',
    'subject': '数学',
    'term': '上册',
    'year': 2025,
    'exam_type': '期中',
    'total_score': 100,
    'duration_minutes': 120,
    'created_at': _t0,
    'updated_at': _t1,
  });
}

Future<void> _insertQuestion(
  StudyTestContext context,
  String id, {
  required String paperId,
  List<String> kpIds = const [],
  String answer = '答案',
  String explanation = '解析',
  String stem = '题干',
  int order = 1,
}) async {
  await context.data.database.database.insert('questions', {
    'id': id,
    'paper_id': paperId,
    'type': 'short_answer',
    'section': '简答题',
    'question_order': order,
    'stem': stem,
    'options_json': '[]',
    'answer': answer,
    'explanation': explanation,
    'knowledge_point_ids_json': jsonEncode(kpIds),
    'difficulty': 2,
    'score': 3.5,
    'asset_ids_json': '[]',
    'created_at': _t0,
    'updated_at': _t1,
  });
}

Future<void> _insertLink(
  StudyTestContext context,
  String questionId,
  String knowledgePointId, {
  required String source,
  required String status,
  String? reason,
  num? confidence,
}) async {
  await context.data.database.database.insert('question_kp_links', {
    'question_id': questionId,
    'knowledge_point_id': knowledgePointId,
    'source': source,
    'status': status,
    'reason': reason,
    'confidence': confidence,
    'created_at': _t0,
    'updated_at': _t1,
  });
}

Future<void> _insertGeneration(
  StudyTestContext context,
  String id,
  String questionId, {
  bool adopted = false,
  String suggestedLinksJson = '[]',
}) async {
  await context.data.database.database.insert('ai_generations', {
    'id': id,
    'question_id': questionId,
    'model': 'test-model',
    'prompt_version': '1',
    'generated_at': _t0,
    'raw_response': '{}',
    'answer': 'AI 答案',
    'explanation_markdown': 'AI 解析',
    'suggested_links_json': suggestedLinksJson,
    'insufficient_basis': 0,
    'adopted': adopted ? 1 : 0,
    'created_at': _t0,
  });
}

Future<void> _insertAsset(StudyTestContext context, String id) async {
  await context.data.database.database.insert('study_assets', {
    'id': id,
    'sha256': 'sha-$id',
    'mime': 'image/png',
    'byte_size': 12,
    'local_path': 'assets/$id.png',
    'created_at': _t0,
    'updated_at': _t1,
  });
}

/// Raw snapshot of every study table, sorted by primary key, for exact
/// before/after comparisons (including timestamps and untouched columns).
Future<Map<String, List<Map<String, Object?>>>> _snapshotAll(
  StudyTestContext context,
) async {
  final db = context.data.database.database;
  const orderBy = <String, String>{
    'study_assets': 'id',
    'knowledge_points': 'id',
    'question_papers': 'id',
    'questions': 'id',
    'question_kp_links': 'question_id, knowledge_point_id',
    'ai_generations': 'id',
    'study_note_links': 'note_path, item_type, item_id',
    'study_key_knowledge_points': 'knowledge_point_id',
  };
  final result = <String, List<Map<String, Object?>>>{};
  for (final entry in orderBy.entries) {
    result[entry.key] = await db.query(entry.key, orderBy: entry.value);
  }
  return result;
}

Map<String, Map<String, Object?>> _byId(
  List<Map<String, Object?>> rows,
  String column,
) => {for (final row in rows) row[column]! as String: row};

List<String> _decodeList(Object? value) =>
    (jsonDecode(value! as String) as List<dynamic>).cast<String>().toList();

String _noteKey(Map<String, Object?> row) =>
    '${row['note_path']}|${row['item_type']}|${row['item_id']}';

Set<String> _noteKeys(List<Map<String, Object?>> rows) =>
    rows.map(_noteKey).toSet();

/// Fixture for deleting a single knowledge point (`KP-1`).
///
/// Covers every link source/status, import declarations, exact-match
/// reference IDs (`KP-10`, `KP-20`, `KP-1-EXTRA`), personal links, AI history,
/// note links, key marks, papers and assets.
Future<void> _seedKpDeleteFixture(StudyTestContext context) async {
  final repository = context.data.repository;
  await _insertKp(
    context,
    'KP-1',
    prerequisite: ['KP-2'],
    related: ['KP-3', 'KP-10'],
  );
  await _insertKp(
    context,
    'KP-2',
    prerequisite: ['KP-1', 'KP-10'],
    related: ['KP-1', 'KP-20', 'KP-1-EXTRA'],
  );
  await _insertKp(context, 'KP-3', prerequisite: ['KP-30'], related: ['KP-1']);
  await _insertKp(context, 'KP-10', prerequisite: ['KP-2'], related: ['KP-3']);
  await _insertKp(context, 'KP-20');
  await _insertKp(context, 'KP-30');
  await _insertKp(context, 'KP-1-EXTRA');

  await _insertPaper(context, 'P-1');
  await _insertPaper(context, 'P-2');

  await _insertQuestion(
    context,
    'Q-1',
    paperId: 'P-1',
    kpIds: ['KP-1', 'KP-2', 'KP-10'],
    answer: 'A1',
    explanation: 'E1',
    stem: 'S1',
    order: 1,
  );
  await _insertQuestion(
    context,
    'Q-2',
    paperId: 'P-1',
    kpIds: ['KP-1'],
    order: 2,
  );
  await _insertQuestion(
    context,
    'Q-3',
    paperId: 'P-1',
    kpIds: ['KP-2'],
    order: 3,
  );
  await _insertQuestion(
    context,
    'Q-4',
    paperId: 'P-1',
    kpIds: ['KP-10'],
    order: 4,
  );
  await _insertQuestion(
    context,
    'Q-5',
    paperId: 'P-1',
    kpIds: ['KP-1', 'KP-10'],
    order: 5,
  );
  await _insertQuestion(
    context,
    'Q-OTHER',
    paperId: 'P-2',
    kpIds: ['KP-2', 'KP-3', 'KP-10'],
    order: 1,
  );
  await _insertQuestion(context, 'Q-UNRELATED', paperId: 'P-2', order: 2);

  await _insertLink(
    context,
    'Q-1',
    'KP-1',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-2',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-10',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-3',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );
  await _insertLink(
    context,
    'Q-2',
    'KP-1',
    source: 'manual',
    status: 'confirmed',
    reason: '手动',
  );
  await _insertLink(
    context,
    'Q-2',
    'KP-2',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-3',
    'KP-1',
    source: 'ai',
    status: 'suggested',
    reason: 'AI 建议',
    confidence: 0.8,
  );
  await _insertLink(
    context,
    'Q-3',
    'KP-2',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );
  await _insertLink(
    context,
    'Q-4',
    'KP-1',
    source: 'ai',
    status: 'ignored',
    reason: 'AI 忽略',
    confidence: 0.2,
  );
  await _insertLink(
    context,
    'Q-5',
    'KP-1',
    source: 'ai',
    status: 'confirmed',
    reason: 'AI 已确认',
    confidence: 0.9,
  );
  await _insertLink(
    context,
    'Q-OTHER',
    'KP-2',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-OTHER',
    'KP-3',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-OTHER',
    'KP-10',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );

  await _insertGeneration(
    context,
    'AI-Q-1',
    'Q-1',
    adopted: true,
    suggestedLinksJson:
        '[{"knowledge_point_id":"KP-1","reason":"AI 建议","confidence":0.8},'
        '{"knowledge_point_id":"KP-2","reason":"AI 建议","confidence":0.7}]',
  );
  await _insertGeneration(
    context,
    'AI-Q-2',
    'Q-2',
    suggestedLinksJson:
        '[{"knowledge_point_id":"KP-1","reason":"AI 建议","confidence":0.6}]',
  );
  await _insertGeneration(context, 'AI-Q-OTHER', 'Q-OTHER', adopted: true);
  await _insertAsset(context, 'ASSET-1');

  await repository.addNoteLinks('/note-a', const [
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-1',
    ),
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-2',
    ),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-1'),
  ], now: DateTime.utc(2025, 3, 1));
  await repository.addNoteLinks('/note-b', const [
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-1',
    ),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-2'),
  ], now: DateTime.utc(2025, 3, 2));
  await repository.addNoteLinks('/note-c', const [
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-10',
    ),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-OTHER'),
  ], now: DateTime.utc(2025, 3, 3));

  await repository.setKnowledgePointKey(
    'KP-1',
    true,
    now: DateTime.utc(2025, 3, 10),
  );
  await repository.setKnowledgePointKey(
    'KP-2',
    true,
    now: DateTime.utc(2025, 3, 11),
  );
  await repository.setKnowledgePointKey(
    'KP-10',
    true,
    now: DateTime.utc(2025, 3, 12),
  );
  await repository.setKnowledgePointKey(
    'KP-MISSING',
    true,
    now: DateTime.utc(2025, 3, 13),
  );
}

/// Fixture for deleting knowledge points `KP-A` and `KP-B` as one batch.
///
/// They reference each other, are referenced by surviving knowledge points,
/// and appear in question declarations, links of every source, AI history,
/// note links and key marks.
Future<void> _seedBatchKpFixture(StudyTestContext context) async {
  final repository = context.data.repository;
  await _insertKp(
    context,
    'KP-A',
    prerequisite: ['KP-B', 'KP-C'],
    related: ['KP-D'],
  );
  await _insertKp(
    context,
    'KP-B',
    prerequisite: ['KP-A'],
    related: ['KP-C', 'KP-E'],
  );
  await _insertKp(
    context,
    'KP-C',
    prerequisite: ['KP-D', 'KP-A'],
    related: ['KP-B'],
  );
  await _insertKp(
    context,
    'KP-D',
    prerequisite: ['KP-A', 'KP-E'],
    related: ['KP-B', 'KP-F'],
  );
  await _insertKp(
    context,
    'KP-E',
    prerequisite: ['KP-F'],
    related: ['KP-C', 'KP-G'],
  );
  await _insertKp(context, 'KP-F', prerequisite: ['KP-D'], related: ['KP-E']);
  await _insertKp(context, 'KP-G');
  await _insertKp(context, 'KP-H', prerequisite: ['KP-A'], related: ['KP-B']);

  await _insertPaper(context, 'P-BATCH');
  await _insertQuestion(
    context,
    'Q-A1',
    paperId: 'P-BATCH',
    kpIds: ['KP-A', 'KP-B', 'KP-C'],
    order: 1,
  );
  await _insertQuestion(
    context,
    'Q-B1',
    paperId: 'P-BATCH',
    kpIds: ['KP-B', 'KP-A', 'KP-H'],
    order: 2,
  );
  await _insertQuestion(
    context,
    'Q-C1',
    paperId: 'P-BATCH',
    kpIds: ['KP-C', 'KP-D'],
    order: 3,
  );
  await _insertQuestion(
    context,
    'Q-OTHER',
    paperId: 'P-BATCH',
    kpIds: ['KP-C'],
    order: 4,
  );
  await _insertQuestion(context, 'Q-UNRELATED', paperId: 'P-BATCH', order: 5);

  await _insertLink(
    context,
    'Q-A1',
    'KP-A',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-A1',
    'KP-B',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-A1',
    'KP-C',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-A1',
    'KP-D',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );
  await _insertLink(
    context,
    'Q-A1',
    'KP-E',
    source: 'ai',
    status: 'suggested',
    reason: 'AI 建议',
    confidence: 0.8,
  );
  await _insertLink(
    context,
    'Q-A1',
    'KP-F',
    source: 'ai',
    status: 'ignored',
    reason: 'AI 忽略',
    confidence: 0.2,
  );
  await _insertLink(
    context,
    'Q-B1',
    'KP-B',
    source: 'manual',
    status: 'confirmed',
    reason: '手动',
  );
  await _insertLink(
    context,
    'Q-B1',
    'KP-A',
    source: 'ai',
    status: 'confirmed',
    reason: 'AI 已确认',
    confidence: 0.9,
  );
  await _insertLink(
    context,
    'Q-B1',
    'KP-H',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-C1',
    'KP-C',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-C1',
    'KP-D',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-OTHER',
    'KP-C',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );

  await _insertGeneration(
    context,
    'AI-Q-A1',
    'Q-A1',
    adopted: true,
    suggestedLinksJson:
        '[{"knowledge_point_id":"KP-A","reason":"AI 建议","confidence":0.8},'
        '{"knowledge_point_id":"KP-B","reason":"AI 建议","confidence":0.7}]',
  );
  await _insertGeneration(context, 'AI-Q-B1', 'Q-B1');
  await _insertGeneration(context, 'AI-Q-C1', 'Q-C1', adopted: true);
  await _insertAsset(context, 'ASSET-BATCH');

  await repository.addNoteLinks('/note-batch', const [
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-A',
    ),
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-B',
    ),
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-C',
    ),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-A1'),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-OTHER'),
  ], now: DateTime.utc(2025, 3, 1));
  await repository.addNoteLinks('/note-batch-2', const [
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-A',
    ),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-B1'),
  ], now: DateTime.utc(2025, 3, 2));

  await repository.setKnowledgePointKey(
    'KP-A',
    true,
    now: DateTime.utc(2025, 3, 10),
  );
  await repository.setKnowledgePointKey(
    'KP-B',
    true,
    now: DateTime.utc(2025, 3, 11),
  );
  await repository.setKnowledgePointKey(
    'KP-C',
    true,
    now: DateTime.utc(2025, 3, 12),
  );
  await repository.setKnowledgePointKey(
    'KP-MISSING',
    true,
    now: DateTime.utc(2025, 3, 13),
  );
}

/// Fixture for deleting questions. `Q-1` has links of every source/status,
/// two AI generations, and note links shared with other items. `P-Q2` holds a
/// single question so it becomes an empty-but-kept paper after deletion.
Future<void> _seedQuestionDeleteFixture(StudyTestContext context) async {
  final repository = context.data.repository;
  for (final id in ['KP-1', 'KP-2', 'KP-3', 'KP-4', 'KP-5', 'KP-6']) {
    await _insertKp(context, id);
  }
  await _insertPaper(context, 'P-Q1');
  await _insertPaper(context, 'P-Q2');
  await _insertAsset(context, 'ASSET-Q');

  await _insertQuestion(
    context,
    'Q-1',
    paperId: 'P-Q1',
    kpIds: ['KP-1', 'KP-2'],
    answer: 'A1',
    explanation: 'E1',
    stem: 'S1',
    order: 1,
  );
  await _insertQuestion(
    context,
    'Q-2',
    paperId: 'P-Q1',
    kpIds: ['KP-1', 'KP-2'],
    answer: 'A2',
    order: 2,
  );
  await _insertQuestion(
    context,
    'Q-3',
    paperId: 'P-Q1',
    kpIds: ['KP-2'],
    order: 3,
  );
  await _insertQuestion(
    context,
    'Q-OTHER',
    paperId: 'P-Q1',
    kpIds: ['KP-1', 'KP-4'],
    order: 4,
  );
  await _insertQuestion(
    context,
    'Q-ONLY',
    paperId: 'P-Q2',
    kpIds: ['KP-1'],
    order: 1,
  );

  await _insertLink(
    context,
    'Q-1',
    'KP-1',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-2',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-3',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-4',
    source: 'ai',
    status: 'suggested',
    reason: 'AI 建议',
    confidence: 0.8,
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-5',
    source: 'ai',
    status: 'ignored',
    reason: 'AI 忽略',
    confidence: 0.2,
  );
  await _insertLink(
    context,
    'Q-1',
    'KP-6',
    source: 'ai',
    status: 'confirmed',
    reason: 'AI 已确认',
    confidence: 0.9,
  );
  await _insertLink(
    context,
    'Q-2',
    'KP-1',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-2',
    'KP-2',
    source: 'manual',
    status: 'confirmed',
    reason: '手动',
  );
  await _insertLink(
    context,
    'Q-3',
    'KP-2',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-OTHER',
    'KP-1',
    source: 'manual',
    status: 'confirmed',
    reason: '人工关联',
  );
  await _insertLink(
    context,
    'Q-OTHER',
    'KP-4',
    source: 'imported',
    status: 'confirmed',
  );
  await _insertLink(
    context,
    'Q-ONLY',
    'KP-1',
    source: 'imported',
    status: 'confirmed',
  );

  await _insertGeneration(
    context,
    'AI-Q-1-1',
    'Q-1',
    adopted: true,
    suggestedLinksJson:
        '[{"knowledge_point_id":"KP-1","reason":"AI 建议","confidence":0.8}]',
  );
  await _insertGeneration(
    context,
    'AI-Q-1-2',
    'Q-1',
    suggestedLinksJson:
        '[{"knowledge_point_id":"KP-2","reason":"AI 建议","confidence":0.6}]',
  );
  await _insertGeneration(context, 'AI-Q-2', 'Q-2', adopted: true);
  await _insertGeneration(context, 'AI-Q-OTHER', 'Q-OTHER');
  await _insertGeneration(context, 'AI-Q-ONLY', 'Q-ONLY', adopted: true);

  await repository.addNoteLinks('/note-q', const [
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-1'),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-2'),
    StudyNoteReference(
      itemType: StudyNoteItemType.knowledgePoint,
      itemId: 'KP-1',
    ),
  ], now: DateTime.utc(2025, 3, 1));
  await repository.addNoteLinks('/note-q1-only', const [
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-1'),
  ], now: DateTime.utc(2025, 3, 2));
  await repository.addNoteLinks(
    '/note-kp-only',
    _noteKp1,
    now: DateTime.utc(2025, 3, 3),
  );
  await repository.addNoteLinks('/note-other', const [
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-OTHER'),
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q-ONLY'),
  ], now: DateTime.utc(2025, 3, 4));

  await repository.setKnowledgePointKey(
    'KP-1',
    true,
    now: DateTime.utc(2025, 3, 10),
  );
  await repository.setKnowledgePointKey(
    'KP-2',
    true,
    now: DateTime.utc(2025, 3, 11),
  );
}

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

  test('删除单个知识点：清理全部关联并保留无关数据', () async {
    await _seedKpDeleteFixture(context);
    final before = await _snapshotAll(context);
    expect(before['knowledge_points'], hasLength(7));
    expect(before['question_kp_links'], hasLength(13));
    expect(before['study_note_links'], hasLength(7));
    expect(before['study_key_knowledge_points'], hasLength(4));

    expect(await repository.deleteKnowledgePoint('KP-1'), 1);
    final after = await _snapshotAll(context);

    // The knowledge point row is gone; every other row remains.
    expect(after['knowledge_points'], hasLength(6));
    expect(
      after['knowledge_points']!.map((row) => row['id']),
      isNot(contains('KP-1')),
    );
    final kpsBefore = _byId(before['knowledge_points']!, 'id');
    final kpsAfter = _byId(after['knowledge_points']!, 'id');
    expect(kpsAfter.keys.toSet(), kpsBefore.keys.toSet().difference({'KP-1'}));
    const expectedPrerequisites = <String, List<String>>{
      'KP-2': ['KP-10'],
      'KP-3': ['KP-30'],
      'KP-10': ['KP-2'],
      'KP-20': [],
      'KP-30': [],
      'KP-1-EXTRA': [],
    };
    const expectedRelated = <String, List<String>>{
      'KP-2': ['KP-20', 'KP-1-EXTRA'],
      'KP-3': [],
      'KP-10': ['KP-3'],
      'KP-20': [],
      'KP-30': [],
      'KP-1-EXTRA': [],
    };
    for (final entry in kpsAfter.entries) {
      final original = Map<String, Object?>.of(kpsBefore[entry.key]!);
      final current = Map<String, Object?>.of(entry.value);
      expect(
        _decodeList(current.remove('prerequisite_ids_json')),
        expectedPrerequisites[entry.key],
        reason: '${entry.key} prerequisites',
      );
      expect(
        _decodeList(current.remove('related_ids_json')),
        expectedRelated[entry.key],
        reason: '${entry.key} related',
      );
      original.remove('prerequisite_ids_json');
      original.remove('related_ids_json');
      // Every other column (title, content, keywords, assets, timestamps...)
      // is untouched.
      expect(current, equals(original), reason: entry.key);
    }
    final kp2 = await repository.getKnowledgePoint('KP-2');
    expect(kp2!.prerequisiteIds, ['KP-10']);
    expect(kp2.relatedIds, ['KP-20', 'KP-1-EXTRA']);
    expect((await repository.getKnowledgePoint('KP-3'))!.relatedIds, isEmpty);
    expect((await repository.getKnowledgePoint('KP-10'))!.relatedIds, ['KP-3']);
    expect(
      (await repository.getKnowledgePoint('KP-1-EXTRA'))!.prerequisiteIds,
      isEmpty,
    );

    // Questions: only knowledge_point_ids_json loses KP-1; all other columns
    // (answer, explanation, stem, options, assets, personal-related fields,
    // timestamps) are byte-for-byte unchanged.
    expect(after['questions'], hasLength(7));
    final questionsBefore = _byId(before['questions']!, 'id');
    final questionsAfter = _byId(after['questions']!, 'id');
    const expectedQuestionKps = <String, List<String>>{
      'Q-1': ['KP-2', 'KP-10'],
      'Q-2': [],
      'Q-3': ['KP-2'],
      'Q-4': ['KP-10'],
      'Q-5': ['KP-10'],
      'Q-OTHER': ['KP-2', 'KP-3', 'KP-10'],
      'Q-UNRELATED': [],
    };
    for (final entry in questionsAfter.entries) {
      final original = Map<String, Object?>.of(questionsBefore[entry.key]!);
      final current = Map<String, Object?>.of(entry.value);
      expect(
        _decodeList(current.remove('knowledge_point_ids_json')),
        expectedQuestionKps[entry.key],
        reason: '${entry.key} knowledge points',
      );
      original.remove('knowledge_point_ids_json');
      expect(current, equals(original), reason: entry.key);
    }
    final q1 = await repository.getQuestion('Q-1', includePersonal: true);
    expect(q1!.knowledgePointIds, ['KP-2', 'KP-10']);
    expect(q1.answer, 'A1');
    expect(q1.explanation, 'E1');
    expect(q1.stem, 'S1');
    expect(q1.personal!.links, hasLength(1));
    expect(q1.personal!.links.single.knowledgePointId, 'KP-3');
    expect(q1.personal!.links.single.source, StudyLinkSource.manual);
    expect(q1.personal!.links.single.reason, '人工关联');
    expect(q1.personal!.aiGenerations.map((generation) => generation.id), [
      'AI-Q-1',
    ]);
    expect(
      (await repository.getEffectiveLinks('Q-1'))
          .map((link) => link.knowledgePointId)
          .toSet(),
      {'KP-10', 'KP-2', 'KP-3'},
    );
    // Q-2 only lost its manual KP-1 row and its KP-1 declaration; its AI
    // history and the imported KP-2 row remain.
    expect(await repository.getPersonalLinks('Q-2'), isEmpty);
    expect(
      (await repository.getQuestionLinks('Q-2'))
          .map((link) => link.knowledgePointId),
      ['KP-2'],
    );
    expect((await repository.getAiGenerations('Q-2')).map((gen) => gen.id), [
      'AI-Q-2',
    ]);
    expect(await repository.getQuestionLinks('Q-4'), isEmpty);
    expect(await repository.getQuestionLinks('Q-5'), isEmpty);

    // Links of every source/status for KP-1 are gone; all other link rows are
    // exactly as before.
    expect(after['question_kp_links'], hasLength(8));
    expect(
      after['question_kp_links']!.where(
        (row) => row['knowledge_point_id'] == 'KP-1',
      ),
      isEmpty,
    );
    expect(
      after['question_kp_links'],
      equals(
        before['question_kp_links']!
            .where((row) => row['knowledge_point_id'] != 'KP-1')
            .toList(),
      ),
    );
    expect(
      after['question_kp_links']!
          .map(
            (row) =>
                '${row['question_id']}:${row['knowledge_point_id']}:'
                '${row['source']}:${row['status']}',
          )
          .toSet(),
      {
        'Q-1:KP-2:imported:confirmed',
        'Q-1:KP-10:imported:confirmed',
        'Q-1:KP-3:manual:confirmed',
        'Q-2:KP-2:imported:confirmed',
        'Q-3:KP-2:manual:confirmed',
        'Q-OTHER:KP-2:imported:confirmed',
        'Q-OTHER:KP-3:imported:confirmed',
        'Q-OTHER:KP-10:manual:confirmed',
      },
    );

    // AI history is never rewritten: suggested links may still mention KP-1.
    expect(after['ai_generations'], equals(before['ai_generations']));
    expect(after['ai_generations'], hasLength(3));
    final ai1 = after['ai_generations']!.firstWhere(
      (row) => row['id'] == 'AI-Q-1',
    );
    expect((ai1['suggested_links_json']! as String), contains('"KP-1"'));

    // Papers and assets are untouched, even the second paper with questions.
    expect(after['question_papers'], equals(before['question_papers']));
    expect(after['question_papers'], hasLength(2));
    expect(after['study_assets'], equals(before['study_assets']));
    expect(after['study_assets'], hasLength(1));

    // Note links: only knowledge_point/KP-1 rows are removed.
    expect(after['study_note_links'], hasLength(5));
    expect(
      after['study_note_links'],
      equals(
        before['study_note_links']!
            .where(
              (row) =>
                  !(row['item_type'] == 'knowledge_point' &&
                      row['item_id'] == 'KP-1'),
            )
            .toList(),
      ),
    );
    expect(_noteKeys(after['study_note_links']!), {
      '/note-a|knowledge_point|KP-2',
      '/note-a|question|Q-1',
      '/note-b|question|Q-2',
      '/note-c|knowledge_point|KP-10',
      '/note-c|question|Q-OTHER',
    });
    expect(
      await repository.getLinksForItem(
        StudyNoteItemType.knowledgePoint,
        'KP-1',
      ),
      isEmpty,
    );

    // Only KP-1's key mark is removed; other marks keep their created_at.
    expect(after['study_key_knowledge_points'], hasLength(3));
    expect(await repository.getKeyKnowledgePointIds(), {
      'KP-2',
      'KP-10',
      'KP-MISSING',
    });
    expect(await repository.isKnowledgePointKey('KP-1'), isFalse);
    final keyRows = _byId(
      after['study_key_knowledge_points']!,
      'knowledge_point_id',
    );
    expect(keyRows['KP-2']!['created_at'], '2025-03-11T00:00:00.000Z');
    expect(keyRows['KP-10']!['created_at'], '2025-03-12T00:00:00.000Z');
    expect(keyRows['KP-MISSING']!['created_at'], '2025-03-13T00:00:00.000Z');

    // Missing ids are no-ops, including deleting the same id again.
    final stable = await _snapshotAll(context);
    expect(await repository.deleteKnowledgePoint('KP-404'), 0);
    expect(await repository.deleteKnowledgePoint('KP-1'), 0);
    expect(await _snapshotAll(context), equals(stable));

    // Empty ids throw before anything is written, even inside a batch that
    // also contains valid ids. An empty iterable is an accepted no-op.
    await expectLater(repository.deleteKnowledgePoint(''), _throwsEmptyId);
    await expectLater(
      repository.deleteKnowledgePoints(['KP-2', '', 'KP-3']),
      _throwsEmptyId,
    );
    expect(await repository.getKnowledgePoint('KP-2'), isNotNull);
    expect(await repository.getKnowledgePoint('KP-3'), isNotNull);
    expect(await _snapshotAll(context), equals(stable));
    expect(await repository.deleteKnowledgePoints(const <String>[]), 0);
  });

  test('删除知识点：引用列 JSON 无效时抛错并回滚整个事务', () async {
    await _seedKpDeleteFixture(context);
    final db = context.data.database.database;

    // Corrupt one question's declaration JSON.
    await db.update(
      'questions',
      {'knowledge_point_ids_json': 'not-json'},
      where: 'id = ?',
      whereArgs: ['Q-1'],
    );
    var before = await _snapshotAll(context);
    await expectLater(
      repository.deleteKnowledgePoint('KP-1'),
      throwsA(isA<FormatException>()),
    );
    // Links, note links, key marks, other question declarations and the
    // knowledge point all rolled back; the corrupt value is not rewritten.
    expect(await _snapshotAll(context), equals(before));
    expect(await repository.getKnowledgePoint('KP-1'), isNotNull);
    expect(await repository.isKnowledgePointKey('KP-1'), isTrue);
    expect(await repository.getQuestionLinks('Q-4'), hasLength(1));

    // Restore the question and corrupt another knowledge point's JSON shape.
    await db.update(
      'questions',
      {'knowledge_point_ids_json': '["KP-1","KP-2","KP-10"]'},
      where: 'id = ?',
      whereArgs: ['Q-1'],
    );
    await db.update(
      'knowledge_points',
      {'related_ids_json': '{"not":"a list"}'},
      where: 'id = ?',
      whereArgs: ['KP-2'],
    );
    before = await _snapshotAll(context);
    await expectLater(
      repository.deleteKnowledgePoint('KP-1'),
      throwsA(anything),
    );
    expect(await _snapshotAll(context), equals(before));
    expect(await repository.getKnowledgePoint('KP-1'), isNotNull);
    // KP-2 itself can no longer be decoded while its JSON is corrupt, so its
    // preserved raw value is checked directly.
    final kp2Rows = await db.query(
      'knowledge_points',
      where: 'id = ?',
      whereArgs: ['KP-2'],
    );
    expect(kp2Rows.single['related_ids_json'], '{"not":"a list"}');
    expect(await repository.isKnowledgePointKey('KP-1'), isTrue);
    expect(await repository.getQuestionLinks('Q-1'), hasLength(4));

    // A non-string element in the array is rejected as well.
    await db.update(
      'knowledge_points',
      {'related_ids_json': '["KP-1", 7]'},
      where: 'id = ?',
      whereArgs: ['KP-2'],
    );
    before = await _snapshotAll(context);
    await expectLater(
      repository.deleteKnowledgePoint('KP-1'),
      throwsA(anything),
    );
    expect(await _snapshotAll(context), equals(before));
  });

  test('批量删除知识点：去重、忽略不存在、清理互相引用与全部关联', () async {
    await _seedBatchKpFixture(context);
    final before = await _snapshotAll(context);
    expect(before['knowledge_points'], hasLength(8));
    expect(before['study_key_knowledge_points'], hasLength(4));

    final deleted = await repository.deleteKnowledgePoints([
      'KP-A',
      'KP-B',
      'KP-A',
      'KP-NOT-PRESENT',
      'KP-B',
      'KP-MISSING',
    ]);
    expect(deleted, 2);
    final after = await _snapshotAll(context);

    expect(after['knowledge_points'], hasLength(6));
    expect(after['knowledge_points']!.map((row) => row['id']).toSet(), {
      'KP-C',
      'KP-D',
      'KP-E',
      'KP-F',
      'KP-G',
      'KP-H',
    });
    final kpsBefore = _byId(before['knowledge_points']!, 'id');
    final kpsAfter = _byId(after['knowledge_points']!, 'id');
    const expectedPrerequisites = <String, List<String>>{
      'KP-C': ['KP-D'],
      'KP-D': ['KP-E'],
      'KP-E': ['KP-F'],
      'KP-F': ['KP-D'],
      'KP-G': [],
      'KP-H': [],
    };
    const expectedRelated = <String, List<String>>{
      'KP-C': [],
      'KP-D': ['KP-F'],
      'KP-E': ['KP-C', 'KP-G'],
      'KP-F': ['KP-E'],
      'KP-G': [],
      'KP-H': [],
    };
    for (final entry in kpsAfter.entries) {
      final original = Map<String, Object?>.of(kpsBefore[entry.key]!);
      final current = Map<String, Object?>.of(entry.value);
      expect(
        _decodeList(current.remove('prerequisite_ids_json')),
        expectedPrerequisites[entry.key],
        reason: '${entry.key} prerequisites',
      );
      expect(
        _decodeList(current.remove('related_ids_json')),
        expectedRelated[entry.key],
        reason: '${entry.key} related',
      );
      original.remove('prerequisite_ids_json');
      original.remove('related_ids_json');
      expect(current, equals(original), reason: entry.key);
    }

    // Questions lose both deleted ids in one pass, including rows that
    // declared them in different orders; other questions stay identical.
    final questionsBefore = _byId(before['questions']!, 'id');
    final questionsAfter = _byId(after['questions']!, 'id');
    const expectedQuestionKps = <String, List<String>>{
      'Q-A1': ['KP-C'],
      'Q-B1': ['KP-H'],
      'Q-C1': ['KP-C', 'KP-D'],
      'Q-OTHER': ['KP-C'],
      'Q-UNRELATED': [],
    };
    expect(questionsAfter.keys.toSet(), questionsBefore.keys.toSet());
    for (final entry in questionsAfter.entries) {
      final original = Map<String, Object?>.of(questionsBefore[entry.key]!);
      final current = Map<String, Object?>.of(entry.value);
      expect(
        _decodeList(current.remove('knowledge_point_ids_json')),
        expectedQuestionKps[entry.key],
        reason: '${entry.key} knowledge points',
      );
      original.remove('knowledge_point_ids_json');
      expect(current, equals(original), reason: entry.key);
    }

    // All link rows for KP-A/KP-B are removed; every other row is intact
    // (including manual and AI rows for surviving knowledge points).
    final removedKps = {'KP-A', 'KP-B'};
    expect(
      after['question_kp_links']!.where(
        (row) => removedKps.contains(row['knowledge_point_id']),
      ),
      isEmpty,
    );
    expect(after['question_kp_links'], hasLength(8));
    expect(
      after['question_kp_links'],
      equals(
        before['question_kp_links']!
            .where((row) => !removedKps.contains(row['knowledge_point_id']))
            .toList(),
      ),
    );

    // AI history, papers and assets are untouched.
    expect(after['ai_generations'], equals(before['ai_generations']));
    expect(after['ai_generations'], hasLength(3));
    final aiQa1 = after['ai_generations']!.firstWhere(
      (row) => row['id'] == 'AI-Q-A1',
    );
    expect((aiQa1['suggested_links_json']! as String), contains('"KP-A"'));
    expect((aiQa1['suggested_links_json']! as String), contains('"KP-B"'));
    expect(after['question_papers'], equals(before['question_papers']));
    expect(after['study_assets'], equals(before['study_assets']));

    // Note links: only the two deleted knowledge points are removed.
    expect(
      after['study_note_links'],
      equals(
        before['study_note_links']!
            .where(
              (row) =>
                  !(row['item_type'] == 'knowledge_point' &&
                      removedKps.contains(row['item_id'])),
            )
            .toList(),
      ),
    );
    expect(_noteKeys(after['study_note_links']!), {
      '/note-batch|knowledge_point|KP-C',
      '/note-batch|question|Q-A1',
      '/note-batch|question|Q-OTHER',
      '/note-batch-2|question|Q-B1',
    });

    // The marks of the deleted ids (including the explicitly listed missing
    // id `KP-MISSING`) are gone; KP-C keeps its original timestamp.
    expect(await repository.getKeyKnowledgePointIds(), {'KP-C'});
    final keyRows = _byId(
      after['study_key_knowledge_points']!,
      'knowledge_point_id',
    );
    expect(keyRows.keys.toSet(), {'KP-C'});
    expect(keyRows['KP-C']!['created_at'], '2025-03-12T00:00:00.000Z');

    // A batch containing only missing ids is a no-op and returns 0.
    final stable = await _snapshotAll(context);
    expect(
      await repository.deleteKnowledgePoints(['KP-NOPE', 'KP-ALSO-NOPE']),
      0,
    );
    expect(await repository.deleteKnowledgePoints(const <String>[]), 0);
    expect(await _snapshotAll(context), equals(stable));

    // An empty id rejects the whole batch before any write.
    await expectLater(
      repository.deleteKnowledgePoints(['KP-C', '']),
      _throwsEmptyId,
    );
    expect(await _snapshotAll(context), equals(stable));
    expect(await repository.getKnowledgePoint('KP-C'), isNotNull);
  });

  test('删除知识点：批量删除中途失败时全部回滚', () async {
    await _seedBatchKpFixture(context);
    final db = context.data.database.database;
    await db.execute(
      'CREATE TRIGGER test_fail_kp_delete '
      'BEFORE DELETE ON knowledge_points '
      "WHEN OLD.id = 'KP-B' "
      'BEGIN SELECT RAISE(ABORT, '
      "'injected knowledge point delete failure'); END",
    );
    final before = await _snapshotAll(context);

    await expectLater(
      repository.deleteKnowledgePoints(['KP-A', 'KP-B']),
      throwsA(anything),
    );

    // KP-A's row, links, key mark, note links, and all reference rewrites
    // (including those for KP-A itself) are rolled back with KP-B's failure.
    final after = await _snapshotAll(context);
    expect(after, equals(before));
    expect(await repository.getKnowledgePoint('KP-A'), isNotNull);
    expect(await repository.getKnowledgePoint('KP-B'), isNotNull);
    expect(await repository.isKnowledgePointKey('KP-A'), isTrue);
    expect(await repository.getQuestionLinks('Q-B1'), hasLength(3));
    expect(
      (await repository.getLinksForItem(
        StudyNoteItemType.knowledgePoint,
        'KP-A',
      )),
      hasLength(2),
    );
    expect((await repository.getQuestion('Q-B1'))!.knowledgePointIds, [
      'KP-B',
      'KP-A',
      'KP-H',
    ]);
    expect((await repository.getKnowledgePoint('KP-C'))!.relatedIds, ['KP-B']);
  });

  test('批量删除知识点：超过单批绑定上限的 id 列表仍全部清理', () async {
    final ids = [
      for (var i = 0; i < 450; i++) 'KP-BULK-${i.toString().padLeft(3, '0')}',
    ];
    for (final id in ids.take(3)) {
      await _insertKp(context, id);
    }
    for (final id in ids) {
      await repository.setKnowledgePointKey(
        id,
        true,
        now: DateTime.utc(2025, 3, 10),
      );
    }
    expect(await repository.getKeyKnowledgePointIds(), ids.toSet());

    expect(await repository.deleteKnowledgePoints(ids), 3);
    expect(await repository.countKnowledgePoints(), 0);
    // Every key mark (including those for the 447 missing ids) was cleaned
    // across multiple internally chunked DELETE statements.
    expect(await repository.getKeyKnowledgePointIds(), isEmpty);
  });

  test('删除单个题目：清理链接、AI 记录与笔记关联，保留试卷和无关数据', () async {
    await _seedQuestionDeleteFixture(context);
    final before = await _snapshotAll(context);
    expect(before['questions'], hasLength(5));
    expect(before['question_kp_links'], hasLength(12));
    expect(before['ai_generations'], hasLength(5));
    expect(before['study_note_links'], hasLength(7));

    expect(await repository.deleteQuestion('Q-1'), 1);
    final after = await _snapshotAll(context);

    // Only Q-1's question row is removed; all other question rows are
    // byte-for-byte unchanged.
    expect(after['questions'], hasLength(4));
    expect(after['questions']!.map((row) => row['id']), isNot(contains('Q-1')));
    final questionsBefore = _byId(before['questions']!, 'id');
    final questionsAfter = _byId(after['questions']!, 'id');
    expect(
      questionsAfter.keys.toSet(),
      questionsBefore.keys.toSet().difference({'Q-1'}),
    );
    for (final entry in questionsAfter.entries) {
      expect(
        entry.value,
        equals(questionsBefore[entry.key]),
        reason: entry.key,
      );
    }
    expect(await repository.getQuestion('Q-1', includePersonal: true), isNull);

    // Every link row of Q-1 (all sources and statuses) is gone, as are both
    // of its AI generations; other link/AI rows are untouched.
    expect(after['question_kp_links'], hasLength(6));
    expect(
      after['question_kp_links']!.where((row) => row['question_id'] == 'Q-1'),
      isEmpty,
    );
    expect(
      after['question_kp_links'],
      equals(
        before['question_kp_links']!
            .where((row) => row['question_id'] != 'Q-1')
            .toList(),
      ),
    );
    expect(after['ai_generations']!.map((row) => row['id']).toSet(), {
      'AI-Q-2',
      'AI-Q-OTHER',
      'AI-Q-ONLY',
    });
    expect(
      after['ai_generations'],
      equals(
        before['ai_generations']!
            .where((row) => row['question_id'] != 'Q-1')
            .toList(),
      ),
    );
    expect(await repository.getQuestionLinks('Q-1'), isEmpty);
    expect(await repository.getAiGenerations('Q-1'), isEmpty);
    // The other questions keep their links, including personal rows.
    expect(
      (await repository.getQuestionLinks('Q-2'))
          .map(
            (link) =>
                '${link.knowledgePointId}:${link.source.wireName}:'
                '${link.status.wireName}',
          )
          .toSet(),
      {'KP-1:imported:confirmed', 'KP-2:manual:confirmed'},
    );
    expect(await repository.getQuestionLinks('Q-3'), hasLength(1));
    expect(await repository.getQuestionLinks('Q-OTHER'), hasLength(2));
    expect(await repository.getQuestionLinks('Q-ONLY'), hasLength(1));

    // Papers are kept, including P-Q2 which still has its only question.
    expect(after['question_papers'], equals(before['question_papers']));
    expect(after['question_papers'], hasLength(2));
    expect(await repository.getPaper('P-Q1'), isNotNull);
    expect((await repository.getQuestion('Q-ONLY'))!.paperId, 'P-Q2');

    // Knowledge points, assets and key marks are unaffected by a question
    // delete.
    expect(after['knowledge_points'], equals(before['knowledge_points']));
    expect(after['study_assets'], equals(before['study_assets']));
    expect(
      after['study_key_knowledge_points'],
      equals(before['study_key_knowledge_points']),
    );
    expect(await repository.getKeyKnowledgePointIds(), {'KP-1', 'KP-2'});

    // Note links for question/Q-1 are removed; knowledge point links and
    // other questions' links are kept.
    expect(after['study_note_links'], hasLength(5));
    expect(
      after['study_note_links'],
      equals(
        before['study_note_links']!
            .where(
              (row) =>
                  !(row['item_type'] == 'question' && row['item_id'] == 'Q-1'),
            )
            .toList(),
      ),
    );
    expect(_noteKeys(after['study_note_links']!), {
      '/note-kp-only|knowledge_point|KP-1',
      '/note-other|question|Q-ONLY',
      '/note-other|question|Q-OTHER',
      '/note-q|knowledge_point|KP-1',
      '/note-q|question|Q-2',
    });
    expect(
      await repository.getLinksForItem(StudyNoteItemType.question, 'Q-1'),
      isEmpty,
    );

    // Missing ids are no-ops; an empty id throws before writing; an empty
    // iterable is a no-op.
    final stable = await _snapshotAll(context);
    expect(await repository.deleteQuestion('Q-1'), 0);
    expect(await repository.deleteQuestion('Q-NOT-PRESENT'), 0);
    expect(await _snapshotAll(context), equals(stable));
    await expectLater(repository.deleteQuestion(''), _throwsEmptyId);
    await expectLater(repository.deleteQuestions(['Q-2', '']), _throwsEmptyId);
    expect(await repository.getQuestion('Q-2'), isNotNull);
    expect(await _snapshotAll(context), equals(stable));
    expect(await repository.deleteQuestions(const <String>[]), 0);
  });

  test('删除题目：即使连接未启用外键也显式清理关联行', () async {
    await _seedQuestionDeleteFixture(context);
    final db = context.data.database.database;
    await db.execute('PRAGMA foreign_keys = OFF');
    try {
      expect(
        (await db.rawQuery('PRAGMA foreign_keys')).first['foreign_keys'],
        0,
      );
      final before = await _snapshotAll(context);

      expect(await repository.deleteQuestion('Q-1'), 1);

      final after = await _snapshotAll(context);
      expect(
        after['questions']!.map((row) => row['id']),
        isNot(contains('Q-1')),
      );
      expect(
        after['question_kp_links']!.where((row) => row['question_id'] == 'Q-1'),
        isEmpty,
      );
      expect(
        after['ai_generations']!.where((row) => row['question_id'] == 'Q-1'),
        isEmpty,
      );
      expect(
        after['study_note_links']!.where(
          (row) => row['item_type'] == 'question' && row['item_id'] == 'Q-1',
        ),
        isEmpty,
      );
      // No orphaned link, AI row, or note link remains for the deleted
      // question, and the unrelated data equals the pre-delete snapshot.
      expect(after['question_kp_links'], hasLength(6));
      expect(after['ai_generations'], hasLength(3));
      expect(after['study_note_links'], hasLength(5));
      expect(after['questions'], hasLength(4));
      expect(after['question_papers'], equals(before['question_papers']));
      expect(after['knowledge_points'], equals(before['knowledge_points']));
      expect(
        after['study_key_knowledge_points'],
        equals(before['study_key_knowledge_points']),
      );
    } finally {
      await db.execute('PRAGMA foreign_keys = ON');
    }
    expect((await db.rawQuery('PRAGMA foreign_keys')).first['foreign_keys'], 1);
  });

  test('批量删除题目：去重、忽略不存在，删空所属试卷仍保留试卷', () async {
    await _seedQuestionDeleteFixture(context);
    final before = await _snapshotAll(context);
    expect(before['questions'], hasLength(5));

    final firstDeleted = await repository.deleteQuestions([
      'Q-1',
      'Q-2',
      'Q-1',
      'Q-NOT-PRESENT',
      'Q-2',
    ]);
    expect(firstDeleted, 2);
    var after = await _snapshotAll(context);
    expect(after['questions']!.map((row) => row['id']).toSet(), {
      'Q-3',
      'Q-OTHER',
      'Q-ONLY',
    });
    expect(
      after['question_kp_links']!.where(
        (row) => row['question_id'] == 'Q-1' || row['question_id'] == 'Q-2',
      ),
      isEmpty,
    );
    expect(
      after['question_kp_links'],
      equals(
        before['question_kp_links']!
            .where(
              (row) =>
                  row['question_id'] != 'Q-1' && row['question_id'] != 'Q-2',
            )
            .toList(),
      ),
    );
    expect(after['ai_generations']!.map((row) => row['id']).toSet(), {
      'AI-Q-OTHER',
      'AI-Q-ONLY',
    });
    expect(
      after['ai_generations'],
      equals(
        before['ai_generations']!
            .where(
              (row) =>
                  row['question_id'] != 'Q-1' && row['question_id'] != 'Q-2',
            )
            .toList(),
      ),
    );
    expect(_noteKeys(after['study_note_links']!), {
      '/note-kp-only|knowledge_point|KP-1',
      '/note-other|question|Q-ONLY',
      '/note-other|question|Q-OTHER',
      '/note-q|knowledge_point|KP-1',
    });
    expect(after['question_papers'], equals(before['question_papers']));
    expect(after['knowledge_points'], equals(before['knowledge_points']));
    expect(after['study_assets'], equals(before['study_assets']));
    expect(
      after['study_key_knowledge_points'],
      equals(before['study_key_knowledge_points']),
    );
    // P-Q1 is kept because Q-3 and Q-OTHER remain.
    expect(await repository.getPaper('P-Q1'), isNotNull);

    // Delete every remaining question, including P-Q2's only question.
    final secondDeleted = await repository.deleteQuestions([
      'Q-3',
      'Q-OTHER',
      'Q-ONLY',
      'Q-3',
      'Q-NOPE',
    ]);
    expect(secondDeleted, 3);
    after = await _snapshotAll(context);

    expect(after['questions'], isEmpty);
    expect(await repository.countQuestions(), 0);
    expect(after['question_kp_links'], isEmpty);
    expect(after['ai_generations'], isEmpty);
    // Both papers remain even though P-Q2 now has zero questions.
    expect(after['question_papers'], equals(before['question_papers']));
    expect(after['question_papers'], hasLength(2));
    expect((await repository.getAllPapers()).map((paper) => paper.id), [
      'P-Q1',
      'P-Q2',
    ]);
    expect((await repository.getPaper('P-Q2'))!.title, '试卷 P-Q2');
    expect(await repository.listQuestions(paperId: 'P-Q2'), isEmpty);

    // Only note links that point at knowledge points remain.
    expect(_noteKeys(after['study_note_links']!), {
      '/note-kp-only|knowledge_point|KP-1',
      '/note-q|knowledge_point|KP-1',
    });
    // Knowledge points, assets and key marks are still untouched.
    expect(after['knowledge_points'], equals(before['knowledge_points']));
    expect(after['study_assets'], equals(before['study_assets']));
    expect(
      after['study_key_knowledge_points'],
      equals(before['study_key_knowledge_points']),
    );

    // Deleting the same ids again, or ids that never existed, is a no-op.
    final stable = await _snapshotAll(context);
    expect(await repository.deleteQuestions(['Q-1', 'Q-3', 'Q-ONLY']), 0);
    expect(await repository.deleteQuestions(['Q-NOPE', 'Q-ALSO-NOPE']), 0);
    expect(await repository.deleteQuestions(const <String>[]), 0);
    expect(await _snapshotAll(context), equals(stable));

    // An empty id rejects the whole batch before any write.
    await expectLater(
      repository.deleteQuestions(['Q-NOPE', '']),
      _throwsEmptyId,
    );
    expect(await _snapshotAll(context), equals(stable));
  });

  test('删除题目：批量删除中途失败时全部回滚', () async {
    await _seedQuestionDeleteFixture(context);
    final db = context.data.database.database;
    await db.execute(
      'CREATE TRIGGER test_fail_question_delete '
      'BEFORE DELETE ON questions '
      "WHEN OLD.id = 'Q-2' "
      'BEGIN SELECT RAISE(ABORT, '
      "'injected question delete failure'); END",
    );
    final before = await _snapshotAll(context);

    await expectLater(
      repository.deleteQuestions(['Q-1', 'Q-2']),
      throwsA(anything),
    );

    // Q-1's deleted question row, links, AI generations and note links were
    // all restored when deleting Q-2 failed.
    final after = await _snapshotAll(context);
    expect(after, equals(before));
    expect(
      await repository.getQuestion('Q-1', includePersonal: true),
      isNotNull,
    );
    expect(await repository.getQuestionLinks('Q-1'), hasLength(6));
    expect(await repository.getAiGenerations('Q-1'), hasLength(2));
    expect(
      await repository.getLinksForItem(StudyNoteItemType.question, 'Q-1'),
      hasLength(2),
    );
    expect(await repository.getQuestionLinks('Q-2'), hasLength(2));
    expect(await repository.getAiGenerations('Q-2'), hasLength(1));
  });
}
