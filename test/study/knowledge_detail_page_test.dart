import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/widgets/study_markdown.dart';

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

  Finder findLatexWidgets() => find.byWidgetPredicate(
    (widget) => widget.runtimeType.toString() == 'Math',
  );

  testWidgets(
    'detail renders metadata, markdown, LaTeX, relations and questions',
    (tester) async {
      // Imports write files and run a SQLite transaction. Prepare them
      // outside FakeAsync, like setup code in the other widget tests.
      final point = await tester.runAsync(() async {
        await harness.dataLayer.formats.importBytes(
          exampleBytes('valid-knowledge-base.json'),
          sourceName: 'valid-knowledge-base.json',
        );
        await harness.dataLayer.formats.importBytes(
          exampleBytes('valid-question-bank.json'),
          sourceName: 'valid-question-bank.json',
        );
        return harness.dataLayer.repository.getKnowledgePoint(
          'MATH-G7-UP-0201',
        );
      });
      expect(point, isNotNull);

      await pumpStudyApp(
        tester,
        KnowledgeDetailPage(
          dataLayer: harness.dataLayer,
          knowledgePoint: point!,
        ),
        size: const Size(800, 1400),
      );

      expect(find.text('有理数的加法'), findsOneWidget);
      expect(find.text('七年级'), findsOneWidget);
      expect(find.text('数学'), findsOneWidget);
      expect(find.text('人教版 · 上册'), findsOneWidget);
      expect(find.text('#有理数'), findsOneWidget);
      expect(find.text('#数轴'), findsOneWidget);
      expect(find.text('人教版七年级上册 p.18'), findsOneWidget);
      expect(find.text('关联题目（1）'), findsOneWidget);
      expect(find.byType(StudyMarkdownView), findsOneWidget);
      expect(find.byType(GptMarkdown), findsOneWidget);
      expect(findLatexWidgets(), findsWidgets);

      expect(
        find.byKey(const ValueKey('study-related-MATH-G7-UP-0103')),
        findsOneWidget,
      );
      expect(find.text('有理数及其分类'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-question-Q-2025-G7-MATH-MID-001')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('study-question-Q-2025-G7-MATH-MID-002')),
        findsNothing,
      );
      expect(find.textContaining('可导入题库 JSON，并在“题库”中查看'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-related-MATH-G7-UP-0103')),
      );
      await tester.pumpAndSettle();
      expect(find.text('有理数及其分类'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('study-markdown-MATH-G7-UP-0103')),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('有理数的加法'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'detail shows missing relation placeholders and empty questions',
    (tester) async {
      final point = await tester.runAsync(() async {
        await importKnowledgePoints(harness.dataLayer, [
          makeKnowledgePoint(
            id: 'KP-MISSING',
            title: '带缺失关联的知识点',
            prerequisiteIds: const ['ALSO-MISSING'],
            relatedIds: const ['NOT-THERE'],
            keywords: const ['公式'],
            content:
                r'### 公式示例'
                '\n\n普通文字仍应显示。\n\n'
                r'行内 $a^2+b^2=c^2$，块级：'
                '\n\n'
                r'$$e^{i\pi}+1=0$$',
          ),
        ]);
        return harness.dataLayer.repository.getKnowledgePoint('KP-MISSING');
      });
      await pumpStudyApp(
        tester,
        KnowledgeDetailPage(
          dataLayer: harness.dataLayer,
          knowledgePoint: point!,
        ),
        size: const Size(800, 1400),
      );
      expect(find.text('未找到'), findsNWidgets(2));
      expect(find.textContaining('ALSO-MISSING · 尚未导入该知识点'), findsOneWidget);
      expect(find.textContaining('NOT-THERE · 尚未导入该知识点'), findsOneWidget);
      expect(find.textContaining('暂无已确认的题目关联'), findsOneWidget);
      expect(find.text('#公式'), findsOneWidget);
      expect(findLatexWidgets(), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('malformed or unsupported LaTeX keeps the rest of the content', (
    tester,
  ) async {
    final point = await tester.runAsync(() async {
      await importKnowledgePoints(harness.dataLayer, [
        makeKnowledgePoint(
          id: 'KP-BAD-TEX',
          title: '无法解析的公式',
          content:
              r'### 标题仍可读'
              '\n\n'
              r'- 列表项 **粗体**'
              '\n\n'
              r'公式：$\frac{1}{$'
              '\n\n'
              r'$$\unknowncommand{abc}$$',
        ),
      ]);
      return harness.dataLayer.repository.getKnowledgePoint('KP-BAD-TEX');
    });
    await pumpStudyApp(
      tester,
      KnowledgeDetailPage(dataLayer: harness.dataLayer, knowledgePoint: point!),
      size: const Size(800, 1200),
    );
    expect(find.byType(GptMarkdown), findsOneWidget);
    expect(tester.takeException(), isNull);
    // The malformed formula must not prevent the rest of the content from
    // rendering; the widget must still build a non-empty tree.
    expect(find.byType(StudyMarkdownView), findsOneWidget);
    expect(find.text('无法解析的公式'), findsOneWidget);
    final renderedText = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '')
        .join('\n');
    expect(
      renderedText,
      anyOf(contains(r'\unknowncommand'), contains(r'\frac{1}{')),
    );
  });
}
