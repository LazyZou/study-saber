import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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

  setUp(() async {
    harness = await createStudyUiHarness();
    files = FakeStudyFileService();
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
        KnowledgeListPage(dataLayer: harness.dataLayer, files: files),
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
      KnowledgeListPage(dataLayer: harness.dataLayer, files: files),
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
      KnowledgeListPage(dataLayer: harness.dataLayer, files: files),
      size: const Size(390, 844),
    );
    expect(find.text('共 4 个知识点'), findsOneWidget);

    files.pickedFile = PickedStudyFile(
      name: 'valid-knowledge-base.json',
      bytes: exampleBytes('valid-knowledge-base.json'),
    );
    await tester.tap(find.byKey(const ValueKey('study-knowledge-import')));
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
}
