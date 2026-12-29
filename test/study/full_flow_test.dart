import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/study_home.dart';
import 'package:study_core/study_core.dart';

import 'study_test_harness.dart';

/// One user-visible path through all delivered stages:
/// import knowledge JSON -> import question-bank JSON -> browse -> manual AI
/// analysis -> adopt suggestion -> export question-bank JSON.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late StudyUiHarness harness;

  setUp(() async {
    harness = await createStudyUiHarness();
  });

  tearDown(() async {
    await harness.dispose();
  });

  testWidgets(
    'full flow: import, browse, AI analysis, adopt link and export preserved personal data',
    (tester) async {
      final files = FakeStudyFileService();
      final store = FakeStudyAiConfigStore(
        config: const StudyAiConfig(
          baseUrl: 'https://api.example.test/v1',
          model: 'flow-model',
          apiKey: 'test-placeholder-key',
        ),
      );
      final client = FakeStudyAiClient(
        response: jsonEncode({
          'answer': 'B',
          'explanation_markdown': 'AI 解析：根据有理数加法法则，结果为 \$5-3=2\$。',
          'suggested_links': [
            {
              'knowledge_point_id': 'KP-FLOW',
              'reason': '题目考查有理数加法',
              'confidence': 0.91,
            },
          ],
          'insufficient_basis': false,
        }),
      );
      final ai = StudyAiDependencies(
        store: store,
        service: StudyAiService(store: store, client: client),
      );

      files.pickedFile = PickedStudyFile(
        name: 'knowledge-flow.json',
        bytes: knowledgeBaseBytes([
          makeKnowledgePoint(
            id: 'KP-FLOW',
            title: '有理数的加法',
            keywords: const ['加法', '有理数'],
            summary: '掌握异号两数相加的法则。',
          ),
        ]),
      );
      files.savedBytes = null;
      await pumpStudyApp(
        tester,
        StudyHomePage(dataLayer: harness.dataLayer, files: files, ai: ai),
        size: const Size(900, 1400),
      );
      expect(find.text('本地已保存 0 个知识点'), findsOneWidget);
      expect(find.text('本地已保存 0 道题目'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-home-import')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('study-home-import-json-option')),
      );
      await tester.pumpAndSettle();
      expect(find.text('导入预览'), findsOneWidget);
      expect(find.text('知识库'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('本地已保存 1 个知识点'), findsOneWidget);
      expect(find.textContaining('已导入知识库'), findsOneWidget);

      files.pickedFile = PickedStudyFile(
        name: 'question-bank-flow.json',
        bytes: questionBankBytes(
          [
            makePaper(
              id: 'P-FLOW',
              title: '全流程测试卷',
              grade: '七年级',
              subject: '数学',
            ),
          ],
          [
            makeQuestion(
              id: 'Q-FLOW',
              paperId: 'P-FLOW',
              order: 1,
              stem: r'计算 $(-3)+5$ 的值。',
              options: const [
                {'label': 'A', 'text': '-8'},
                {'label': 'B', 'text': '2'},
                {'label': 'C', 'text': '-2'},
                {'label': 'D', 'text': '8'},
              ],
              answer: 'B',
              explanation: '原解析：异号两数相加，取绝对值较大的加数的符号。',
            ),
          ],
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('study-import-question-bank')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('study-home-import-json-option')),
      );
      await tester.pumpAndSettle();
      expect(find.text('导入预览'), findsOneWidget);
      expect(find.text('题库'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('本地已保存 1 道题目'), findsOneWidget);
      expect(find.textContaining('已导入题库'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-open-questions')));
      await tester.pumpAndSettle();
      expect(find.text('共 1 道题目'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-question-Q-FLOW')));
      await tester.pumpAndSettle();
      expect(find.text('题目详情'), findsOneWidget);
      expect(find.text('全流程测试卷'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-original-answer')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('study-question-ai-analyze')));
      await tester.pumpAndSettle();
      expect(client.calls, 1);
      expect(client.lastConfig?.apiKey, 'test-placeholder-key');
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
      expect(find.textContaining('flow-model'), findsOneWidget);
      final suggestion = find.byKey(
        const ValueKey('study-question-link-KP-FLOW'),
      );
      await tester.ensureVisible(suggestion);
      await tester.pumpAndSettle();
      expect(suggestion, findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-link-accept-KP-FLOW')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('study-link-accept-KP-FLOW')));
      await tester.pumpAndSettle();
      expect(find.text('已采纳 AI 知识点建议。'), findsOneWidget);
      final links = await harness.dataLayer.repository.getQuestionLinks(
        'Q-FLOW',
      );
      final confirmed = links.singleWhere(
        (link) => link.knowledgePointId == 'KP-FLOW',
      );
      expect(confirmed.source, StudyLinkSource.ai);
      expect(confirmed.status, StudyLinkStatus.confirmed);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('共 1 道题目'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('我的学习库'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-export-question-bank')),
      );
      await tester.pumpAndSettle();
      expect(files.saveCalls, 1);
      final exportedText = utf8.decode(files.savedBytes!);
      final exported = jsonDecode(exportedText) as Map<String, dynamic>;
      expect(exported['type'], 'question_bank');
      expect(exported['schema_version'], '1.0');
      expect(exported['questions'], hasLength(1));
      final exportedQuestion =
          (exported['questions'] as List<dynamic>).single
              as Map<String, dynamic>;
      final personal = exportedQuestion['personal'] as Map<String, dynamic>;
      final exportedLinks = personal['links'] as List<dynamic>;
      expect(exportedLinks, hasLength(1));
      final exportedLink = exportedLinks.single as Map<String, dynamic>;
      expect(exportedLink['knowledge_point_id'], 'KP-FLOW');
      expect(exportedLink['source'], 'ai');
      expect(exportedLink['status'], 'confirmed');
      final generations = personal['ai_generations'] as List<dynamic>;
      expect(generations, hasLength(1));
      final generation = generations.single as Map<String, dynamic>;
      expect(generation['adopted'], isTrue);
      expect(generation['model'], 'flow-model');
      expect(generation['prompt_version'], '1');
      expect(
        (generation['suggested_links'] as List<dynamic>).single,
        containsPair('knowledge_point_id', 'KP-FLOW'),
      );
      expect(exported['questions'], isNotEmpty);
      expect(exportedText, isNot(contains('test-placeholder-key')));
      expect(find.textContaining('题库 JSON 已导出'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
