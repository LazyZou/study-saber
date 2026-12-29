import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/knowledge/knowledge_import_preview_page.dart';
import 'package:study_core/study_core.dart';

import 'study_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;

  setUp(() async {
    harness = await createStudyUiHarness();
  });

  tearDown(() async {
    await harness.dispose();
  });

  Future<void> openPreview(
    WidgetTester tester,
    StudyImportPlan plan,
    void Function(StudyImportResult? result) onResult,
  ) async {
    await pumpStudyApp(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              key: const ValueKey('open-preview'),
              onPressed: () async {
                final result = await Navigator.of(context)
                    .push<StudyImportResult>(
                      MaterialPageRoute<StudyImportResult>(
                        builder: (_) => KnowledgeImportPreviewPage(
                          dataLayer: harness.dataLayer,
                          plan: plan,
                        ),
                      ),
                    );
                onResult(result);
              },
              child: const Text('打开预览'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-preview')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'valid knowledge preview shows counts and applies transactionally',
    (tester) async {
      final plan = await harness.dataLayer.formats.prepare(
        exampleBytes('valid-knowledge-base.json'),
        sourceName: 'valid-knowledge-base.json',
      );
      StudyImportResult? applied;
      var returned = false;
      await openPreview(tester, plan, (result) {
        applied = result;
        returned = true;
      });
      expect(find.text('导入预览'), findsOneWidget);
      expect(find.text('知识库'), findsOneWidget);
      expect(find.text('可导入'), findsOneWidget);
      expect(find.text('valid-knowledge-base.json'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-import-editors')),
        findsOneWidget,
      );
      for (final label in [
        '知识点总数',
        '新增知识点',
        '更新知识点',
        '附件总数',
        '新增附件',
        '更新附件',
        '未知引用',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('study-import-confirm')),
      );
      expect(confirm.onPressed, isNotNull);
      expect(await harness.dataLayer.repository.countKnowledgePoints(), 0);

      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(returned, isTrue);
      expect(applied, isNotNull);
      expect(applied!.preview.counts.newKnowledgePoints, 2);
      expect(applied!.preview.counts.updatedKnowledgePoints, 0);
      expect(await harness.dataLayer.repository.countKnowledgePoints(), 2);
      expect(find.text('打开预览'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    're-importing shows updated counts and keeps record count stable',
    (tester) async {
      await harness.dataLayer.formats.importBytes(
        exampleBytes('valid-knowledge-base.json'),
      );
      final plan = await harness.dataLayer.formats.prepare(
        exampleBytes('valid-knowledge-base.json'),
        sourceName: 'reimport.json',
      );
      expect(plan.preview.counts.newKnowledgePoints, 0);
      expect(plan.preview.counts.updatedKnowledgePoints, 2);
      StudyImportResult? applied;
      await openPreview(tester, plan, (result) => applied = result);
      expect(find.text('reimport.json'), findsOneWidget);
      expect(find.text('可导入'), findsOneWidget);
      expect(find.text('知识点总数'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(applied, isNotNull);
      expect(applied!.preview.counts.updatedKnowledgePoints, 2);
      expect(await harness.dataLayer.repository.countKnowledgePoints(), 2);
    },
  );

  testWidgets('invalid JSON shows paths and errors with confirm disabled', (
    tester,
  ) async {
    final plan = await harness.dataLayer.formats.prepare(
      exampleBytes('invalid-missing-required.json'),
      sourceName: 'invalid-missing-required.json',
    );
    expect(plan.preview.valid, isFalse);
    StudyImportResult? applied;
    var returned = false;
    await openPreview(tester, plan, (result) {
      applied = result;
      returned = true;
    });
    expect(find.text('校验失败'), findsOneWidget);
    expect(find.text('文件未通过校验，不会写入任何数据'), findsOneWidget);
    expect(find.textContaining('错误（'), findsOneWidget);
    expect(find.text('\$.knowledge_points[0].title'), findsOneWidget);
    final confirm = tester.widget<FilledButton>(
      find.byKey(const ValueKey('study-import-confirm')),
    );
    expect(confirm.onPressed, isNull);
    expect(await harness.dataLayer.repository.countKnowledgePoints(), 0);

    await tester.tap(find.byKey(const ValueKey('study-import-cancel')));
    await tester.pumpAndSettle();
    expect(returned, isTrue);
    expect(applied, isNull);
    expect(await harness.dataLayer.repository.countKnowledgePoints(), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'valid question bank previews counts and applies transactionally',
    (tester) async {
      final plan = await harness.dataLayer.formats.prepare(
        questionBankBytes(
          [
            {'id': 'P-TEST', 'title': '测试试卷', 'grade': '七年级', 'subject': '数学'},
          ],
          [
            {
              'id': 'Q-TEST-1',
              'paper_id': 'P-TEST',
              'type': 'single_choice',
              'stem': '测试题目一',
              'options': [
                {'label': 'A', 'text': '1'},
                {'label': 'B', 'text': '2'},
              ],
              'answer': 'A',
            },
            {
              'id': 'Q-TEST-2',
              'paper_id': 'P-TEST',
              'type': 'true_false',
              'stem': '测试题目二',
              'answer': 'true',
            },
          ],
        ),
        sourceName: 'question-bank-no-assets.json',
      );
      expect(plan.preview.valid, isTrue);
      expect(plan.preview.type, StudyDocumentType.questionBank);
      StudyImportResult? applied;
      var returned = false;
      await openPreview(tester, plan, (result) {
        applied = result;
        returned = true;
      });
      expect(find.text('题库'), findsOneWidget);
      expect(find.text('可导入'), findsOneWidget);
      expect(find.text('试卷总数'), findsOneWidget);
      expect(find.text('题目总数'), findsOneWidget);
      expect(find.text('新增题目'), findsOneWidget);
      expect(find.text('更新题目'), findsOneWidget);
      expect(find.byKey(const ValueKey('study-import-editors')), findsNothing);
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('study-import-confirm')),
      );
      expect(confirm.onPressed, isNotNull);
      expect(await harness.dataLayer.repository.countQuestions(), 0);

      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(returned, isTrue);
      expect(applied, isNotNull);
      expect(applied!.preview.type, StudyDocumentType.questionBank);
      expect(applied!.preview.counts.newQuestions, 2);
      expect(applied!.preview.counts.newPapers, 1);
      expect(await harness.dataLayer.repository.countQuestions(), 2);
      expect(await harness.dataLayer.repository.countPapers(), 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'knowledge preview edits title, grade and subject before applying',
    (tester) async {
      final plan = await harness.dataLayer.formats.prepare(
        knowledgeBaseBytes([
          makeKnowledgePoint(
            id: 'KP-EDIT',
            title: '旧标题',
            grade: '七年级',
            subject: '数学',
            keywords: const ['保留关键词'],
          ),
        ]),
        sourceName: 'editable.json',
      );
      StudyImportResult? applied;
      await openPreview(tester, plan, (result) => applied = result);
      expect(
        find.byKey(const ValueKey('study-import-editors')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('study-import-edit-title-0')),
        '   ',
      );
      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('study-import-edit-error')),
        findsOneWidget,
      );
      expect(find.textContaining('标题、年级和学科都不能为空'), findsOneWidget);
      expect(applied, isNull);
      expect(await harness.dataLayer.repository.countKnowledgePoints(), 0);

      await tester.enterText(
        find.byKey(const ValueKey('study-import-edit-title-0')),
        '新标题',
      );
      await tester.enterText(
        find.byKey(const ValueKey('study-import-edit-grade-0')),
        '八年级',
      );
      await tester.enterText(
        find.byKey(const ValueKey('study-import-edit-subject-0')),
        '物理',
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('study-import-edit-error')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
      await tester.pumpAndSettle();
      expect(applied, isNotNull);
      final stored = await harness.dataLayer.repository.getKnowledgePoint(
        'KP-EDIT',
      );
      expect(stored, isNotNull);
      expect(stored!.title, '新标题');
      expect(stored.grade, '八年级');
      expect(stored.subject, '物理');
      expect(stored.keywords, ['保留关键词']);
      expect(stored.content, '这里是知识点正文。');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unknown references warn but do not block a knowledge import', (
    tester,
  ) async {
    final plan = await harness.dataLayer.formats.prepare(
      knowledgeBaseBytes([
        makeKnowledgePoint(
          id: 'KP-WARN',
          title: '带未知引用的知识点',
          relatedIds: const ['NOT-IMPORTED'],
        ),
      ]),
      sourceName: 'warning.json',
    );
    expect(plan.preview.warnings, hasLength(1));
    expect(plan.preview.unknownReferences, hasLength(1));
    StudyImportResult? applied;
    await openPreview(tester, plan, (result) => applied = result);
    expect(find.text('可导入'), findsOneWidget);
    expect(find.textContaining('警告（'), findsOneWidget);
    expect(find.text('\$.knowledge_points[0].related_ids[0]'), findsOneWidget);
    final confirm = tester.widget<FilledButton>(
      find.byKey(const ValueKey('study-import-confirm')),
    );
    expect(confirm.onPressed, isNotNull);
    expect(find.text('未找到'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('study-import-confirm')));
    await tester.pumpAndSettle();
    expect(applied, isNotNull);
    final stored = await harness.dataLayer.repository.getKnowledgePoint(
      'KP-WARN',
    );
    expect(stored!.relatedIds, ['NOT-IMPORTED']);
    expect(tester.takeException(), isNull);
  });
}
