import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/knowledge/knowledge_list_page.dart';

import 'study_test_harness.dart';

List<Map<String, dynamic>> _filterFixture() => [
  makeKnowledgePoint(
    id: 'MATH-7-ADD',
    grade: '七年级',
    subject: '数学',
    chapterPath: const ['第一章 有理数', '1.1 加法'],
    title: '有理数的加法',
    summary: '掌握加法法则。',
    content: '同号相加，异号相减。',
    keywords: const ['有理数', '加法'],
    difficulty: 2,
  ),
  makeKnowledgePoint(
    id: 'MATH-7-MUL',
    grade: '七年级',
    subject: '数学',
    chapterPath: const ['第一章 有理数', '1.2 乘法'],
    title: '有理数的乘法',
    summary: '负负得正。',
    content: '乘法法则。',
    keywords: const ['乘法'],
    difficulty: 3,
  ),
  makeKnowledgePoint(
    id: 'MATH-8-FUNC',
    grade: '八年级',
    subject: '数学',
    chapterPath: const ['第二章 函数'],
    title: '一次函数',
    summary: '理解斜率与截距。',
    content: '一次函数的图象是一条直线。',
    keywords: const ['函数', '斜率'],
    difficulty: 3,
  ),
  makeKnowledgePoint(
    id: 'PHYS-8-FORCE',
    grade: '八年级',
    subject: '物理',
    chapterPath: const ['第一章 力'],
    title: '力的概念',
    summary: '认识力的作用效果。',
    content: '力是物体对物体的作用。',
    keywords: const ['力'],
    difficulty: 1,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late FakeStudyFileService files;
  late StudyAiDependencies ai;

  setUp(() async {
    harness = await createStudyUiHarness();
    files = FakeStudyFileService();
    final store = FakeStudyAiConfigStore(
      config: const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-model',
        apiKey: 'test-placeholder-list-key',
      ),
    );
    ai = StudyAiDependencies(
      store: store,
      service: StudyAiService(store: store, client: FakeStudyAiClient()),
    );
    await importKnowledgePoints(harness.dataLayer, _filterFixture());
  });

  tearDown(() async {
    await harness.dispose();
  });

  testWidgets(
    'wide layout shows chapter tree, filters, search and detail link',
    (tester) async {
      await pumpStudyApp(
        tester,
        KnowledgeListPage(
          dataLayer: harness.dataLayer,
          files: files,
          ai: ai,
        ),
        size: const Size(1200, 900),
      );
      expect(find.text('共 4 个知识点'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-MATH-7-ADD')), findsOneWidget);
      expect(find.byKey(const ValueKey('study-chapter-picker')), findsNothing);
      expect(find.byKey(const ValueKey('chapter-all')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chapter-第一章 有理数/1.2 乘法')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('chapter-第一章 有理数/1.2 乘法')));
      await tester.pumpAndSettle();
      expect(find.text('找到 1 个知识点（共 4 个）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-MATH-7-MUL')), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-MATH-7-ADD')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('study-clear-filters')));
      await tester.pumpAndSettle();
      expect(find.text('共 4 个知识点'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('study-knowledge-search')),
        '函数',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('找到 1 个知识点（共 4 个）'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-kp-MATH-8-FUNC')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('study-clear-filters')));
      await tester.pumpAndSettle();
      expect(find.text('共 4 个知识点'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-grade-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('八年级').last);
      await tester.pumpAndSettle();
      expect(find.text('找到 2 个知识点（共 4 个）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-MATH-7-ADD')), findsNothing);
      expect(
        find.byKey(const ValueKey('study-kp-PHYS-8-FORCE')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('study-subject-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('物理').last);
      await tester.pumpAndSettle();
      expect(find.text('找到 1 个知识点（共 4 个）'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-kp-PHYS-8-FORCE')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('study-clear-filters')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-kp-MATH-8-FUNC')));
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsOneWidget);
      expect(find.text('一次函数'), findsOneWidget);
      expect(find.text('知识点内容'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('共 4 个知识点'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow layout opens the chapter sheet and filters from it', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      KnowledgeListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
      size: const Size(390, 844),
    );
    expect(find.byKey(const ValueKey('study-chapter-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('chapter-all')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('study-chapter-picker')));
    await tester.pumpAndSettle();
    expect(find.text('按章节浏览'), findsOneWidget);
    expect(find.byKey(const ValueKey('chapter-all')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chapter-第一章 有理数/1.1 加法')));
    await tester.pumpAndSettle();
    expect(find.text('按章节浏览'), findsNothing);
    expect(find.text('找到 1 个知识点（共 4 个）'), findsOneWidget);
    expect(find.byKey(const ValueKey('study-kp-MATH-7-ADD')), findsOneWidget);
    expect(find.textContaining('章节：第一章 有理数'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('list toolbar imports with preview and exports updated data', (
    tester,
  ) async {
    await pumpStudyApp(
      tester,
      KnowledgeListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
      size: const Size(390, 844),
    );
    expect(find.text('共 4 个知识点'), findsOneWidget);

    files.pickedFile = PickedStudyFile(
      name: 'valid-knowledge-base.json',
      bytes: exampleBytes('valid-knowledge-base.json'),
    );
    await tester.tap(find.byKey(const ValueKey('study-knowledge-import')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('study-knowledge-import-json-option')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('study-knowledge-import-ai-option')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('study-knowledge-import-json-option')),
    );
    await tester.pumpAndSettle();
    expect(find.text('导入预览'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('共 6 个知识点'), findsOneWidget);
    expect(find.textContaining('已导入知识库：新增 2 个知识点'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('study-knowledge-export')));
    await tester.pumpAndSettle();
    expect(files.saveCalls, 1);
    final exported =
        jsonDecode(utf8.decode(files.savedBytes!)) as Map<String, dynamic>;
    expect(exported['type'], 'knowledge_base');
    expect(exported['knowledge_points'], hasLength(6));
    expect(find.textContaining('知识库 JSON 已导出'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('knowledge list import menu opens the AI import wizard', (
    tester,
  ) async {
    files.pickedDocument = PickedStudyFile(
      name: 'handout.pdf',
      bytes: Uint8List(0),
    );
    await pumpStudyApp(
      tester,
      KnowledgeListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
      size: const Size(390, 844),
    );
    await tester.tap(find.byKey(const ValueKey('study-knowledge-import')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('study-knowledge-import-ai-option')),
    );
    await tester.pumpAndSettle();
    expect(files.pickDocumentCalls, 1);
    expect(find.text('AI 整理导入'), findsOneWidget);
    expect(find.text('上传教材、讲义或笔记，由 AI 整理成知识点'), findsOneWidget);
    expect(find.textContaining('不支持图片与文档整理'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('knowledge list AI import previews and imports knowledge points', (
    tester,
  ) async {
    final store = FakeStudyAiConfigStore(
      config: const StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-vision',
        apiKey: 'test-placeholder-list-key',
      ),
    );
    final vision = FakeStudyAiVisionClient(
      responses: [
        jsonEncode({
          'document_title': '七年级数学讲义',
          'grade': '七年级',
          'subject': '数学',
          'textbook_version': '人教版',
          'volume': '上册',
          'knowledge_points': [
            {
              'title': '数轴',
              'chapter_path': ['第一章 有理数', '1.1 正数和负数'],
              'summary': '理解数轴的三要素。',
              'content': '规定了原点、正方向和单位长度的直线叫数轴。',
              'keywords': ['数轴', '原点'],
              'difficulty': 1,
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
      name: '讲义.txt',
      bytes: Uint8List.fromList(utf8.encode('规定了原点、正方向和单位长度的直线叫数轴。')),
    );
    await pumpStudyApp(
      tester,
      KnowledgeListPage(
        dataLayer: harness.dataLayer,
        files: files,
        ai: visionAi,
      ),
      size: const Size(390, 844),
    );
    await tester.tap(find.byKey(const ValueKey('study-knowledge-import')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('study-knowledge-import-ai-option')),
    );
    final previewFinder = find.text('导入预览');
    for (var i = 0; i < 60 && previewFinder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(vision.calls, 1);
    expect(vision.usedImages, [false]);
    expect(previewFinder, findsOneWidget);
    expect(find.text('知识点总数'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('共 5 个知识点'), findsOneWidget);
    expect(find.textContaining('已导入知识库：新增 1 个知识点'), findsOneWidget);
    final stored = await harness.dataLayer.repository.getAllKnowledgePoints();
    final imported = stored.where((point) => point.title == '数轴').single;
    expect(imported.grade, '七年级');
    expect(imported.subject, '数学');
    expect(imported.textbookVersion, '人教版');
    expect(imported.volume, '上册');
    expect(imported.chapterPath, ['第一章 有理数', '1.1 正数和负数']);
    expect(imported.summary, '理解数轴的三要素。');
    expect(imported.keywords, ['数轴', '原点']);
    expect(imported.difficulty, 1);
    expect(imported.source, '讲义.txt · 第 1 段');
    expect(tester.takeException(), isNull);
  });
}
