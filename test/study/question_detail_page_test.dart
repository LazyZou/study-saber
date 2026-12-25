import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/questions/question_detail_page.dart';
import 'package:study_core/study_core.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late FakeStudyFileService files;
  late FakeStudyAiConfigStore store;
  late FakeStudyAiClient client;
  late StudyAiDependencies ai;

  const aiJson = {
    'answer': 'A',
    'explanation_markdown': 'AI 解析：先计算括号内的差值，再相加。',
    'suggested_links': [
      {
        'knowledge_point_id': 'KP-GEO',
        'reason': '题目涉及图示理解',
        'confidence': 0.72,
      },
      {'knowledge_point_id': 'NOT-EXIST', 'reason': '编造的关联', 'confidence': 0.5},
    ],
    'insufficient_basis': false,
  };

  Future<void> importFixture() async {
    await importKnowledgePoints(harness.dataLayer, [
      makeKnowledgePoint(
        id: 'KP-IMPORTED',
        title: '已导入关联知识点',
        content: '来自题目 JSON 的导入声明。',
      ),
      makeKnowledgePoint(
        id: 'KP-MANUAL',
        title: '手动关联知识点',
        content: '手动添加的关联。',
      ),
      makeKnowledgePoint(
        id: 'KP-SUGGEST',
        title: 'AI 建议关联知识点',
        content: '等待采纳的 AI 建议。',
      ),
      makeKnowledgePoint(
        id: 'KP-IGNORE',
        title: '将被忽略的关联知识点',
        content: '将被忽略的 AI 建议。',
      ),
      makeKnowledgePoint(id: 'KP-GEO', title: '几何图形', content: '用于 AI 新建议。'),
    ]);
    final result = await harness.dataLayer.formats.importBytes(
      questionBankBytes(
        [makePaper(id: 'P1', title: '七年级数学测试')],
        [
          makeQuestion(
            id: 'Q1',
            paperId: 'P1',
            order: 1,
            stem: r'计算 $(-3)+5$ 的结果。',
            options: const [
              {'label': 'A', 'text': '-8'},
              {'label': 'B', 'text': '2'},
            ],
            answer: 'B',
            explanation: '原解析：异号两数相加，取绝对值较大的符号。',
            knowledgePointIds: const ['KP-IMPORTED', 'KP-UNKNOWN'],
            difficulty: 2,
            score: 4,
            personal: {
              'links': [
                {
                  'knowledge_point_id': 'KP-MANUAL',
                  'source': 'manual',
                  'status': 'confirmed',
                  'reason': '手动添加的理由',
                  'created_at': '2026-12-25T00:00:00Z',
                },
                {
                  'knowledge_point_id': 'KP-SUGGEST',
                  'source': 'ai',
                  'status': 'suggested',
                  'reason': 'AI 建议理由',
                  'confidence': 0.85,
                  'created_at': '2026-12-25T00:00:00Z',
                },
                {
                  'knowledge_point_id': 'KP-IGNORE',
                  'source': 'ai',
                  'status': 'suggested',
                  'reason': '将被忽略的理由',
                  'confidence': 0.31,
                  'created_at': '2026-12-25T00:00:00Z',
                },
              ],
              'ai_generations': [
                {
                  'id': 'AI-Q1-OLD',
                  'model': 'old-model',
                  'prompt_version': '1',
                  'generated_at': '2026-12-25T00:00:00Z',
                  'raw_response': '{"answer":"B"}',
                  'answer': 'B',
                  'explanation_markdown': 'AI 解析：原答案与计算结果一致。',
                  'suggested_links': <Map<String, dynamic>>[],
                  'insufficient_basis': false,
                  'adopted': true,
                },
              ],
            },
          ),
        ],
      ),
      sourceName: 'question-detail-fixture.json',
    );
    expect(
      result.preview.canImport,
      isTrue,
      reason: '${result.preview.errors}',
    );
  }

  setUp(() async {
    harness = await createStudyUiHarness();
    await importFixture();
    files = FakeStudyFileService();
    store = FakeStudyAiConfigStore(
      config: const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'new-model',
        apiKey: 'test-placeholder-detail-key',
      ),
    );
    client = FakeStudyAiClient(response: jsonEncode(aiJson));
    ai = StudyAiDependencies(
      store: store,
      service: StudyAiService(
        store: store,
        client: client,
        now: () => DateTime.utc(2026, 12, 25, 9),
      ),
    );
  });

  tearDown(() async {
    await harness.dispose();
  });

  Future<void> pumpDetail(WidgetTester tester) async {
    await pumpStudyApp(
      tester,
      QuestionDetailPage(
        dataLayer: harness.dataLayer,
        questionId: 'Q1',
        files: files,
        ai: ai,
      ),
      size: const Size(800, 1500),
    );
  }

  testWidgets(
    'detail hides answers by default and shows separate original/AI sections',
    (tester) async {
      await pumpDetail(tester);
      expect(find.text('题目详情'), findsOneWidget);
      expect(find.text('七年级数学测试'), findsOneWidget);
      expect(find.text('七年级'), findsOneWidget);
      expect(find.text('数学'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-option-A')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-option-B')),
        findsOneWidget,
      );
      expect(find.text('显示答案'), findsOneWidget);
      expect(find.textContaining('答案与解析已隐藏'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-original-answer')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('study-question-original-explanation')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('study-question-ai-answer')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('study-question-ai-explanation')),
        findsNothing,
      );

      expect(
        find.byKey(const ValueKey('study-question-link-KP-IMPORTED')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-link-KP-MANUAL')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-link-KP-SUGGEST')),
        findsOneWidget,
      );
      expect(find.text('未找到'), findsOneWidget);
      expect(find.textContaining('KP-UNKNOWN · 尚未导入该知识点'), findsOneWidget);
      expect(find.text('来自题库 JSON 的导入声明'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-toggle-answer')),
      );
      await tester.pumpAndSettle();
      expect(find.text('隐藏答案'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-original-answer')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-original-explanation')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-ai-answer')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-ai-explanation')),
        findsOneWidget,
      );
      expect(find.text('AI 生成'), findsOneWidget);
      expect(find.textContaining('old-model'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-ai-conflict')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.byKey(const ValueKey('study-question-toggle-answer')),
      );
      await tester.pumpAndSettle();
      expect(find.text('显示答案'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-original-answer')),
        findsNothing,
      );
      final openPoint = find.byKey(
        const ValueKey('study-link-open-KP-IMPORTED'),
      );
      await tester.ensureVisible(openPoint);
      await tester.pumpAndSettle();
      await tester.tap(openPoint);
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsOneWidget);
      expect(find.text('已导入关联知识点'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('题目详情'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'accepts, ignores, revokes and manually adds knowledge-point links',
    (tester) async {
      await pumpDetail(tester);
      await tester.tap(
        find.byKey(const ValueKey('study-link-accept-KP-SUGGEST')),
      );
      await tester.pumpAndSettle();
      expect(find.text('已采纳 AI 知识点建议。'), findsOneWidget);
      var links = await harness.dataLayer.repository.getQuestionLinks('Q1');
      expect(
        links
            .firstWhere((link) => link.knowledgePointId == 'KP-SUGGEST')
            .status,
        StudyLinkStatus.confirmed,
      );
      expect(
        find.byKey(const ValueKey('study-link-accept-KP-SUGGEST')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('study-link-revoke-KP-SUGGEST')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('study-link-ignore-KP-IGNORE')),
      );
      await tester.pumpAndSettle();
      expect(find.text('已忽略该 AI 建议。'), findsOneWidget);
      links = await harness.dataLayer.repository.getQuestionLinks('Q1');
      expect(
        links.firstWhere((link) => link.knowledgePointId == 'KP-IGNORE').status,
        StudyLinkStatus.ignored,
      );
      expect(
        find.byKey(const ValueKey('study-question-link-KP-IGNORE')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('study-link-revoke-KP-MANUAL')),
      );
      await tester.pumpAndSettle();
      expect(find.text('已撤销该知识点关联。'), findsOneWidget);
      links = await harness.dataLayer.repository.getQuestionLinks('Q1');
      expect(
        links.any((link) => link.knowledgePointId == 'KP-MANUAL'),
        isFalse,
      );

      await tester.tap(find.byKey(const ValueKey('study-question-add-link')));
      await tester.pumpAndSettle();
      expect(find.text('添加知识点关联'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('study-add-link-search')),
        '手动',
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('study-add-link-KP-MANUAL')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('study-add-link-KP-MANUAL')));
      await tester.pumpAndSettle();
      expect(find.textContaining('已添加手动关联：手动关联知识点'), findsOneWidget);
      links = await harness.dataLayer.repository.getQuestionLinks('Q1');
      final manual = links.firstWhere(
        (link) => link.knowledgePointId == 'KP-MANUAL',
      );
      expect(manual.source, StudyLinkSource.manual);
      expect(manual.status, StudyLinkStatus.confirmed);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AI analysis saves adopted generation, reports conflict and invalid suggestions',
    (tester) async {
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('study-question-ai-analyze')));
      await tester.pumpAndSettle();
      expect(client.calls, 1);
      expect(client.lastConfig?.apiKey, 'test-placeholder-detail-key');
      expect(client.lastUserPrompt, contains('七年级数学测试'));
      expect(client.lastUserPrompt, contains('KP-GEO'));
      expect(
        find.byKey(const ValueKey('study-question-ai-answer')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('study-ai-conflict')), findsOneWidget);
      expect(find.textContaining('AI 答案与原答案不一致'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-ai-dropped')), findsOneWidget);
      expect(find.textContaining('NOT-EXIST'), findsOneWidget);
      expect(find.textContaining('new-model'), findsOneWidget);
      expect(find.text('重新生成 AI 解析'), findsOneWidget);
      final adopted = await harness.dataLayer.repository.getAdoptedAiGeneration(
        'Q1',
      );
      expect(adopted, isNotNull);
      expect(adopted!.model, 'new-model');
      expect(adopted.answer, 'A');
      expect(adopted.rawResponse, jsonEncode(aiJson));
      expect(adopted.suggestedLinks, hasLength(1));
      expect(adopted.suggestedLinks.single.knowledgePointId, 'KP-GEO');
      final allGenerations = await harness.dataLayer.repository
          .getAiGenerations('Q1');
      expect(allGenerations, hasLength(2));
      expect(
        allGenerations.where((generation) => generation.adopted),
        hasLength(1),
      );
      final storedQuestion = await harness.dataLayer.repository.getQuestion(
        'Q1',
        includePersonal: true,
      );
      expect(storedQuestion!.answer, 'B');
      expect(storedQuestion.explanation, contains('原解析'));
      expect(
        storedQuestion.personal!.aiGenerations.any(
          (g) => g.model == 'old-model',
        ),
        isTrue,
      );
      final links = await harness.dataLayer.repository.getQuestionLinks('Q1');
      expect(
        links.any(
          (link) =>
              link.knowledgePointId == 'KP-GEO' &&
              link.source == StudyLinkSource.ai &&
              link.status == StudyLinkStatus.suggested,
        ),
        isTrue,
      );
      expect(
        find.byKey(const ValueKey('study-question-link-KP-GEO')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-link-accept-KP-GEO')),
        findsOneWidget,
      );
      final exported = await tester.runAsync(
        () => harness.dataLayer.formats.exportQuestionBank(),
      );
      expect(exported, isNot(contains('test-placeholder-detail-key')));
      expect(exported, isNot(contains('api_key')));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unconfigured AI and failed request do not write an adopted answer',
    (tester) async {
      store.config = null;
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('study-question-ai-analyze')));
      await tester.pumpAndSettle();
      expect(find.text('尚未配置 AI'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(client.calls, 0);
      expect(
        (await harness.dataLayer.repository.getAdoptedAiGeneration('Q1'))?.id,
        'AI-Q1-OLD',
      );

      store.config = const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'new-model',
        apiKey: 'test-placeholder-detail-key',
      );
      client.error = const StudyAiException('AI 请求超时（60 秒），请稍后重试。');
      await tester.tap(find.byKey(const ValueKey('study-question-ai-analyze')));
      await tester.pumpAndSettle();
      expect(client.calls, 1);
      expect(
        find.byKey(const ValueKey('study-ai-analysis-error')),
        findsOneWidget,
      );
      expect(find.textContaining('AI 请求超时'), findsOneWidget);
      expect(find.text('重新生成 AI 解析'), findsOneWidget);
      expect(
        (await harness.dataLayer.repository.getAdoptedAiGeneration('Q1'))?.id,
        'AI-Q1-OLD',
      );
      expect(
        (await harness.dataLayer.repository.getAiGenerations('Q1')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sample question displays its self-contained attachment image', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await harness.dataLayer.formats.importBytes(
        exampleBytes('valid-knowledge-base.json'),
        sourceName: 'valid-knowledge-base.json',
      );
      await harness.dataLayer.formats.importBytes(
        exampleBytes('valid-question-bank.json'),
        sourceName: 'valid-question-bank.json',
      );
    });
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: QuestionDetailPage(
            dataLayer: harness.dataLayer,
            questionId: 'Q-2025-G7-MATH-MID-001',
            files: files,
            ai: ai,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey('study-asset-IMG-NUMBER-LINE-01')),
      findsOneWidget,
    );
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
