import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/knowledge/knowledge_list_page.dart';
import 'package:saber/study/questions/question_list_page.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late FakeStudyFileService files;
  late StudyAiDependencies ai;

  setUp(() async {
    harness = await createStudyUiHarness();
    files = FakeStudyFileService();
    final store = FakeStudyAiConfigStore();
    ai = StudyAiDependencies(
      store: store,
      service: StudyAiService(store: store, client: FakeStudyAiClient()),
    );
    await importKnowledgePoints(harness.dataLayer, [
      makeKnowledgePoint(
        id: 'KP-A',
        title: '有理数的加法',
        content: '同号相加。',
        difficulty: 2,
      ),
      makeKnowledgePoint(
        id: 'KP-B',
        title: '有理数的乘法',
        content: '负负得正。',
        difficulty: 3,
      ),
      makeKnowledgePoint(
        id: 'KP-C',
        title: '一次函数',
        content: '一次函数的图象是一条直线。',
        difficulty: 3,
      ),
      makeKnowledgePoint(
        id: 'KP-D',
        title: '未标注难度的知识点',
        content: '用于验证未标记难度筛选。',
      ),
    ]);
    final result = await harness.dataLayer.formats.importBytes(
      questionBankBytes(
        [makePaper(id: 'P-MANAGE', title: '管理测试卷')],
        [
          makeQuestion(
            id: 'Q-M1',
            paperId: 'P-MANAGE',
            order: 1,
            stem: '第一道测试题。',
            type: 'short_answer',
            answer: '第一题答案',
          ),
          makeQuestion(
            id: 'Q-M2',
            paperId: 'P-MANAGE',
            order: 2,
            stem: '第二道测试题。',
            type: 'short_answer',
            answer: '第二题答案',
          ),
        ],
      ),
      sourceName: 'manage-test-qb.json',
    );
    expect(
      result.preview.canImport,
      isTrue,
      reason: '${result.preview.errors}',
    );
  });

  tearDown(() async {
    await harness.dispose();
  });

  testWidgets(
    'knowledge filters: difficulty multi-select, key-only, stars and deletes',
    (tester) async {
      final repo = harness.dataLayer.repository;
      await pumpStudyApp(
        tester,
        KnowledgeListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
        size: const Size(1200, 1000),
      );
      expect(find.text('共 4 个知识点'), findsOneWidget);

      // Multi-select difficulty 3 + unmarked.
      await tester.tap(find.byKey(const ValueKey('study-difficulty-filter')));
      await tester.pumpAndSettle();
      expect(find.text('按难度筛选'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-difficulty-option-3')));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('study-difficulty-option-unmarked')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('study-difficulty-done')));
      await tester.pumpAndSettle();
      expect(find.text('找到 3 个知识点（共 4 个）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-KP-A')), findsNothing);
      expect(find.byKey(const ValueKey('study-kp-KP-B')), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-KP-C')), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-KP-D')), findsOneWidget);
      expect(find.textContaining('难度：3 级、未标记'), findsOneWidget);

      // Add difficulty 2 too: all four points match, but filters stay active.
      await tester.tap(find.byKey(const ValueKey('study-difficulty-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-difficulty-option-2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('study-difficulty-done')));
      await tester.pumpAndSettle();
      expect(find.text('找到 4 个知识点（共 4 个）'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-difficulty-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-difficulty-clear')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('study-difficulty-done')));
      await tester.pumpAndSettle();
      expect(find.text('共 4 个知识点'), findsOneWidget);

      // Card star toggles without opening the detail page.
      final starA = find.byKey(const ValueKey('study-kp-key-toggle-KP-A'));
      await tester.tap(starA);
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsNothing);
      expect(
        await tester.runAsync(() => repo.isKnowledgePointKey('KP-A')),
        isTrue,
      );
      expect(find.text('已标记为重点'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('study-key-filter')));
      await tester.pumpAndSettle();
      expect(find.text('找到 1 个知识点（共 4 个）'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-KP-A')), findsOneWidget);
      expect(find.byKey(const ValueKey('study-kp-KP-B')), findsNothing);

      // Unmark from the list while the key-only filter is active.
      await tester.tap(starA);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('study-kp-KP-A')), findsNothing);
      expect(
        await tester.runAsync(() => repo.isKnowledgePointKey('KP-A')),
        isFalse,
      );
      await tester.tap(find.byKey(const ValueKey('study-clear-filters')));
      await tester.pumpAndSettle();
      expect(find.text('共 4 个知识点'), findsOneWidget);

      // Detail star writes through and the list refreshes on return.
      await tester.tap(find.byKey(const ValueKey('study-kp-KP-B')));
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-kp-detail-key-toggle')),
      );
      await tester.pumpAndSettle();
      expect(
        await tester.runAsync(() => repo.isKnowledgePointKey('KP-B')),
        isTrue,
      );
      expect(find.byTooltip('取消重点'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('共 4 个知识点'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('study-kp-KP-B')),
          matching: find.byIcon(Icons.star_rounded),
        ),
        findsOneWidget,
      );

      // Cancel then confirm single delete from detail.
      await tester.tap(find.byKey(const ValueKey('study-kp-KP-A')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-kp-detail-delete')));
      await tester.pumpAndSettle();
      expect(find.text('删除知识点？'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-delete-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsOneWidget);
      expect(
        await tester.runAsync(() => repo.getKnowledgePoint('KP-A')),
        isNotNull,
      );
      await tester.tap(find.byKey(const ValueKey('study-kp-detail-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsNothing);
      expect(
        await tester.runAsync(() => repo.getKnowledgePoint('KP-A')),
        isNull,
      );
      expect(find.text('共 3 个知识点'), findsOneWidget);
      expect(find.text('已删除知识点'), findsOneWidget);

      // Batch delete from list selection mode.
      await tester.tap(
        find.byKey(const ValueKey('study-knowledge-select-note')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-kp-KP-C')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('study-kp-KP-D')));
      await tester.pump();
      expect(find.text('已选 2 个知识点'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-knowledge-selection-delete')),
      );
      await tester.pumpAndSettle();
      expect(find.text('删除 2 个知识点？'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-delete-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 个知识点'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-knowledge-selection-delete')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('知识库'), findsOneWidget);
      expect(find.text('共 1 个知识点'), findsOneWidget);
      expect(
        await tester.runAsync(() => repo.getAllKnowledgePoints()),
        hasLength(1),
      );
      expect(
        await tester.runAsync(() => repo.isKnowledgePointKey('KP-B')),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'question list deletes selected questions and detail deletes one',
    (tester) async {
      final repo = harness.dataLayer.repository;
      await pumpStudyApp(
        tester,
        QuestionListPage(dataLayer: harness.dataLayer, files: files, ai: ai),
        size: const Size(1200, 1000),
      );
      expect(find.text('共 2 道题目'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-question-select-note')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-question-Q-M1')));
      await tester.pump();
      expect(find.text('已选 1 道题目'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-question-selection-delete')),
      );
      await tester.pumpAndSettle();
      expect(find.text('删除题目？'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-delete-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 道题目'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-question-selection-delete')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('study-delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('题库'), findsOneWidget);
      expect(find.text('共 1 道题目'), findsOneWidget);
      expect(await tester.runAsync(() => repo.getQuestion('Q-M1')), isNull);
      expect(await tester.runAsync(() => repo.getPaper('P-MANAGE')), isNotNull);
      expect(find.text('已删除 1 道题目'), findsOneWidget);

      // Open the remaining question and delete it from the detail AppBar.
      await tester.tap(find.byKey(const ValueKey('study-question-Q-M2')));
      await tester.pumpAndSettle();
      expect(find.text('题目详情'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('study-question-detail-delete')),
      );
      await tester.pumpAndSettle();
      expect(find.text('删除题目？'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('题目详情'), findsNothing);
      expect(await tester.runAsync(() => repo.getQuestion('Q-M2')), isNull);
      expect(await tester.runAsync(() => repo.getPaper('P-MANAGE')), isNotNull);
      expect(find.text('已删除题目'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
