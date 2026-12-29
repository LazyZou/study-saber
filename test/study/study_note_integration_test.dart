import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/knowledge/knowledge_list_page.dart';
import 'package:saber/study/notes/study_note_builder.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/notes/study_note_link_service.dart';
import 'package:saber/study/notes/study_note_links_page.dart';
import 'package:saber/study/notes/study_note_picker_controller.dart';
import 'package:saber/study/notes/study_note_picker_page.dart';
import 'package:saber/study/notes/study_related_notes_card.dart';
import 'package:saber/study/questions/question_list_page.dart';
import 'package:saber/study/study_home.dart';
import 'package:study_core/study_core.dart';

import 'study_note_test_support.dart';
import 'study_test_harness.dart';

class _GeneratedEditorProbe {
  const _GeneratedEditorProbe(this.notePath);
  final String notePath;

  @override
  String toString() => 'EDITOR:$notePath';
}

/// Pumps a tiny GoRouter host so generated-reference actions can navigate to
/// `/edit?path=...` without starting the real heavy editor.
Future<GoRouter> _pumpRoutedApp(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(1000, 1400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => home),
      GoRoute(
        path: RoutePaths.edit,
        builder: (context, state) => Scaffold(
          body: Center(
            child: Text(
              _GeneratedEditorProbe(state.uri.queryParameters['path'] ?? '')
                  .toString(),
            ),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      theme: ThemeData(useMaterial3: true),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

class _PickerHost extends StatefulWidget {
  const _PickerHost({required this.repository, required this.onPicked});

  final StudyRepository repository;
  final ValueChanged<StudyNotePickerSelection?> onPicked;

  @override
  State<_PickerHost> createState() => _PickerHostState();
}

class _PickerHostState extends State<_PickerHost> {
  Future<void> _open() async {
    final result = await Navigator.of(context).push<StudyNotePickerSelection>(
      MaterialPageRoute(
        builder: (_) => StudyNoteReferencePickerPage(
          repository: widget.repository,
          showTitleField: true,
          confirmLabel: '生成笔记',
        ),
      ),
    );
    widget.onPicked(result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          key: const ValueKey('open-picker'),
          onPressed: _open,
          child: const Text('打开选择器'),
        ),
      ),
    );
  }
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 60,
}) async {
  for (var i = 0; i < maxPumps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('Timed out waiting for $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late Directory tempDir;
  late KnowledgePoint kpA;

  setUpAll(() {
    FlavorConfig.setup();
  });

  setUp(() async {
    harness = await createStudyUiHarness();
    tempDir = await Directory.systemTemp.createTemp('saber_study_note_ui_');
    FileManager.documentsDirectory = tempDir.path;
    StudyNoteLinkService.testInstance = StudyNoteLinkService.withRepository(
      harness.dataLayer.repository,
    );
    await importKnowledgePoints(harness.dataLayer, [
      makeKnowledgePoint(
        id: 'KP-A',
        title: '有理数的加法',
        summary: '掌握加法法则。',
        content: r'同号相加，取相同的符号，并把绝对值相加。例如 $(-2)+(-3)=-5$。',
        chapterPath: const ['第一章 有理数'],
        keywords: const ['加法'],
      ),
      makeKnowledgePoint(
        id: 'KP-B',
        title: '有理数的乘法',
        summary: '负负得正。',
        content: '两数相乘，同号得正，异号得负。',
        chapterPath: const ['第一章 有理数'],
        keywords: const ['乘法'],
      ),
    ]);
    final questionImport = await harness.dataLayer.formats.importBytes(
      questionBankBytes(
        [makePaper(id: 'P-UI', title: 'UI 测试卷')],
        [
          makeQuestion(
            id: 'Q-UI',
            paperId: 'P-UI',
            order: 1,
            stem: r'计算 $(-2)+(-3)$。',
            options: const [
              {'label': 'A', 'text': '-5'},
              {'label': 'B', 'text': '5'},
            ],
            answer: 'A',
            explanation: '原解析：同号相加。',
            personal: {
              'links': [
                {
                  'knowledge_point_id': 'KP-A',
                  'source': 'ai',
                  'status': 'suggested',
                  'reason': 'AI_UI_SECRET',
                  'confidence': 0.9,
                  'created_at': '2026-12-25T00:00:00Z',
                },
              ],
            },
          ),
        ],
      ),
      sourceName: 'ui-note-source.json',
    );
    expect(questionImport.preview.canImport, isTrue);
    kpA = (await harness.dataLayer.repository.getKnowledgePoint('KP-A'))!;
  });

  tearDown(() async {
    StudyNoteLinkService.testInstance = null;
    await harness.dispose();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  StudyNoteGenerator memoryGenerator(
    TestMemoryNoteWriter writer,
    TestFormulaRenderer renderer,
  ) {
    return StudyNoteGenerator(
      pageBuilder: StudyNotePageBuilder(formulaRenderer: renderer),
      writer: writer,
    );
  }

  StudyAiDependencies fakeAi() {
    final store = FakeStudyAiConfigStore();
    return StudyAiDependencies(
      store: store,
      service: StudyAiService(store: store, client: FakeStudyAiClient()),
    );
  }

  test(
    'picker controller preserves mixed selection order, searches and clears',
    () async {
      final controller = StudyNotePickerController(
        harness.dataLayer.repository,
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.knowledgePointCount, 2);
      expect(controller.questionCount, 1);

      controller.toggle(StudyNoteItemType.question, 'Q-UI');
      controller.toggle(StudyNoteItemType.knowledgePoint, 'KP-A');
      controller.toggle(StudyNoteItemType.knowledgePoint, 'KP-B');
      expect(controller.selected.map((item) => item.itemId), [
        'Q-UI',
        'KP-A',
        'KP-B',
      ]);
      expect(controller.selectedQuestionCount, 1);
      expect(controller.selectedKnowledgePointCount, 2);

      controller.setQuery('乘法');
      expect(controller.visibleKnowledgePoints.map((p) => p.id), ['KP-B']);
      expect(controller.visibleQuestions, isEmpty);
      controller.addAllVisibleKnowledgePoints();
      expect(controller.selectedCount, 3);
      controller.toggle(StudyNoteItemType.knowledgePoint, 'KP-A');
      expect(controller.selected.map((item) => item.itemId), ['Q-UI', 'KP-B']);

      controller.setQuery('UI 测试卷');
      expect(controller.visibleQuestions.map((q) => q.id), ['Q-UI']);
      controller.setQuery('同号相加');
      expect(controller.visibleQuestions.map((q) => q.id), ['Q-UI']);
      controller.setQuery('不存在的内容');
      expect(controller.visibleKnowledgePoints, isEmpty);
      expect(controller.visibleQuestions, isEmpty);
      controller.clearSelection();
      expect(controller.selected, isEmpty);
    },
  );

  testWidgets('mixed picker returns selected items, title and answer option', (
    tester,
  ) async {
    StudyNotePickerSelection? picked;
    await _pumpRoutedApp(
      tester,
      _PickerHost(
        repository: harness.dataLayer.repository,
        onPicked: (value) => picked = value,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-picker')));
    await tester.pumpAndSettle();
    expect(find.text('选择学习库内容'), findsOneWidget);
    final confirmBefore = tester.widget<FilledButton>(
      find.byKey(const ValueKey('study-note-confirm')),
    );
    expect(confirmBefore.onPressed, isNull);
    expect(find.text('已选 0 项（知识点 0 · 题目 0）'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('study-note-picker-kp-KP-A')));
    await tester.pump();
    expect(find.text('已选 1 项（知识点 1 · 题目 0）'), findsOneWidget);
    await tester.tap(find.text('题目（1）'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('study-note-picker-question-Q-UI')),
    );
    await tester.pump();
    expect(find.text('已选 2 项（知识点 1 · 题目 1）'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('study-note-title')),
      '我的 UI 笔记',
    );
    await tester.tap(find.byKey(const ValueKey('study-note-include-answers')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('study-note-confirm')));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.title, '我的 UI 笔记');
    expect(picked!.includeAnswers, isFalse);
    expect(picked!.items.map((item) => item.itemId), ['KP-A', 'Q-UI']);
    expect(find.text('选择学习库内容'), findsNothing);

    // Reopen to verify clear and keyboard search filter.
    await tester.tap(find.byKey(const ValueKey('open-picker')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('study-note-picker-search')),
      '乘法',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('study-note-picker-kp-KP-B')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('study-note-picker-kp-KP-A')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey('study-note-picker-select-all')),
    );
    await tester.pump();
    expect(find.text('已选 1 项（知识点 1 · 题目 0）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-note-picker-clear')));
    await tester.pump();
    expect(find.text('已选 0 项（知识点 0 · 题目 0）'), findsOneWidget);
  });

  testWidgets('home mixed selection generates a note and opens it', (
    tester,
  ) async {
    final writer = TestMemoryNoteWriter();
    final renderer = TestFormulaRenderer();
    final generator = memoryGenerator(writer, renderer);
    await _pumpRoutedApp(
      tester,
      StudyHomePage(
        dataLayer: harness.dataLayer,
        files: FakeStudyFileService(),
        ai: fakeAi(),
        noteGenerator: generator,
      ),
    );
    final open = find.byKey(const ValueKey('study-generate-note'));
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('选择学习库内容'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('study-note-picker-kp-KP-A')));
    await tester.pump();
    await tester.tap(find.text('题目（1）'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('study-note-picker-question-Q-UI')),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('study-note-title')),
      '首页混合笔记',
    );
    await tester.tap(find.byKey(const ValueKey('study-note-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('EDITOR:/memory_1'), findsOneWidget);
    expect(writer.lastTitle, '首页混合笔记');
    expect(writer.written.keys, ['/memory_1']);
    final pages = writer.written['/memory_1']!;
    final text = pages
        .map((page) => page.quill.controller.document.toPlainText())
        .join('\n');
    expect(text, contains('有理数的加法'));
    expect(text, contains('题目：UI 测试卷 · 第 1 题'));
    expect(text, contains('原答案： A'));
    expect(text, isNot(contains('AI_UI_SECRET')));
    expect(renderer.requests, isNotEmpty);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final links = await harness.dataLayer.repository.getNoteLinks(
        '/memory_1',
      );
      expect(
        links.map((link) => '${link.itemType.wireName}:${link.itemId}'),
        unorderedEquals(['knowledge_point:KP-A', 'question:Q-UI']),
      );
    });
  });

  testWidgets('knowledge list multi-select generates a knowledge-only note', (
    tester,
  ) async {
    final writer = TestMemoryNoteWriter();
    final renderer = TestFormulaRenderer();
    await _pumpRoutedApp(
      tester,
      KnowledgeListPage(
        dataLayer: harness.dataLayer,
        files: FakeStudyFileService(),
        ai: fakeAi(),
        noteGenerator: memoryGenerator(writer, renderer),
      ),
      size: const Size(1200, 900),
    );
    await _pumpUntilFound(tester, find.text('共 2 个知识点'));
    await tester.tap(find.byKey(const ValueKey('study-knowledge-select-note')));
    await tester.pumpAndSettle();
    expect(find.text('选择知识点（0）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-kp-KP-B')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('study-kp-KP-A')));
    await tester.pump();
    expect(find.text('选择知识点（2）'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('study-knowledge-generate-note')),
    );
    await tester.pumpAndSettle();
    expect(find.text('生成学习笔记'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('study-note-generate-include-answers')),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const ValueKey('study-note-generate-title')),
      '知识点列表笔记',
    );
    await tester.tap(find.byKey(const ValueKey('study-note-generate-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('EDITOR:/memory_1'), findsOneWidget);
    expect(writer.lastTitle, '知识点列表笔记');
    final text = writer.written['/memory_1']!
        .map((page) => page.quill.controller.document.toPlainText())
        .join('\n');
    expect(text, contains('知识点：有理数的乘法'));
    expect(text, contains('知识点：有理数的加法'));
    expect(text.indexOf('有理数的乘法'), lessThan(text.indexOf('有理数的加法')));
    expect(text, isNot(contains('题目：UI 测试卷')));
    await tester.runAsync(() async {
      final links = await harness.dataLayer.repository.getNoteLinks(
        '/memory_1',
      );
      expect(
        links.map((link) => '${link.itemType.wireName}:${link.itemId}'),
        unorderedEquals(['knowledge_point:KP-A', 'knowledge_point:KP-B']),
      );
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('question list multi-select can omit answers and explanations', (
    tester,
  ) async {
    final writer = TestMemoryNoteWriter();
    final renderer = TestFormulaRenderer();
    await _pumpRoutedApp(
      tester,
      QuestionListPage(
        dataLayer: harness.dataLayer,
        files: FakeStudyFileService(),
        ai: fakeAi(),
        noteGenerator: memoryGenerator(writer, renderer),
      ),
      size: const Size(1200, 900),
    );
    await _pumpUntilFound(tester, find.text('共 1 道题目'));
    await tester.tap(find.byKey(const ValueKey('study-question-select-note')));
    await tester.pumpAndSettle();
    expect(find.text('选择题（0）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('study-question-Q-UI')));
    await tester.pump();
    expect(find.text('选择题（1）'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('study-question-generate-note')),
    );
    await tester.pumpAndSettle();
    expect(find.text('生成学习笔记'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('study-note-generate-include-answers')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('study-note-generate-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('EDITOR:/memory_1'), findsOneWidget);
    final text = writer.written['/memory_1']!
        .map((page) => page.quill.controller.document.toPlainText())
        .join('\n');
    expect(text, contains('题目：UI 测试卷 · 第 1 题'));
    expect(text, contains('A. -5'));
    expect(text, contains('B. 5'));
    expect(text, isNot(contains('**原答案：**')));
    expect(text, isNot(contains('原答案：')));
    expect(text, isNot(contains('原解析：')));
    expect(text, isNot(contains('AI_UI_SECRET')));
    await tester.runAsync(() async {
      final links = await harness.dataLayer.repository.getNoteLinks(
        '/memory_1',
      );
      expect(links.map((link) => '${link.itemType.wireName}:${link.itemId}'), [
        'question:Q-UI',
      ]);
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'knowledge detail lists related notes, opens them and cleans missing links',
    (tester) async {
      await tester.runAsync(() async {
        await harness.dataLayer.repository.addNoteLinks(
          '/existing-note',
          const [
            StudyNoteReference(
              itemType: StudyNoteItemType.knowledgePoint,
              itemId: 'KP-A',
            ),
          ],
        );
        await harness.dataLayer.repository.addNoteLinks('/missing-note', const [
          StudyNoteReference(
            itemType: StudyNoteItemType.knowledgePoint,
            itemId: 'KP-A',
          ),
        ]);
        await File('${tempDir.path}/existing-note.sbn2')
            .writeAsBytes([1, 2, 3]);
      });
      final router = await _pumpRoutedApp(
        tester,
        KnowledgeDetailPage(dataLayer: harness.dataLayer, knowledgePoint: kpA),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('study-related-notes-knowledge_point-KP-A')),
        findsOneWidget,
      );
      expect(find.text('关联笔记（2）'), findsOneWidget);
      expect(find.text('existing-note'), findsOneWidget);
      expect(find.text('missing-note'), findsOneWidget);
      expect(find.textContaining('笔记文件已不存在'), findsOneWidget);

      await tester.tap(find.text('existing-note'));
      await tester.pumpAndSettle();
      expect(find.text('EDITOR:/existing-note'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('关联笔记（2）'), findsOneWidget);

      await tester.tap(find.text('清理关联'));
      await tester.pumpAndSettle();
      expect(find.text('missing-note'), findsNothing);
      expect(find.text('关联笔记（1）'), findsOneWidget);
      await tester.runAsync(() async {
        final links = await harness.dataLayer.repository.getLinksForItem(
          StudyNoteItemType.knowledgePoint,
          'KP-A',
        );
        expect(links.map((link) => link.notePath), ['/existing-note']);
      });
    },
  );

  testWidgets('question detail shows related notes from question links', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await harness.dataLayer.repository.addNoteLinks('/question-note', const [
        StudyNoteReference(
          itemType: StudyNoteItemType.question,
          itemId: 'Q-UI',
        ),
      ]);
    });
    await _pumpRoutedApp(
      tester,
      StudyRelatedNotesCard(
        dataLayer: harness.dataLayer,
        itemType: StudyNoteItemType.question,
        itemId: 'Q-UI',
      ),
    );
    expect(find.text('关联笔记（1）'), findsOneWidget);
    expect(find.text('question-note'), findsOneWidget);
    expect(find.textContaining('笔记文件已不存在'), findsOneWidget);
  });

  testWidgets(
    'note editor links page opens linked knowledge points and questions',
    (tester) async {
      await tester.runAsync(() async {
        await harness.dataLayer.repository.addNoteLinks('/linked-note', const [
          StudyNoteReference(
            itemType: StudyNoteItemType.knowledgePoint,
            itemId: 'KP-A',
          ),
          StudyNoteReference(
            itemType: StudyNoteItemType.question,
            itemId: 'Q-UI',
          ),
        ]);
      });
      await _pumpRoutedApp(
        tester,
        StudyNoteLinksPage(
          notePath: '/linked-note',
          dataLayer: harness.dataLayer,
          files: FakeStudyFileService(),
          ai: fakeAi(),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('study-note-link-knowledge_point-KP-A')),
      );
      expect(find.text('学习库关联'), findsOneWidget);
      expect(find.text('笔记：/linked-note'), findsOneWidget);
      expect(find.text('有理数的加法'), findsOneWidget);
      expect(find.textContaining('计算'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-note-link-knowledge_point-KP-A')),
      );
      await tester.pumpAndSettle();
      expect(find.text('知识点详情'), findsOneWidget);
      expect(find.text('有理数的加法'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('学习库关联'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('study-note-link-question-Q-UI')),
      );
      await tester.pumpAndSettle();
      expect(find.text('题目详情'), findsOneWidget);
      expect(find.textContaining('计算'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('学习库关联'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('FileManager move/rename/delete keeps note links in sync', (
    tester,
  ) async {
    final repo = harness.dataLayer.repository;
    await tester.runAsync(() async {
      await repo.addNoteLinks('/folder/old', const [
        StudyNoteReference(
          itemType: StudyNoteItemType.question,
          itemId: 'Q-UI',
        ),
      ]);
      await Directory('${tempDir.path}/folder').create(recursive: true);
      await File('${tempDir.path}/folder/old.sbn2').writeAsBytes([1, 2, 3]);
      expect(FileManager.getFile('/folder/old.sbn2').existsSync(), isTrue);
    });

    await tester.runAsync(() async {
      await FileManager.moveFile('/folder/old.sbn2', '/folder/moved.sbn2');
    });
    expect(File('${tempDir.path}/folder/moved.sbn2').existsSync(), isTrue);
    expect(
      (await repo.getLinksForItem(
        StudyNoteItemType.question,
        'Q-UI',
      )).map((link) => link.notePath),
      ['/folder/moved'],
    );

    await tester.runAsync(() async {
      await FileManager.renameDirectory('/folder', 'renamed');
    });
    expect(File('${tempDir.path}/renamed/moved.sbn2').existsSync(), isTrue);
    expect(
      (await repo.getLinksForItem(
        StudyNoteItemType.question,
        'Q-UI',
      )).map((link) => link.notePath),
      ['/renamed/moved'],
    );

    await tester.runAsync(() async {
      await FileManager.deleteFile('/renamed/moved.sbn2', alsoUpload: false);
    });
    expect(File('${tempDir.path}/renamed/moved.sbn2').existsSync(), isFalse);
    expect(
      await repo.getLinksForItem(StudyNoteItemType.question, 'Q-UI'),
      isEmpty,
    );
  });
}
