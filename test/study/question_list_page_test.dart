import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/questions/question_list_page.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late FakeStudyFileService files;
  late StudyAiDependencies ai;

  Future<void> importFixture() async {
    await harness.dataLayer.formats.importBytes(
      exampleBytes('valid-knowledge-base.json'),
    );
    await harness.dataLayer.formats.importBytes(
      questionBankBytes(
        [makePaper(id: 'P-2025-G7-MATH-MID', title: '2025 年七年级数学期中试卷')],
        [
          makeQuestion(
            id: 'Q-2025-G7-MATH-MID-001',
            paperId: 'P-2025-G7-MATH-MID',
            order: 1,
            stem: r'计算 $(-3)+5$ 的结果。',
            options: const [
              {'label': 'A', 'text': '-8'},
              {'label': 'B', 'text': '2'},
              {'label': 'C', 'text': '-2'},
              {'label': 'D', 'text': '8'},
            ],
            answer: 'B',
            explanation: '异号两数相加。',
            knowledgePointIds: const ['MATH-G7-UP-0201'],
            personal: {
              'ai_generations': [
                {
                  'id': 'AI-Q-2025-G7-MATH-MID-001-01',
                  'model': 'old-model',
                  'prompt_version': '1',
                  'generated_at': '2026-12-25T00:00:00Z',
                  'raw_response': '{"answer":"B"}',
                  'answer': 'B',
                  'explanation_markdown': 'AI 解析。',
                  'suggested_links': <Map<String, dynamic>>[],
                  'insufficient_basis': false,
                  'adopted': true,
                },
              ],
            },
          ),
          makeQuestion(
            id: 'Q-2025-G7-MATH-MID-002',
            paperId: 'P-2025-G7-MATH-MID',
            type: 'short_answer',
            order: 2,
            stem: '写出有理数的两种分类方式。',
            answer: '按定义分类或按符号分类。',
            knowledgePointIds: const ['MATH-G7-UP-0103'],
          ),
        ],
      ),
    );
    await harness.dataLayer.formats.importBytes(
      questionBankBytes(
        [
          makePaper(id: 'P8', title: '八年级数学测验', grade: '八年级', subject: '数学'),
          makePaper(id: 'P8P', title: '八年级物理测验', grade: '八年级', subject: '物理'),
        ],
        [
          makeQuestion(
            id: 'Q8-1',
            paperId: 'P8',
            type: 'calculation',
            order: 1,
            stem: '求一次函数 y=2x+1 的斜率。',
            answer: '2',
            explanation: '斜率为 x 的系数。',
            knowledgePointIds: const ['MATH-G7-UP-0201'],
          ),
          makeQuestion(
            id: 'Q8-2',
            paperId: 'P8P',
            type: 'multiple_choice',
            order: 2,
            stem: '关于力，下列说法正确的是。',
            options: const [
              {'label': 'A', 'text': '力是物体间的相互作用'},
              {'label': 'B', 'text': '力可以脱离物体存在'},
            ],
            answer: 'A',
            knowledgePointIds: const ['MATH-G7-UP-0103'],
          ),
        ],
      ),
    );
  }

  setUp(() async {
    harness = await createStudyUiHarness();
    await importFixture();
    files = FakeStudyFileService();
    final store = FakeStudyAiConfigStore(
      config: const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-model',
        apiKey: 'test-placeholder-list-key',
      ),
    );
    final client = FakeStudyAiClient();
    ai = StudyAiDependencies(
      store: store,
      service: StudyAiService(store: store, client: client),
    );
  });

  tearDown(() async {
    await harness.dispose();
  });

  testWidgets(
    'wide question list filters, searches, shows AI badge and opens detail',
    (tester) async {
      await pumpStudyApp(
        tester,
        QuestionListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
        size: const Size(1200, 900),
      );
      expect(find.text('共 4 道题目'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-Q-2025-G7-MATH-MID-001')),
        findsOneWidget,
      );
      expect(find.text('已有 AI 解析'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('study-question-search')),
        '一次函数',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('找到 1 道题目（共 4 道）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-question-Q8-1')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-clear-filters')),
      );
      await tester.pumpAndSettle();
      expect(find.text('共 4 道题目'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-grade-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('八年级').last);
      await tester.pumpAndSettle();
      expect(find.text('找到 2 道题目（共 4 道）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-question-Q8-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('study-question-Q8-2')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-subject-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('物理').last);
      await tester.pumpAndSettle();
      expect(find.text('找到 1 道题目（共 4 道）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-question-Q8-2')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-clear-filters')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('study-question-paper-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('八年级数学测验').last);
      await tester.pumpAndSettle();
      expect(find.text('找到 1 道题目（共 4 道）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-question-Q8-1')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-clear-filters')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('study-question-type-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('计算题').last);
      await tester.pumpAndSettle();
      expect(find.text('找到 1 道题目（共 4 道）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-question-Q8-1')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-question-Q8-1')));
      await tester.pumpAndSettle();
      expect(find.text('题目详情'), findsOneWidget);
      expect(find.text('求一次函数 y=2x+1 的斜率。'), findsWidgets);
      expect(
        find.byKey(const ValueKey('study-question-toggle-answer')),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('找到 1 道题目（共 4 道）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow question list imports/export question bank JSON', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      QuestionListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
      size: const Size(390, 844),
    );
    expect(find.text('共 4 道题目'), findsOneWidget);
    files.pickedFile = PickedStudyFile(
      name: 'extra-questions.json',
      bytes: questionBankBytes(
        [makePaper(id: 'P9', title: '九年级化学测验', grade: '九年级', subject: '化学')],
        [
          makeQuestion(
            id: 'Q9-1',
            paperId: 'P9',
            type: 'fill_blank',
            stem: '水的化学式是____。',
            answer: 'H2O',
          ),
        ],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('study-question-import')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('study-import-json-option')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('study-import-ai-option')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-import-json-option')));
    await tester.pumpAndSettle();
    expect(find.text('导入预览'), findsOneWidget);
    expect(find.text('题库'), findsOneWidget);
    expect(find.text('新增题目'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('共 5 道题目'), findsOneWidget);
    expect(find.textContaining('已导入题库：新增 1 道题目'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('study-question-export')));
    await tester.pumpAndSettle();
    expect(files.saveCalls, 1);
    final exported =
        jsonDecode(utf8.decode(files.savedBytes!)) as Map<String, dynamic>;
    expect(exported['type'], 'question_bank');
    expect(exported['questions'], hasLength(5));
    expect(exported['papers'], hasLength(4));
    expect(find.textContaining('题库 JSON 已导出'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('question list import menu opens the AI import wizard', (
    tester,
  ) async {
    files.pickedDocument = PickedStudyFile(
      name: 'paper.pdf',
      bytes: Uint8List(0),
    );
    await pumpStudyApp(
      tester,
      QuestionListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
      size: const Size(390, 844),
    );
    await tester.tap(find.byKey(const ValueKey('study-question-import')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('study-import-ai-option')));
    await tester.pumpAndSettle();
    expect(files.pickDocumentCalls, 1);
    expect(find.text('AI 整理导入'), findsOneWidget);
    expect(find.textContaining('不支持图片与文档整理'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
