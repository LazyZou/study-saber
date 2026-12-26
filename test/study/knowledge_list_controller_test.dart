import 'package:flutter_test/flutter_test.dart';
import 'package:saber/study/knowledge/knowledge_list_controller.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late KnowledgeListController controller;

  setUp(() async {
    harness = await createStudyUiHarness();
    await importKnowledgePoints(harness.dataLayer, [
      makeKnowledgePoint(
        id: 'MATH-7-ADD',
        grade: '七年级',
        subject: '数学',
        chapterPath: const ['第一章 有理数', '1.1 加法'],
        title: '有理数的加法',
        summary: '掌握加法法则。',
        content: '同号相加，异号相减。Linear algebra basics.',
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
        keywords: const ['有理数', '乘法'],
        difficulty: 3,
      ),
      makeKnowledgePoint(
        id: 'MATH-8-FUNC',
        grade: '八年级',
        subject: '数学',
        chapterPath: const ['第二章 函数'],
        title: '一次函数',
        summary: '理解斜率与截距。',
        content: r'$y=kx+b$ 的图象是一条直线。',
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
      makeKnowledgePoint(
        id: 'CHEM-9-ATOM',
        grade: '九年级',
        subject: '化学',
        title: '原子的结构',
        content: '原子由原子核和核外电子构成。',
        keywords: const ['原子'],
        difficulty: 2,
      ),
    ]);
    controller = KnowledgeListController(harness.dataLayer.repository);
  });

  tearDown(() async {
    controller.dispose();
    await harness.dispose();
  });

  test('loads bounded repository pages, facets and chapter counts', () async {
    expect(controller.loading, isTrue);
    await controller.load();
    expect(controller.loading, isFalse);
    expect(controller.error, isNull);
    expect(controller.totalCount, 5);
    expect(controller.filteredCount, 5);
    expect(controller.grades, containsAll(['七年级', '八年级', '九年级']));
    expect(controller.subjects, containsAll(['数学', '物理', '化学']));
    expect(controller.uncategorizedCount, 1);
    expect(controller.chapters.map((node) => node.label), [
      '第一章 有理数',
      '第二章 函数',
      '第一章 力',
    ]);
    final rationals = controller.chapters.first;
    expect(rationals.count, 2);
    expect(rationals.children.map((node) => node.label), ['1.1 加法', '1.2 乘法']);
    expect(rationals.children.map((node) => node.count), [1, 1]);
  });

  test('filters by grade, subject, chapter and full-text search', () async {
    await controller.load();
    controller.setGrade('八年级');
    expect(controller.visiblePoints.map((point) => point.id), [
      'MATH-8-FUNC',
      'PHYS-8-FORCE',
    ]);
    expect(controller.baseCount, 2);
    expect(controller.uncategorizedCount, 0);

    controller.setSubject('数学');
    expect(controller.filteredCount, 1);
    expect(controller.visiblePoints.single.title, '一次函数');

    controller.setChapterPath(const ['第二章 函数']);
    expect(controller.filteredCount, 1);
    controller.setQuery('不存在的内容');
    expect(controller.filteredCount, 0);
    controller.setQuery('斜率');
    expect(controller.filteredCount, 1);

    controller.setQuery('');
    controller.setGrade('七年级');
    expect(controller.selectedChapterPath, isNull);
    expect(controller.filteredCount, 2);
    controller.setChapterPath(const ['第一章 有理数', '1.2 乘法']);
    expect(controller.visiblePoints.single.id, 'MATH-7-MUL');
    controller.setQuery('负负得正');
    expect(controller.visiblePoints.single.id, 'MATH-7-MUL');

    controller.setChapterPath(null);
    controller.setQuery('linear');
    expect(controller.visiblePoints.single.id, 'MATH-7-ADD');
    controller.setQuery('加法');
    expect(controller.visiblePoints.single.id, 'MATH-7-ADD');
    controller.setQuery('乘法');
    expect(controller.visiblePoints.single.id, 'MATH-7-MUL');

    controller.clearFilters();
    expect(controller.hasActiveFilters, isFalse);
    expect(controller.filteredCount, 5);
    expect(controller.chapterLabel, '全部章节');
  });

  test(
    'browses uncategorized points and resets stale chapter filters',
    () async {
      await controller.load();
      controller.setChapterPath(const []);
      expect(controller.chapterLabel, '未分章节');
      expect(controller.visiblePoints.single.id, 'CHEM-9-ATOM');

      controller.setGrade('七年级');
      expect(controller.selectedChapterPath, isNull);
      expect(controller.chapterLabel, '全部章节');
      expect(controller.visiblePoints.length, 2);

      controller.setChapterPath(const ['不存在的章节']);
      expect(controller.filteredCount, 0);
      controller.setSubject('物理');
      expect(controller.selectedChapterPath, isNull);
      expect(controller.filteredCount, 0);
    },
  );

  test(
    'filters by multiple difficulties, unmarked difficulty and key flag',
    () async {
      await importKnowledgePoints(harness.dataLayer, [
        makeKnowledgePoint(
          id: 'MATH-7-UNMARKED',
          grade: '七年级',
          subject: '数学',
          title: '未标注难度的知识点',
          content: '用于验证未标记难度筛选。',
        ),
      ]);
      await controller.load();
      expect(controller.totalCount, 6);
      expect(controller.hasDifficultyFilter, isFalse);
      expect(controller.difficultyLabel, '全部难度');

      controller.toggleDifficulty(3);
      expect(controller.hasDifficultyFilter, isTrue);
      expect(controller.difficultyLabel, '3 级');
      expect(controller.visiblePoints.map((point) => point.id), [
        'MATH-7-MUL',
        'MATH-8-FUNC',
      ]);

      controller.setIncludeUnmarkedDifficulty(true);
      expect(controller.difficultyLabel, '3 级、未标记');
      expect(
        controller.visiblePoints.map((point) => point.id),
        unorderedEquals(['MATH-7-MUL', 'MATH-8-FUNC', 'MATH-7-UNMARKED']),
      );

      controller.toggleDifficulty(1);
      expect(controller.visiblePoints.map((point) => point.id).toSet(), {
        'MATH-7-MUL',
        'MATH-8-FUNC',
        'MATH-7-UNMARKED',
        'PHYS-8-FORCE',
      });

      controller.setOnlyKey(true);
      expect(controller.hasActiveFilters, isTrue);
      expect(controller.visiblePoints, isEmpty);
      expect(await controller.toggleKey('MATH-7-MUL'), isTrue);
      expect(controller.isKey('MATH-7-MUL'), isTrue);
      expect(controller.visiblePoints.single.id, 'MATH-7-MUL');

      await controller.load();
      expect(controller.isKey('MATH-7-MUL'), isTrue);
      expect(controller.onlyKey, isTrue);
      expect(controller.selectedDifficulties, {1, 3});
      expect(controller.includeUnmarkedDifficulty, isTrue);
      expect(controller.visiblePoints.single.id, 'MATH-7-MUL');

      expect(await controller.toggleKey('MATH-7-MUL'), isFalse);
      expect(controller.isKey('MATH-7-MUL'), isFalse);
      expect(controller.visiblePoints, isEmpty);

      controller.clearFilters();
      expect(controller.hasActiveFilters, isFalse);
      expect(controller.onlyKey, isFalse);
      expect(controller.hasDifficultyFilter, isFalse);
      expect(controller.filteredCount, 6);

      expect(() => controller.toggleDifficulty(0), throwsArgumentError);
      await expectLater(
        controller.toggleKey('NOT-EXIST'),
        throwsA(isA<StateError>()),
      );
    },
  );
}
