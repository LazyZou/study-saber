import 'dart:convert';
import 'dart:typed_data';

import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

const String _kp1 = 'MATH-G7-UP-0103';
const String _kp2 = 'MATH-G7-UP-0201';
const String _q1 = 'Q-2025-G7-MATH-MID-001';
const String _q2 = 'Q-2025-G7-MATH-MID-002';

const String _e1 = 'KP-EXTRA-1';
const String _e2 = 'KP-EXTRA-2';
const String _e3 = 'KP-EXTRA-3';
const String _e4 = 'KP-EXTRA-4';
const String _e5 = 'KP-EXTRA-5';

const List<String> _extraKpIds = [_e1, _e2, _e3, _e4, _e5];

Uint8List _jsonBytes(Object? json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

/// The sample knowledge base plus a few extra knowledge points so that link
/// cleanup/preservation rules can be tested on a single question.
Map<String, dynamic> _extendedKnowledgeBase() {
  final json = jsonDecode(
    readStudyFixture(validKnowledgeBasePath),
  ) as Map<String, dynamic>;
  final points = (json['knowledge_points'] as List)
      .cast<Map<String, dynamic>>();
  final template = points.first;
  for (final id in _extraKpIds) {
    points.add({
      ...template,
      'id': id,
      'title': '扩展知识点 $id',
      'summary': '用于关联测试。',
      'content': '扩展知识点内容。',
      'prerequisite_ids': <String>[],
      'related_ids': <String>[],
      'asset_ids': <String>[],
    });
  }
  return json;
}

Future<StudyTestContext> _openWithSamples({
  bool extendedKnowledgeBase = false,
}) async {
  final context = await openStudyTestContext();
  final kbBytes = extendedKnowledgeBase
      ? _jsonBytes(_extendedKnowledgeBase())
      : readStudyFixtureBytes(validKnowledgeBasePath);
  final kb = await context.formats.importBytes(kbBytes);
  expect(kb.preview.canImport, isTrue, reason: '${kb.preview.errors}');
  final qb = await context.formats.importBytes(
    readStudyFixtureBytes(validQuestionBankPath),
  );
  expect(qb.preview.canImport, isTrue, reason: '${qb.preview.errors}');
  return context;
}

Future<Map<String, Object?>?> _linkRow(
  StudyTestContext context,
  String questionId,
  String knowledgePointId,
) async {
  final rows = await context.data.database.database.query(
    'question_kp_links',
    where: 'question_id = ? AND knowledge_point_id = ?',
    whereArgs: [questionId, knowledgePointId],
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first;
}

Future<List<Map<String, Object?>>> _linkRows(
  StudyTestContext context,
  String questionId,
) {
  return context.data.database.database.query(
    'question_kp_links',
    where: 'question_id = ?',
    whereArgs: [questionId],
    orderBy: 'knowledge_point_id',
  );
}

Future<Map<String, Object?>?> _generationRow(
  StudyTestContext context,
  String generationId,
) async {
  final rows = await context.data.database.database.query(
    'ai_generations',
    where: 'id = ?',
    whereArgs: [generationId],
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first;
}

Future<List<Map<String, Object?>>> _generationRows(
  StudyTestContext context,
  String questionId,
) {
  return context.data.database.database.query(
    'ai_generations',
    where: 'question_id = ?',
    whereArgs: [questionId],
    orderBy: 'id',
  );
}

String _iso(DateTime value) => value.toUtc().toIso8601String();

AiSuggestedLink _suggestion(
  String knowledgePointId, {
  String reason = '建议理由',
  num confidence = 0.8,
}) {
  return AiSuggestedLink(
    knowledgePointId: knowledgePointId,
    reason: reason,
    confidence: confidence,
  );
}

AiGeneration _generation(
  String id, {
  bool adopted = true,
  bool insufficientBasis = false,
  List<AiSuggestedLink> suggestedLinks = const [],
  String? rawResponse,
}) {
  return AiGeneration(
    id: id,
    model: 'test-model-$id',
    promptVersion: 'v-test',
    generatedAt: '2025-04-01T08:00:00Z',
    rawResponse: rawResponse ?? '{"id":"$id","answer":"B"}',
    answer: 'B',
    explanationMarkdown: '解析 `$id`\n第二行',
    suggestedLinks: suggestedLinks,
    insufficientBasis: insufficientBasis,
    adopted: adopted,
  );
}

void main() {
  test('addManualLink 新增 manual confirmed 链接并写入 reason 与 UTC 时间', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final now = DateTime(2025, 5, 1, 20, 30, 15);

    await repo.addManualLink(_q2, _kp2, reason: '老师补充', now: now);

    final row = (await _linkRow(context, _q2, _kp2))!;
    expect(row['source'], 'manual');
    expect(row['status'], 'confirmed');
    expect(row['reason'], '老师补充');
    expect(row['confidence'], isNull);
    expect(row['created_at'], _iso(now));
    expect(row['updated_at'], _iso(now));
    expect(_iso(now), endsWith('Z'));

    final effective = await repo.getEffectiveLinks(_q2);
    expect(effective.map((link) => link.knowledgePointId).toList(), [
      _kp1,
      _kp2,
    ]);
    final manual = effective.firstWhere(
      (link) => link.knowledgePointId == _kp2,
    );
    expect(manual.source, StudyLinkSource.manual);
    expect(manual.status, StudyLinkStatus.confirmed);
    expect(manual.reason, '老师补充');
    expect(manual.confidence, isNull);
  });

  test('addManualLink 省略 now 时写入当前 UTC 时间且 reason 可为 null', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final before = DateTime.now().toUtc();

    await repo.addManualLink(_q2, _kp2);

    final after = DateTime.now().toUtc();
    final row = (await _linkRow(context, _q2, _kp2))!;
    expect(row['source'], 'manual');
    expect(row['status'], 'confirmed');
    expect(row['reason'], isNull);
    expect(row['confidence'], isNull);
    final createdAt = row['created_at']! as String;
    final updatedAt = row['updated_at']! as String;
    expect(createdAt, endsWith('Z'));
    expect(updatedAt, createdAt);
    final created = DateTime.parse(createdAt);
    expect(created.isUtc, isTrue);
    expect(
      created.isBefore(before.subtract(const Duration(seconds: 2))),
      isFalse,
    );
    expect(created.isAfter(after.add(const Duration(seconds: 2))), isFalse);
  });

  test(
    'addManualLink 将已有 AI suggested 升级为 manual confirmed 并清空 confidence',
    () async {
      final context = await _openWithSamples();
      addTearDown(context.dispose);
      final repo = context.data.repository;
      final t0 = DateTime.utc(2025, 4, 1, 9);
      await repo.saveAdoptedAiGeneration(
        _q2,
        _generation(
          'GEN-UPGRADE',
          suggestedLinks: [_suggestion(_kp2, reason: 'AI 建议', confidence: 0.7)],
        ),
        now: t0,
      );
      final before = (await _linkRow(context, _q2, _kp2))!;
      expect(before['source'], 'ai');
      expect(before['status'], 'suggested');
      expect(before['reason'], 'AI 建议');
      expect(before['confidence'], 0.7);

      final t1 = DateTime.utc(2025, 4, 2, 10);
      await repo.addManualLink(_q2, _kp2, reason: '人工确认', now: t1);
      final after = (await _linkRow(context, _q2, _kp2))!;
      expect(after['source'], 'manual');
      expect(after['status'], 'confirmed');
      expect(after['reason'], '人工确认');
      expect(after['confidence'], isNull);
      expect(after['created_at'], before['created_at']);
      expect(after['updated_at'], _iso(t1));

      // 再次人工更新：reason 允许改为 null，created_at 保持不变。
      final t2 = DateTime.utc(2025, 4, 3, 11);
      await repo.addManualLink(_q2, _kp2, now: t2);
      final again = (await _linkRow(context, _q2, _kp2))!;
      expect(again['source'], 'manual');
      expect(again['status'], 'confirmed');
      expect(again['reason'], isNull);
      expect(again['confidence'], isNull);
      expect(again['created_at'], before['created_at']);
      expect(again['updated_at'], _iso(t2));
      expect(await repo.countLinks(), 4);
    },
  );

  test('addManualLink 不降级 imported confirmed 行', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final before = (await _linkRow(context, _q1, _kp2))!;
    expect(before['source'], 'imported');
    expect(before['status'], 'confirmed');
    final later = DateTime.utc(2026, 1, 1, 8);

    await repo.addManualLink(_q1, _kp2, reason: '不应写入', now: later);

    final after = (await _linkRow(context, _q1, _kp2))!;
    expect(after, before);
    expect(after['source'], 'imported');
    expect(after['status'], 'confirmed');
    expect(after['reason'], isNull);
    expect(after['confidence'], isNull);
    expect(after['updated_at'], before['updated_at']);

    // 题目声明的导入行（来自 knowledge_point_ids）同样不可降级。
    await repo.addManualLink(_q2, _kp1, now: later);
    final second = (await _linkRow(context, _q2, _kp1))!;
    expect(second['source'], 'imported');
    expect(second['status'], 'confirmed');
    expect(second['reason'], isNull);
    expect(await repo.countLinks(), 3);
  });

  test('addManualLink 校验题目与知识点存在并抛出中文 StateError', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final linksBefore = await repo.countLinks();

    await expectLater(
      repo.addManualLink('Q-MISSING', _kp2),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          '题目不存在：Q-MISSING',
        ),
      ),
    );
    await expectLater(
      repo.addManualLink(_q2, 'KP-MISSING'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          '知识点不存在：KP-MISSING',
        ),
      ),
    );
    // 题目校验优先于知识点校验。
    await expectLater(
      repo.addManualLink('Q-MISSING', 'KP-MISSING'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          '题目不存在：Q-MISSING',
        ),
      ),
    );
    expect(await repo.countLinks(), linksBefore);
    expect(await _linkRow(context, _q2, 'KP-MISSING'), isNull);
  });

  test('removePersonalLink 可删除 manual 与任意状态的 AI 行', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final now = DateTime.utc(2025, 6, 1, 12);

    // 基线中的 manual 行。
    expect((await _linkRow(context, _q1, _kp1))!['source'], 'manual');
    expect(await repo.removePersonalLink(_q1, _kp1), isTrue);
    expect(await _linkRow(context, _q1, _kp1), isNull);

    // AI suggested。
    await repo.saveAdoptedAiGeneration(
      _q2,
      _generation('GEN-REMOVE-1', suggestedLinks: [_suggestion(_kp2)]),
      now: now,
    );
    expect((await _linkRow(context, _q2, _kp2))!['status'], 'suggested');
    expect(await repo.removePersonalLink(_q2, _kp2), isTrue);
    expect(await _linkRow(context, _q2, _kp2), isNull);

    // AI ignored。
    await repo.saveAdoptedAiGeneration(
      _q2,
      _generation('GEN-REMOVE-2', suggestedLinks: [_suggestion(_kp2)]),
      now: now,
    );
    expect(
      await repo.updateAiLinkStatus(
        _q2,
        _kp2,
        StudyLinkStatus.ignored,
        now: now,
      ),
      isTrue,
    );
    expect((await _linkRow(context, _q2, _kp2))!['status'], 'ignored');
    expect(await repo.removePersonalLink(_q2, _kp2), isTrue);
    expect(await _linkRow(context, _q2, _kp2), isNull);

    // AI confirmed。
    await repo.saveAdoptedAiGeneration(
      _q2,
      _generation('GEN-REMOVE-3', suggestedLinks: [_suggestion(_kp2)]),
      now: now,
    );
    expect(
      await repo.updateAiLinkStatus(
        _q2,
        _kp2,
        StudyLinkStatus.confirmed,
        now: now,
      ),
      isTrue,
    );
    expect((await _linkRow(context, _q2, _kp2))!['status'], 'confirmed');
    expect(await repo.removePersonalLink(_q2, _kp2), isTrue);
    expect(await _linkRow(context, _q2, _kp2), isNull);
  });

  test('removePersonalLink 绝不删除 imported 行，不存在时返回 false', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final importedBefore = (await _linkRow(context, _q1, _kp2))!;

    expect(await repo.removePersonalLink(_q1, _kp2), isFalse);
    expect(await _linkRow(context, _q1, _kp2), importedBefore);
    expect((await _linkRow(context, _q1, _kp2))!['source'], 'imported');
    expect((await _linkRow(context, _q1, _kp2))!['status'], 'confirmed');

    expect(await repo.removePersonalLink(_q2, _kp1), isFalse);
    expect((await _linkRow(context, _q2, _kp1))!['source'], 'imported');

    expect(await repo.removePersonalLink(_q2, _kp2), isFalse);
    expect(await repo.removePersonalLink('Q-MISSING', _kp1), isFalse);
    expect(await repo.countLinks(), 3);
  });

  test('updateAiLinkStatus 支持 AI 行 suggested/confirmed/ignored 反复切换', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final created = DateTime.utc(2025, 7, 1, 8);
    await repo.saveAdoptedAiGeneration(
      _q2,
      _generation(
        'GEN-STATUS',
        suggestedLinks: [_suggestion(_kp2, reason: '保持原因', confidence: 0.65)],
      ),
      now: created,
    );
    final initial = (await _linkRow(context, _q2, _kp2))!;
    expect(initial['source'], 'ai');
    expect(initial['status'], 'suggested');
    expect(initial['reason'], '保持原因');
    expect(initial['confidence'], 0.65);
    expect(initial['created_at'], _iso(created));

    final t1 = DateTime.utc(2025, 7, 2, 8);
    expect(
      await repo.updateAiLinkStatus(
        _q2,
        _kp2,
        StudyLinkStatus.confirmed,
        now: t1,
      ),
      isTrue,
    );
    final confirmed = (await _linkRow(context, _q2, _kp2))!;
    expect(confirmed['status'], 'confirmed');
    expect(confirmed['source'], 'ai');
    expect(confirmed['reason'], '保持原因');
    expect(confirmed['confidence'], 0.65);
    expect(confirmed['created_at'], initial['created_at']);
    expect(confirmed['updated_at'], _iso(t1));

    final t2 = DateTime.utc(2025, 7, 3, 8);
    expect(
      await repo.updateAiLinkStatus(
        _q2,
        _kp2,
        StudyLinkStatus.ignored,
        now: t2,
      ),
      isTrue,
    );
    final ignored = (await _linkRow(context, _q2, _kp2))!;
    expect(ignored['status'], 'ignored');
    expect(ignored['source'], 'ai');
    expect(ignored['reason'], '保持原因');
    expect(ignored['confidence'], 0.65);
    expect(ignored['created_at'], initial['created_at']);
    expect(ignored['updated_at'], _iso(t2));

    final t3 = DateTime.utc(2025, 7, 4, 8);
    expect(
      await repo.updateAiLinkStatus(
        _q2,
        _kp2,
        StudyLinkStatus.suggested,
        now: t3,
      ),
      isTrue,
    );
    final suggested = (await _linkRow(context, _q2, _kp2))!;
    expect(suggested['status'], 'suggested');
    expect(suggested['source'], 'ai');
    expect(suggested['reason'], '保持原因');
    expect(suggested['confidence'], 0.65);
    expect(suggested['created_at'], initial['created_at']);
    expect(suggested['updated_at'], _iso(t3));

    // 省略 now 时写入当前 UTC 时间。
    final beforeDefault = DateTime.now().toUtc();
    expect(
      await repo.updateAiLinkStatus(_q2, _kp2, StudyLinkStatus.confirmed),
      isTrue,
    );
    final afterDefault = DateTime.now().toUtc();
    final defaulted = (await _linkRow(context, _q2, _kp2))!;
    final stamp = DateTime.parse(defaulted['updated_at']! as String);
    expect(defaulted['updated_at'] as String, endsWith('Z'));
    expect(stamp.isUtc, isTrue);
    expect(
      stamp.isBefore(beforeDefault.subtract(const Duration(seconds: 2))),
      isFalse,
    );
    expect(
      stamp.isAfter(afterDefault.add(const Duration(seconds: 2))),
      isFalse,
    );
  });

  test('updateAiLinkStatus 不改动 manual/imported 行并返回 false', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final later = DateTime.utc(2026, 1, 1, 8);
    final manualBefore = (await _linkRow(context, _q1, _kp1))!;
    final importedBefore = (await _linkRow(context, _q1, _kp2))!;

    expect(
      await repo.updateAiLinkStatus(
        _q1,
        _kp1,
        StudyLinkStatus.ignored,
        now: later,
      ),
      isFalse,
    );
    expect(await _linkRow(context, _q1, _kp1), manualBefore);
    expect((await _linkRow(context, _q1, _kp1))!['source'], 'manual');
    expect((await _linkRow(context, _q1, _kp1))!['status'], 'confirmed');

    expect(
      await repo.updateAiLinkStatus(
        _q1,
        _kp2,
        StudyLinkStatus.suggested,
        now: later,
      ),
      isFalse,
    );
    expect(await _linkRow(context, _q1, _kp2), importedBefore);
    expect((await _linkRow(context, _q1, _kp2))!['source'], 'imported');
    expect((await _linkRow(context, _q1, _kp2))!['status'], 'confirmed');

    expect(
      await repo.updateAiLinkStatus(
        _q2,
        _kp2,
        StudyLinkStatus.confirmed,
        now: later,
      ),
      isFalse,
    );
    expect(await _linkRow(context, _q2, _kp2), isNull);
  });

  test('saveAdoptedAiGeneration 首条生效，第二条取代旧 adopted 并返回最新记录', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    expect(await repo.getAdoptedAiGeneration(_q2), isNull);

    final first = _generation(
      'GEN-Q2-1',
      suggestedLinks: [_suggestion(_kp2, reason: '第一条', confidence: 0.5)],
    );
    final t1 = DateTime.utc(2025, 8, 1, 9);
    await repo.saveAdoptedAiGeneration(_q2, first, now: t1);
    final firstRaw = (await _generationRow(context, 'GEN-Q2-1'))!;
    expect(firstRaw['adopted'], 1);
    expect(firstRaw['created_at'], _iso(t1));
    final loadedFirst = await repo.getAdoptedAiGeneration(_q2);
    expect(loadedFirst, isNotNull);
    expect(loadedFirst!.id, 'GEN-Q2-1');
    expect(loadedFirst.adopted, isTrue);
    expect(loadedFirst.toJson(), first.toJson());

    final second = _generation(
      'GEN-Q2-2',
      suggestedLinks: [
        _suggestion(_kp2, reason: '第二条', confidence: 0.9),
        _suggestion(_kp2, reason: '重复项', confidence: 0.1),
      ],
    );
    final t2 = DateTime.utc(2025, 8, 2, 9);
    await repo.saveAdoptedAiGeneration(_q2, second, now: t2);

    expect((await _generationRow(context, 'GEN-Q2-1'))!['adopted'], 0);
    expect((await _generationRow(context, 'GEN-Q2-2'))!['adopted'], 1);
    expect(
      (await _generationRow(context, 'GEN-Q2-2'))!['created_at'],
      _iso(t2),
    );
    final adopted = await repo.getAdoptedAiGeneration(_q2);
    expect(adopted, isNotNull);
    expect(adopted!.id, 'GEN-Q2-2');
    expect(adopted.adopted, isTrue);
    expect(adopted.toJson(), second.toJson());
    final all = await repo.getAiGenerations(_q2);
    expect(all.map((generation) => generation.id).toList(), [
      'GEN-Q2-1',
      'GEN-Q2-2',
    ]);
    expect(
      all.where((generation) => generation.adopted).map((g) => g.id).toList(),
      ['GEN-Q2-2'],
    );
    expect(await repo.countAiGenerations(), 3);

    // 旧 AI suggested 被清理；新建议按知识点去重，只落一条。
    final aiLinks = (await repo.getQuestionLinks(_q2))
        .where((link) => link.source == StudyLinkSource.ai)
        .toList();
    expect(aiLinks, hasLength(1));
    expect(aiLinks.single.knowledgePointId, _kp2);
    expect(aiLinks.single.status, StudyLinkStatus.suggested);
    expect(aiLinks.single.reason, '第二条');
    expect(aiLinks.single.confidence, 0.9);
    expect(await repo.countLinks(), 4);
    final aiRow = (await _linkRow(context, _q2, _kp2))!;
    expect(aiRow['created_at'], _iso(t2));
    expect(aiRow['updated_at'], _iso(t2));
  });

  test(
    'saveAdoptedAiGeneration 正确往返 raw_response、suggested_links_json 等字段',
    () async {
      final context = await _openWithSamples();
      addTearDown(context.dispose);
      final repo = context.data.repository;
      final generation = AiGeneration(
        id: 'GEN-ROUNDTRIP',
        model: 'deepseek-test',
        promptVersion: '2025-01',
        generatedAt: '2025-09-01T08:15:30.123Z',
        rawResponse: '{"answer":"B","note":"原始响应含 \\"引号\\" 与换行\\n第二行"}',
        answer: 'B',
        explanationMarkdown: '## 解析\n\n**加粗** 与 `代码`。',
        suggestedLinks: const [
          AiSuggestedLink(
            knowledgePointId: _kp2,
            reason: '有理数加法',
            confidence: 0.95,
          ),
          AiSuggestedLink(
            knowledgePointId: _kp1,
            reason: '有理数分类',
            confidence: 0.5,
          ),
        ],
        insufficientBasis: true,
        adopted: true,
      );
      final now = DateTime.utc(2025, 9, 2, 10, 20, 30, 456);
      await repo.saveAdoptedAiGeneration(_q2, generation, now: now);

      final expectedJson = generation.toJson();
      final raw = (await _generationRow(context, generation.id))!;
      expect(raw['question_id'], _q2);
      expect(raw['model'], generation.model);
      expect(raw['prompt_version'], generation.promptVersion);
      expect(raw['generated_at'], generation.generatedAt);
      expect(raw['raw_response'], generation.rawResponse);
      expect(raw['answer'], generation.answer);
      expect(raw['explanation_markdown'], generation.explanationMarkdown);
      expect(
        raw['suggested_links_json'],
        jsonEncode(expectedJson['suggested_links']),
      );
      expect(raw['insufficient_basis'], 1);
      expect(raw['adopted'], 1);
      expect(raw['created_at'], _iso(now));

      final storedSuggestions = (expectedJson['suggested_links'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        storedSuggestions.map((link) => link['knowledge_point_id']).toList(),
        [_kp1, _kp2],
      );

      final loaded = await repo.getAdoptedAiGeneration(_q2);
      expect(loaded, isNotNull);
      expect(loaded!.toJson(), expectedJson);
      expect(loaded.rawResponse, generation.rawResponse);
      expect(loaded.answer, generation.answer);
      expect(loaded.explanationMarkdown, generation.explanationMarkdown);
      expect(loaded.insufficientBasis, isTrue);
      expect(loaded.adopted, isTrue);
      expect(
        loaded.suggestedLinks
            .map(
              (link) => (link.knowledgePointId, link.reason, link.confidence),
            )
            .toList(),
        [(_kp1, '有理数分类', 0.5), (_kp2, '有理数加法', 0.95)],
      );

      // 建议只有 KP2 尚未关联：KP1 的 imported 行保留，KP2 新建 AI suggested。
      final kp1Row = (await _linkRow(context, _q2, _kp1))!;
      expect(kp1Row['source'], 'imported');
      expect(kp1Row['status'], 'confirmed');
      final kp2Row = (await _linkRow(context, _q2, _kp2))!;
      expect(kp2Row['source'], 'ai');
      expect(kp2Row['status'], 'suggested');
      expect(kp2Row['reason'], '有理数加法');
      expect(kp2Row['confidence'], 0.95);
      expect(kp2Row['created_at'], _iso(now));
      expect(kp2Row['updated_at'], _iso(now));
    },
  );

  test(
    'saveAdoptedAiGeneration 要求 generation.adopted 为 true 且不产生副作用',
    () async {
      final context = await _openWithSamples();
      addTearDown(context.dispose);
      final repo = context.data.repository;
      final t1 = DateTime.utc(2025, 10, 1, 8);
      await repo.saveAdoptedAiGeneration(
        _q2,
        _generation(
          'GEN-ADOPTED',
          suggestedLinks: [_suggestion(_kp2, reason: '原建议', confidence: 0.6)],
        ),
        now: t1,
      );
      final linksBefore = await _linkRows(context, _q2);
      final generationsBefore = await _generationRows(context, _q2);
      final linksCountBefore = await repo.countLinks();
      final generationsCountBefore = await repo.countAiGenerations();

      final rejected = _generation(
        'GEN-REJECTED',
        adopted: false,
        suggestedLinks: [_suggestion(_kp2, reason: '不应写入', confidence: 0.1)],
      );
      await expectLater(
        repo.saveAdoptedAiGeneration(
          _q2,
          rejected,
          now: DateTime.utc(2025, 10, 2, 8),
        ),
        throwsA(isA<ArgumentError>()),
      );

      expect(await _generationRow(context, 'GEN-REJECTED'), isNull);
      expect(await _generationRows(context, _q2), generationsBefore);
      expect(await _linkRows(context, _q2), linksBefore);
      expect(await repo.countLinks(), linksCountBefore);
      expect(await repo.countAiGenerations(), generationsCountBefore);
      final current = await repo.getAdoptedAiGeneration(_q2);
      expect(current, isNotNull);
      expect(current!.id, 'GEN-ADOPTED');
      expect(current.adopted, isTrue);
    },
  );

  test('saveAdoptedAiGeneration 对不存在的题目抛出 StateError 且无副作用', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final generationsBefore = await repo.countAiGenerations();
    final linksBefore = await repo.countLinks();

    await expectLater(
      repo.saveAdoptedAiGeneration(
        'Q-MISSING',
        _generation('GEN-MISSING-Q', suggestedLinks: [_suggestion(_kp2)]),
        now: DateTime.utc(2025, 11, 1, 8),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          '题目不存在：Q-MISSING',
        ),
      ),
    );

    expect(await _generationRow(context, 'GEN-MISSING-Q'), isNull);
    expect(await repo.countAiGenerations(), generationsBefore);
    expect(await repo.countLinks(), linksBefore);
    expect(await repo.getAdoptedAiGeneration('Q-MISSING'), isNull);
  });

  test('saveAdoptedAiGeneration 失败时回滚旧 adopted 与链接', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final t1 = DateTime.utc(2025, 12, 1, 9);
    final original = _generation(
      'GEN-ROLLBACK-OLD',
      suggestedLinks: [_suggestion(_kp2, reason: '原建议', confidence: 0.6)],
    );
    await repo.saveAdoptedAiGeneration(_q2, original, now: t1);
    final beforeGenerations = await _generationRows(context, _q2);
    final beforeLinks = await _linkRows(context, _q2);
    expect(beforeGenerations.single['adopted'], 1);
    final originalLink = (await _linkRow(context, _q2, _kp2))!;
    expect(originalLink['source'], 'ai');
    expect(originalLink['status'], 'suggested');

    // 重复 id：旧 adopted 已被置 0，随后插入失败，必须整体回滚。
    await expectLater(
      repo.saveAdoptedAiGeneration(
        _q2,
        _generation(
          original.id,
          suggestedLinks: [_suggestion(_kp2, reason: '重复 ID 新建议')],
        ),
        now: DateTime.utc(2025, 12, 2, 9),
      ),
      throwsA(anything),
    );
    expect(await _generationRows(context, _q2), beforeGenerations);
    expect(await _linkRows(context, _q2), beforeLinks);
    expect((await repo.getAdoptedAiGeneration(_q2))!.id, original.id);

    // 新建议 confidence 超出 CHECK 范围：此时 generation 已插入、旧 AI 行
    // 已清理，插入非法链接失败后同样必须整体回滚。
    await expectLater(
      repo.saveAdoptedAiGeneration(
        _q2,
        _generation(
          'GEN-ROLLBACK-BAD',
          suggestedLinks: [_suggestion(_kp2, reason: '非法置信度', confidence: 2)],
        ),
        now: DateTime.utc(2025, 12, 3, 9),
      ),
      throwsA(anything),
    );
    expect(await _generationRow(context, 'GEN-ROLLBACK-BAD'), isNull);
    expect(await _generationRows(context, _q2), beforeGenerations);
    expect(await _linkRows(context, _q2), beforeLinks);
    expect((await repo.getAdoptedAiGeneration(_q2))!.id, original.id);
    expect((await _generationRow(context, original.id))!['adopted'], 1);
    final restored = (await _linkRow(context, _q2, _kp2))!;
    expect(restored['source'], 'ai');
    expect(restored['status'], 'suggested');
    expect(restored['reason'], '原建议');
    expect(restored['confidence'], 0.6);
  });

  test('saveAdoptedAiGeneration 清理旧 AI suggested/ignored，保留 confirmed/manual/imported，并跳过非法与已有链接的建议', () async {
    final context = await _openWithSamples(extendedKnowledgeBase: true);
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final t1 = DateTime.utc(2026, 1, 1, 9);
    await repo.saveAdoptedAiGeneration(
      _q1,
      _generation(
        'GEN-LINKS-OLD',
        suggestedLinks: [
          _suggestion(_e1, reason: '旧建议1', confidence: 0.4),
          _suggestion(_e2, reason: '旧建议2', confidence: 0.5),
          _suggestion(_e3, reason: '旧建议3', confidence: 0.6),
          _suggestion(_e4, reason: '旧建议4', confidence: 0.7),
        ],
      ),
      now: t1,
    );
    final confirmedAt = DateTime.utc(2026, 1, 2, 9);
    expect(
      await repo.updateAiLinkStatus(
        _q1,
        _e1,
        StudyLinkStatus.confirmed,
        now: confirmedAt,
      ),
      isTrue,
    );
    expect(
      await repo.updateAiLinkStatus(
        _q1,
        _e4,
        StudyLinkStatus.confirmed,
        now: confirmedAt,
      ),
      isTrue,
    );
    final ignoredAt = DateTime.utc(2026, 1, 2, 10);
    expect(
      await repo.updateAiLinkStatus(
        _q1,
        _e2,
        StudyLinkStatus.ignored,
        now: ignoredAt,
      ),
      isTrue,
    );
    expect((await _linkRow(context, _q1, _e3))!['status'], 'suggested');
    expect((await _linkRow(context, _q1, _e2))!['status'], 'ignored');

    final manualBefore = (await _linkRow(context, _q1, _kp1))!;
    final importedBefore = (await _linkRow(context, _q1, _kp2))!;
    final e1Before = (await _linkRow(context, _q1, _e1))!;
    final e4Before = (await _linkRow(context, _q1, _e4))!;

    final t2 = DateTime.utc(2026, 1, 3, 9);
    final second = _generation(
      'GEN-LINKS-NEW',
      suggestedLinks: [
        _suggestion(_e1, reason: '不应覆盖已确认', confidence: 0.1),
        _suggestion(_e2, reason: '重新建议 2', confidence: 0.8),
        _suggestion(_kp1, reason: '不应覆盖人工', confidence: 0.2),
        _suggestion(_kp2, reason: '不应覆盖导入', confidence: 0.3),
        _suggestion(_e5, reason: '新建议 5', confidence: 0.9),
        _suggestion(_e5, reason: '重复建议 5', confidence: 0.11),
        _suggestion('KP-MISSING', reason: '知识点不存在', confidence: 0.5),
      ],
    );
    await repo.saveAdoptedAiGeneration(_q1, second, now: t2);

    final adopted = await repo.getAdoptedAiGeneration(_q1);
    expect(adopted, isNotNull);
    expect(adopted!.id, 'GEN-LINKS-NEW');
    expect(adopted.toJson(), second.toJson());
    expect(
      (await repo.getAiGenerations(_q1))
          .where((generation) => generation.adopted)
          .map((generation) => generation.id)
          .toList(),
      ['GEN-LINKS-NEW'],
    );
    expect((await _generationRow(context, 'GEN-LINKS-OLD'))!['adopted'], 0);

    // manual 与 imported 原样保留，即使新建议包含相同知识点。
    expect(await _linkRow(context, _q1, _kp1), manualBefore);
    expect(await _linkRow(context, _q1, _kp2), importedBefore);

    // 已确认的 AI 行不会被删除或改写。
    expect(await _linkRow(context, _q1, _e1), e1Before);
    expect(await _linkRow(context, _q1, _e4), e4Before);

    // 旧 ignored 行先清理，再按新建议重建；旧 suggested 未再建议则被清理。
    final e2After = (await _linkRow(context, _q1, _e2))!;
    expect(e2After['source'], 'ai');
    expect(e2After['status'], 'suggested');
    expect(e2After['reason'], '重新建议 2');
    expect(e2After['confidence'], 0.8);
    expect(e2After['created_at'], _iso(t2));
    expect(e2After['updated_at'], _iso(t2));
    expect(await _linkRow(context, _q1, _e3), isNull);

    // 新建议只插入一次；重复项保留第一次出现的内容。
    final e5Row = (await _linkRow(context, _q1, _e5))!;
    expect(e5Row['source'], 'ai');
    expect(e5Row['status'], 'suggested');
    expect(e5Row['reason'], '新建议 5');
    expect(e5Row['confidence'], 0.9);
    expect(e5Row['created_at'], _iso(t2));
    expect(e5Row['updated_at'], _iso(t2));
    expect(await _linkRow(context, _q1, 'KP-MISSING'), isNull);

    final rows = await _linkRows(context, _q1);
    expect(rows, hasLength(6));
    final actual = rows
        .map(
          (row) => (
            row['knowledge_point_id']! as String,
            row['source']! as String,
            row['status']! as String,
          ),
        )
        .toList();
    final expected = [
      (_kp1, 'manual', 'confirmed'),
      (_kp2, 'imported', 'confirmed'),
      (_e1, 'ai', 'confirmed'),
      (_e2, 'ai', 'suggested'),
      (_e4, 'ai', 'confirmed'),
      (_e5, 'ai', 'suggested'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    expect(actual, expected);
    expect(rows.where((row) => row['knowledge_point_id'] == _e5).length, 1);
    expect(
      rows.where((row) => row['knowledge_point_id'] == 'KP-MISSING'),
      isEmpty,
    );
  });

  test('saveAdoptedAiGeneration 省略 now 时写入当前 UTC 时间', () async {
    final context = await _openWithSamples();
    addTearDown(context.dispose);
    final repo = context.data.repository;
    final before = DateTime.now().toUtc();

    await repo.saveAdoptedAiGeneration(_q2, _generation('GEN-DEFAULT-NOW'));

    final after = DateTime.now().toUtc();
    final raw = (await _generationRow(context, 'GEN-DEFAULT-NOW'))!;
    final createdAt = raw['created_at']! as String;
    expect(createdAt, endsWith('Z'));
    expect(raw['adopted'], 1);
    final parsed = DateTime.parse(createdAt);
    expect(parsed.isUtc, isTrue);
    expect(
      parsed.isBefore(before.subtract(const Duration(seconds: 2))),
      isFalse,
    );
    expect(parsed.isAfter(after.add(const Duration(seconds: 2))), isFalse);
    final adopted = await repo.getAdoptedAiGeneration(_q2);
    expect(adopted, isNotNull);
    expect(adopted!.id, 'GEN-DEFAULT-NOW');
  });
}
