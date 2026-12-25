import 'package:flutter_test/flutter_test.dart';
import 'package:saber/study/questions/question_list_controller.dart';
import 'package:study_core/study_core.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late QuestionListController controller;

  setUp(() async {
    harness = await createStudyUiHarness();
    await importKnowledgePoints(harness.dataLayer, [
      makeKnowledgePoint(
        id: 'KP-ALG',
        title: '有理数加法',
        keywords: const ['加法', '有理数'],
      ),
      makeKnowledgePoint(id: 'KP-GEO', title: '几何图形'),
      makeKnowledgePoint(
        id: 'KP-FUNC',
        grade: '八年级',
        title: '一次函数',
        keywords: const ['函数', '斜率'],
      ),
      makeKnowledgePoint(
        id: 'KP-FORCE',
        grade: '八年级',
        subject: '物理',
        title: '力的概念',
        keywords: const ['力'],
      ),
    ]);
    final qb = await harness.dataLayer.formats.importBytes(
      questionBankBytes(
        [
          makePaper(id: 'P7', title: '七年级数学期中', grade: '七年级', subject: '数学'),
          makePaper(id: 'P8', title: '八年级数学测验', grade: '八年级', subject: '数学'),
          makePaper(id: 'P8P', title: '八年级物理测验', grade: '八年级', subject: '物理'),
        ],
        [
          makeQuestion(
            id: 'Q7-1',
            paperId: 'P7',
            order: 1,
            stem: r'有理数加法：计算 $(-3)+5$ 的结果。',
            options: const [
              {'label': 'A', 'text': '-8'},
              {'label': 'B', 'text': '2'},
              {'label': 'C', 'text': '-2'},
              {'label': 'D', 'text': '8'},
            ],
            answer: 'B',
            explanation: '取绝对值较大的加数的符号。',
            knowledgePointIds: const ['KP-ALG'],
            difficulty: 2,
            score: 4,
          ),
          makeQuestion(
            id: 'Q7-2',
            paperId: 'P7',
            type: 'true_false',
            order: 2,
            stem: '零是自然数。',
            answer: 'true',
            knowledgePointIds: const ['KP-GEO'],
          ),
          makeQuestion(
            id: 'Q8-1',
            paperId: 'P8',
            type: 'calculation',
            order: 1,
            stem: '求一次函数 y=2x+1 的斜率。',
            answer: '2',
            explanation: '斜率为 x 的系数。',
            knowledgePointIds: const ['KP-FUNC'],
            personal: {
              'links': [
                {
                  'knowledge_point_id': 'KP-ALG',
                  'source': 'manual',
                  'status': 'confirmed',
                  'created_at': '2026-12-25T00:00:00Z',
                },
              ],
              'ai_generations': [
                {
                  'id': 'AI-Q8-1-OLD',
                  'model': 'test-model',
                  'prompt_version': '1',
                  'generated_at': '2026-12-25T00:00:00Z',
                  'raw_response': '{}',
                  'answer': '2',
                  'explanation_markdown': 'AI 解析',
                  'suggested_links': <Map<String, dynamic>>[],
                  'insufficient_basis': false,
                  'adopted': true,
                },
              ],
            },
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
            knowledgePointIds: const ['KP-FORCE'],
          ),
        ],
      ),
      sourceName: 'question-bank-fixture.json',
    );
    expect(qb.preview.canImport, isTrue, reason: '${qb.preview.errors}');
    controller = QuestionListController(harness.dataLayer.repository);
  });

  tearDown(() async {
    controller.dispose();
    await harness.dispose();
  });

  test(
    'loads papers/questions and exposes facets plus AI badge data',
    () async {
      await controller.load();
      expect(controller.loading, isFalse);
      expect(controller.error, isNull);
      expect(controller.totalCount, 4);
      expect(controller.filteredCount, 4);
      expect(controller.papers.map((paper) => paper.id), ['P7', 'P8', 'P8P']);
      expect(controller.grades, containsAll(['七年级', '八年级']));
      expect(controller.subjects, containsAll(['数学', '物理']));
      expect(controller.questionTypes, [
        StudyQuestionType.singleChoice,
        StudyQuestionType.multipleChoice,
        StudyQuestionType.trueFalse,
        StudyQuestionType.calculation,
      ]);
      expect(
        controller.paperForQuestion(controller.allQuestions.first)?.title,
        '七年级数学期中',
      );
      final augmented = controller.allQuestions.firstWhere(
        (q) => q.id == 'Q8-1',
      );
      expect(controller.hasAiExplanation(augmented), isTrue);
      expect(
        controller.hasAiExplanation(
          controller.allQuestions.firstWhere((q) => q.id == 'Q7-1'),
        ),
        isFalse,
      );
    },
  );

  test('filters by grade, subject, paper, type and full-text search', () async {
    await controller.load();
    controller.setGrade('八年级');
    expect(controller.visibleQuestions.map((q) => q.id), ['Q8-1', 'Q8-2']);
    controller.setSubject('数学');
    expect(controller.visibleQuestions.single.id, 'Q8-1');
    controller.setPaperId('P8');
    expect(controller.visibleQuestions.single.id, 'Q8-1');

    controller.clearFilters();
    expect(controller.filteredCount, 4);
    controller.setPaperId('P7');
    expect(controller.visibleQuestions.map((q) => q.id), ['Q7-1', 'Q7-2']);
    controller.setQuestionType(StudyQuestionType.calculation);
    expect(controller.filteredCount, 0);
    controller.setQuestionType(StudyQuestionType.trueFalse);
    expect(controller.visibleQuestions.single.id, 'Q7-2');

    controller.clearFilters();
    controller.setQuery('加法');
    expect(controller.visibleQuestions.single.id, 'Q7-1');
    controller.setQuery('y=2x+1');
    expect(controller.visibleQuestions.single.id, 'Q8-1');
    controller.setQuery('Q7-2');
    expect(controller.visibleQuestions.single.id, 'Q7-2');
    controller.setQuery('不存在');
    expect(controller.filteredCount, 0);
    controller.clearFilters();
    expect(controller.hasActiveFilters, isFalse);
    expect(controller.filteredCount, 4);
  });

  test('stale paper and type filters are cleared on reload', () async {
    await controller.load();
    controller.setPaperId('P7');
    controller.setQuestionType(StudyQuestionType.trueFalse);
    controller.setGrade('七年级');
    expect(controller.filteredCount, 1);
    await controller.load();
    expect(controller.filteredCount, 1);
    expect(controller.paperId, 'P7');
    expect(controller.questionType, StudyQuestionType.trueFalse);
  });
}
