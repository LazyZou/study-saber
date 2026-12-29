import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/study_home.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late FakeStudyFileService files;

  setUp(() async {
    harness = await createStudyUiHarness();
    files = FakeStudyFileService();
  });

  tearDown(() async {
    await harness.dispose();
  });

  Future<void> tapImportOption(
    WidgetTester tester,
    String buttonKey,
    String optionKey,
  ) async {
    await tester.tap(find.byKey(ValueKey(buttonKey)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey(optionKey)));
    await tester.pumpAndSettle();
  }

  testWidgets('home exposes knowledge base, question bank and AI settings', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      StudyHomePage(dataLayer: harness.dataLayer, files: files),
    );
    expect(find.text('我的学习库'), findsOneWidget);
    expect(find.text('知识库'), findsOneWidget);
    expect(find.text('本地已保存 0 个知识点'), findsOneWidget);
    expect(find.byKey(const ValueKey('study-question-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('study-ai-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('study-open-questions')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('study-open-ai-settings')),
      findsOneWidget,
    );
    expect(find.text('本地已保存 0 道题目'), findsOneWidget);
    expect(find.text('阶段 3'), findsNothing);
    expect(find.text('阶段 4'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home opens the knowledge list and shows its empty state', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      StudyHomePage(dataLayer: harness.dataLayer, files: files),
    );
    await tester.tap(find.byKey(const ValueKey('study-open-knowledge')));
    await tester.pumpAndSettle();
    expect(find.text('还没有知识点'), findsOneWidget);
    expect(find.byKey(const ValueKey('study-empty-import')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('我的学习库'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home imports with preview, refreshes count and exports JSON', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      StudyHomePage(dataLayer: harness.dataLayer, files: files),
      size: const Size(400, 900),
    );
    files.pickedFile = PickedStudyFile(
      name: 'valid-knowledge-base.json',
      bytes: exampleBytes('valid-knowledge-base.json'),
    );
    await tester.tap(find.byKey(const ValueKey('study-home-import')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('study-home-import-json-option')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('study-home-import-ai-option')),
      findsOneWidget,
    );
    expect(find.text('从 PDF / 文档 / 图片 AI 整理'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('study-home-import-json-option')),
    );
    await tester.pumpAndSettle();
    expect(find.text('导入预览'), findsOneWidget);
    expect(find.text('知识库'), findsOneWidget);
    expect(find.text('可导入'), findsOneWidget);
    expect(find.text('知识点总数'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('我的学习库'), findsOneWidget);
    expect(find.text('本地已保存 2 个知识点'), findsOneWidget);
    expect(await harness.dataLayer.repository.countKnowledgePoints(), 2);
    expect(find.textContaining('已导入知识库：新增 2 个知识点'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('study-home-export')));
    await tester.pumpAndSettle();
    expect(files.saveCalls, 1);
    expect(files.savedFileName, endsWith('.json'));
    final exported =
        jsonDecode(utf8.decode(files.savedBytes!)) as Map<String, dynamic>;
    expect(exported['schema_version'], '1.0');
    expect(exported['type'], 'knowledge_base');
    expect((exported['knowledge_points'] as List<dynamic>), hasLength(2));
    expect(find.textContaining('知识库 JSON 已导出'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'home reports picker errors and handles cancelled/cancel export',
    (tester) async {
      await pumpStudyApp(
        tester,
        StudyHomePage(dataLayer: harness.dataLayer, files: files),
      );
      files.pickError = const FormatException('磁盘读取失败');
      await tapImportOption(
        tester,
        'study-home-import',
        'study-home-import-json-option',
      );
      expect(find.text('无法读取文件'), findsOneWidget);
      expect(find.textContaining('磁盘读取失败'), findsOneWidget);
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(find.text('无法读取文件'), findsNothing);

      files.pickError = null;
      files.pickedFile = null;
      await tapImportOption(
        tester,
        'study-home-import',
        'study-home-import-json-option',
      );
      expect(find.text('导入预览'), findsNothing);
      expect(files.pickCalls, 2);

      files.saveResult = const StudySaveResult.cancelled();
      await tester.tap(find.byKey(const ValueKey('study-home-export')));
      await tester.pumpAndSettle();
      expect(find.text('已取消导出。'), findsOneWidget);
      expect(files.savedBytes, isNotNull);
      final exported =
          jsonDecode(utf8.decode(files.savedBytes!)) as Map<String, dynamic>;
      expect(exported['knowledge_points'], isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'home opens question bank and AI settings, imports/exports question bank JSON',
    (tester) async {
      final store = FakeStudyAiConfigStore(
        config: const StudyAiConfig(
          baseUrl: 'https://api.example.test/v1',
          model: 'home-model',
          apiKey: 'test-placeholder-home-key',
        ),
      );
      final client = FakeStudyAiClient();
      final ai = StudyAiDependencies(
        store: store,
        service: StudyAiService(store: store, client: client),
      );
      await pumpStudyApp(
        tester,
        StudyHomePage(dataLayer: harness.dataLayer, files: files, ai: ai),
        size: const Size(500, 1200),
      );
      expect(find.text('本地已保存 0 道题目'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-open-ai-settings')));
      await tester.pumpAndSettle();
      expect(find.text('AI 设置'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('study-ai-base-url')))
            .controller
            ?.text,
        'https://api.example.test/v1',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('study-open-questions')));
      await tester.pumpAndSettle();
      expect(find.text('还没有题目'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('我的学习库'), findsOneWidget);

      files.pickedFile = PickedStudyFile(
        name: 'home-question-bank.json',
        bytes: questionBankBytes(
          [makePaper(id: 'P-HOME', title: '首页导入试卷')],
          [
            makeQuestion(
              id: 'Q-HOME',
              paperId: 'P-HOME',
              type: 'short_answer',
              stem: '首页导入的题目',
              answer: 'A',
            ),
          ],
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('study-import-question-bank')),
      );
      await tester.pumpAndSettle();
      expect(find.text('导入题库 JSON'), findsOneWidget);
      expect(find.text('从 PDF / 文档 / 图片 AI 整理'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-home-import-json-option')),
      );
      await tester.pumpAndSettle();
      expect(find.text('导入预览'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('本地已保存 1 道题目'), findsOneWidget);
      expect(find.textContaining('已导入题库：新增 1 道题目'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-export-question-bank')),
      );
      await tester.pumpAndSettle();
      expect(files.saveCalls, 1);
      final exported =
          jsonDecode(utf8.decode(files.savedBytes!)) as Map<String, dynamic>;
      expect(exported['type'], 'question_bank');
      expect(exported['questions'], hasLength(1));
      expect(find.textContaining('题库 JSON 已导出'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('home offers AI import and finishes a knowledge import', (
    tester,
  ) async {
    final store = FakeStudyAiConfigStore(
      config: const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'home-vision',
        apiKey: 'test-placeholder-home-vision-key',
      ),
    );
    final vision = FakeStudyAiVisionClient(
      responses: [
        jsonEncode({
          'document_title': '高一物理讲义',
          'grade': '高一',
          'subject': '物理',
          'knowledge_points': [
            {
              'title': '匀变速直线运动',
              'content': '速度随时间均匀变化的直线运动叫匀变速直线运动。',
              'keywords': ['匀变速'],
            },
          ],
        }),
      ],
    );
    final visionAi = StudyAiDependencies(
      store: store,
      service: StudyAiService(store: store, client: vision),
    );
    files.pickedDocument = PickedStudyFile(
      name: '物理讲义.txt',
      bytes: Uint8List.fromList(utf8.encode('速度随时间均匀变化的直线运动叫匀变速直线运动。')),
    );
    await pumpStudyApp(
      tester,
      StudyHomePage(dataLayer: harness.dataLayer, files: files, ai: visionAi),
      size: const Size(600, 1600),
    );
    expect(find.textContaining('才会发送当前题目'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('study-home-import')));
    await tester.pumpAndSettle();
    expect(find.text('导入知识库 JSON'), findsOneWidget);
    expect(find.text('从 PDF / 文档 / 图片 AI 整理'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('study-home-import-ai-option')),
    );
    final previewFinder = find.text('导入预览');
    for (var i = 0; i < 60 && previewFinder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(vision.calls, 1);
    expect(vision.usedImages, [false]);
    expect(previewFinder, findsOneWidget);
    expect(find.text('调整知识点'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('本地已保存 1 个知识点'), findsOneWidget);
    expect(find.textContaining('已导入知识库：新增 1 个知识点'), findsOneWidget);
    expect(await harness.dataLayer.repository.countKnowledgePoints(), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('oversized JSON is rejected before bytes are read', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      StudyHomePage(dataLayer: harness.dataLayer, files: files, ai: _testAi()),
    );
    files.pickError = const StudyFileTooLargeException(
      actualBytes: 40 * 1024 * 1024,
      maxBytes: 32 * 1024 * 1024,
    );
    await tapImportOption(
      tester,
      'study-home-import',
      'study-home-import-json-option',
    );
    expect(find.text('文件过大'), findsOneWidget);
    expect(find.textContaining('超过导入上限'), findsOneWidget);
    expect(find.textContaining('40 MiB'), findsOneWidget);
    expect(find.textContaining('32 MiB'), findsOneWidget);
    expect(files.pickedFile, isNull);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('文件过大'), findsNothing);
    expect(find.text('我的学习库'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

StudyAiDependencies _testAi() {
  final store = FakeStudyAiConfigStore();
  final client = FakeStudyAiClient();
  return StudyAiDependencies(
    store: store,
    service: StudyAiService(store: store, client: client),
  );
}
