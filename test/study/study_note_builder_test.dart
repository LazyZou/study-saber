import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/study/notes/study_formula_renderer.dart';
import 'package:saber/study/notes/study_image_embed_builder.dart';
import 'package:saber/study/notes/study_note_builder.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/notes/study_note_insertion.dart';
import 'package:study_core/study_core.dart';

import 'study_test_harness.dart';

final Uint8List _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _FakeFormulaRenderer extends StudyFormulaRenderer {
  final List<StudyFormulaRequest> requests = [];
  Set<String> failLatex = {};

  @override
  Future<Map<String, StudyRenderedFormula?>> renderAll(
    BuildContext context,
    List<StudyFormulaRequest> requests,
  ) async {
    this.requests.addAll(requests);
    return {
      for (final request in requests)
        request.id: failLatex.contains(request.latex)
            ? null
            : StudyRenderedFormula(pngBytes: _tinyPng, width: 16, height: 16),
    };
  }
}

class _TempNoteWriter extends StudyNoteWriter {
  _TempNoteWriter(this.dir);

  final Directory dir;
  int _counter = 0;
  String? lastTitle;
  String? lastBasePath;
  bool deleted = false;

  @override
  Future<String> allocatePath(String title) async {
    lastTitle = title;
    return '/note_${++_counter}';
  }

  @override
  Future<void> writeNote({
    required String basePath,
    required List<EditorPage> pages,
  }) async {
    lastBasePath = basePath;
    final info = EditorCoreInfo.createEmpty(filePath: basePath);
    try {
      info.pages.addAll(pages);
      info.pages.add(createBlankStudyNotePage());
      info.initialPageIndex = 0;
      final (bson, assets) = info.saveToBinary(currentPageIndex: 0);
      expect(assets.isEmpty, isTrue);
      await File('${dir.path}$basePath.sbn2').writeAsBytes(bson, flush: true);
    } finally {
      info.dispose();
    }
  }

  @override
  Future<void> deleteNote(String basePath) async {
    deleted = true;
    final file = File('${dir.path}$basePath.sbn2');
    if (file.existsSync()) await file.delete();
  }

  Uint8List bytes(String basePath) =>
      File('${dir.path}$basePath.sbn2').readAsBytesSync();
}

Future<EditorCoreInfo> _loadNote(Uint8List bytes, String basePath) {
  return EditorCoreInfo.loadFromFileContents(
    bsonBytes: bytes,
    path: basePath,
    onlyFirstPage: false,
  );
}

List<Map<String, dynamic>> _queryOperations(EditorCoreInfo info) {
  final result = <Map<String, dynamic>>[];
  for (final page in info.pages) {
    final ops = page.quill.controller.document.toDelta().toJson();
    for (final op in ops) {
      result.add(Map<String, dynamic>.from(op));
    }
  }
  return result;
}

int _imageEmbedCount(EditorCoreInfo info) {
  return _queryOperations(info).where((op) {
    final insert = op['insert'];
    return insert is Map && insert.containsKey(BlockEmbed.imageType);
  }).length;
}

String _noteText(EditorCoreInfo info) {
  return info.pages
      .map((page) => page.quill.controller.document.toPlainText())
      .join('\n');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyUiHarness harness;
  late Directory tempDir;

  setUpAll(() {
    FlavorConfig.setup();
  });

  setUp(() async {
    harness = await createStudyUiHarness();
    tempDir = await Directory.systemTemp.createTemp('saber_study_note_');
  });

  tearDown(() async {
    await harness.dispose();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test(
    'sanitizeTitle removes forbidden filename characters and falls back',
    () {
      expect(
        StudyNoteMarkdownBuilder.sanitizeTitle('  我的/笔记:*?"<>|\n  '),
        '我的 笔记',
      );
      expect(StudyNoteMarkdownBuilder.sanitizeTitle(''), '学习笔记');
      expect(StudyNoteMarkdownBuilder.sanitizeTitle(' . . '), '学习笔记');
      expect(
        StudyNoteMarkdownBuilder.sanitizeTitle('x' * 100).length,
        lessThanOrEqualTo(72),
      );
    },
  );

  test('paginate keeps content in order and splits long text', () {
    final pages = StudyNoteMarkdownBuilder.paginate(
      '# 标题\n\n${'第一段内容。' * 30}\n\n## 第二节\n\n${'第二段内容。' * 30}',
      maxLines: 5,
      maxChars: 180,
    );
    expect(pages.length, greaterThan(1));
    expect(pages.join('\n\n'), contains('第一段内容。'));
    expect(pages.join('\n\n'), contains('第二段内容。'));
    expect(pages.every((page) => page.trim().isNotEmpty), isTrue);
    expect(StudyNoteMarkdownBuilder.paginate(r'$$\frac{a}{b}$$'), [
      r'$$\frac{a}{b}$$',
    ]);
  });

  testWidgets(
    'buildPages renders formulas as image embeds and keeps text editable',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(MaterialApp));
      final point = KnowledgePoint(
        id: 'KP1',
        grade: '七年级',
        subject: '数学',
        title: '一元二次方程求根公式',
        summary: r'记住公式 $x=\frac{-b\pm\sqrt{\Delta}}{2a}$。',
        content: r'''对于 $ax^2+bx+c=0$，求根公式为：

$$x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}$$

其中 $\Delta=b^2-4ac$。''',
      );
      final renderer = _FakeFormulaRenderer();
      final builder = StudyNotePageBuilder(formulaRenderer: renderer);
      final items = StudyNoteMarkdownBuilder.buildItems(
        items: const [
          StudyNoteReference(
            itemType: StudyNoteItemType.knowledgePoint,
            itemId: 'KP1',
          ),
        ],
        knowledgePoints: [point],
        questions: const [],
        papers: const [],
        includeAnswers: true,
      );
      final result = await builder.buildPages(context, items: items);
      expect(result.formulaCount, 4);
      expect(result.failedFormulas, isEmpty);
      expect(renderer.requests.map((r) => r.latex), contains('ax^2+bx+c=0'));
      expect(
        renderer.requests.where((r) => r.display).map((r) => r.latex),
        contains('x=\\frac{-b\\pm\\sqrt{b^2-4ac}}{2a}'),
      );
      final info = EditorCoreInfo.createEmpty(filePath: '/memory');
      try {
        info.pages.addAll(result.pages);
        expect(_imageEmbedCount(info), 4);
        final text = _noteText(info);
        expect(text, contains('一元二次方程求根公式'));
        expect(text, contains('记住公式'));
        expect(text, contains('求根公式为'));
        expect(text, contains('其中'));
        // The formula source itself is no longer plain text once rasterized.
        expect(text, isNot(contains('\\frac')));
      } finally {
        info.dispose();
      }
    },
  );

  testWidgets('failed formula keeps editable LaTeX fallback', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(MaterialApp));
    final point = KnowledgePoint(
      id: 'KP2',
      grade: '七年级',
      subject: '数学',
      title: '失败公式',
      content: r'正常 $x^2$ 与失败 $\badcommand$ 内容。',
    );
    final renderer = _FakeFormulaRenderer()..failLatex = {r'\badcommand'};
    final items = StudyNoteMarkdownBuilder.buildItems(
      items: const [
        StudyNoteReference(
          itemType: StudyNoteItemType.knowledgePoint,
          itemId: 'KP2',
        ),
      ],
      knowledgePoints: [point],
      questions: const [],
      papers: const [],
      includeAnswers: true,
    );
    final result = await StudyNotePageBuilder(formulaRenderer: renderer)
        .buildPages(context, items: items);
    expect(result.formulaCount, 2);
    expect(result.failedFormulas, [r'\badcommand']);
    final info = EditorCoreInfo.createEmpty(filePath: '/memory2');
    try {
      info.pages.addAll(result.pages);
      expect(_imageEmbedCount(info), 1);
      expect(_noteText(info), contains(r'$\badcommand$'));
    } finally {
      info.dispose();
    }
  });

  testWidgets('question content respects includeAnswers and ignores AI data', (
    tester,
  ) async {
    final questions = [
      Question(
        id: 'Q1',
        paperId: 'P1',
        type: StudyQuestionType.singleChoice,
        section: '一、选择题',
        order: 1,
        stem: r'计算 $1+1$ 的结果。',
        options: const [
          QuestionOption(label: 'A', text: '1'),
          QuestionOption(label: 'B', text: '2'),
        ],
        answer: 'B',
        explanation: '原解析：1+1=2。',
        score: 5,
        knowledgePointIds: const [],
        difficulty: 1,
        assetIds: const [],
        personal: const PersonalQuestionData(
          links: [
            PersonalLink(
              knowledgePointId: 'KP',
              source: StudyLinkSource.ai,
              status: StudyLinkStatus.suggested,
              reason: 'AI_ONLY_SECRET_NOT_IN_NOTE',
              confidence: 0.8,
              createdAt: '2026-12-25T00:00:00Z',
            ),
          ],
        ),
      ),
    ];
    final paper = QuestionPaper(
      id: 'P1',
      title: '期末测试卷',
      grade: '七年级',
      subject: '数学',
      year: 2025,
      examType: '期末',
      totalScore: 100,
      durationMinutes: 90,
      term: '上册',
    );
    final withAnswers = StudyNoteMarkdownBuilder.buildItems(
      items: const [
        StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q1'),
      ],
      knowledgePoints: const [],
      questions: questions,
      papers: [paper],
      includeAnswers: true,
    );
    final markdown = withAnswers.single.pages.join('\n');
    expect(markdown, contains('期末测试卷'));
    expect(markdown, contains('第 1 题'));
    expect(markdown, contains('计算 \$1+1\$ 的结果'));
    expect(markdown, contains('**A.** 1'));
    expect(markdown, contains('**原答案：** B'));
    expect(markdown, contains('原解析：1+1=2。'));
    expect(markdown, isNot(contains('AI_ONLY_SECRET_NOT_IN_NOTE')));

    final withoutAnswers = StudyNoteMarkdownBuilder.buildItems(
      items: const [
        StudyNoteReference(itemType: StudyNoteItemType.question, itemId: 'Q1'),
      ],
      knowledgePoints: const [],
      questions: questions,
      papers: [paper],
      includeAnswers: false,
    );
    final noAnswerMarkdown = withoutAnswers.single.pages.join('\n');
    expect(noAnswerMarkdown, contains('计算 \$1+1\$ 的结果'));
    expect(noAnswerMarkdown, contains('**B.** 2'));
    expect(noAnswerMarkdown, isNot(contains('**原答案：**')));
    expect(noAnswerMarkdown, isNot(contains('**原解析：**')));
    expect(noAnswerMarkdown, isNot(contains('AI_ONLY_SECRET_NOT_IN_NOTE')));
  });

  testWidgets(
    'generateNote writes a standard sbn2 note and persists note links',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(MaterialApp));
      await tester.runAsync(() async {
        await importKnowledgePoints(harness.dataLayer, [
          makeKnowledgePoint(
            id: 'KP-NOTE',
            title: '有理数的加法',
            summary: '掌握加法法则。',
            content: r'同号相加，取相同的符号，并把绝对值相加。例如 $(-2)+(-3)=-5$。',
          ),
        ]);
        final importResult = await harness.dataLayer.formats.importBytes(
          questionBankBytes(
            [makePaper(id: 'P-NOTE', title: '章节练习卷')],
            [
              makeQuestion(
                id: 'Q-NOTE',
                paperId: 'P-NOTE',
                order: 2,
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
                      'knowledge_point_id': 'KP-OTHER',
                      'source': 'ai',
                      'status': 'suggested',
                      'reason': 'AI_ANSWER_SHOULD_NOT_APPEAR',
                      'confidence': 0.9,
                      'created_at': '2026-12-25T00:00:00Z',
                    },
                  ],
                },
              ),
            ],
          ),
          sourceName: 'note-test-qb.json',
        );
        expect(importResult.preview.canImport, isTrue);

        final writer = _TempNoteWriter(tempDir);
        final renderer = _FakeFormulaRenderer();
        final generator = StudyNoteGenerator(
          pageBuilder: StudyNotePageBuilder(formulaRenderer: renderer),
          writer: writer,
        );
        const refs = [
          StudyNoteReference(
            itemType: StudyNoteItemType.knowledgePoint,
            itemId: 'KP-NOTE',
          ),
          StudyNoteReference(
            itemType: StudyNoteItemType.question,
            itemId: 'Q-NOTE',
          ),
        ];
        final generated = await generator.generateNote(
          context: context,
          repository: harness.dataLayer.repository,
          items: refs,
          title: '我的练习笔记',
          includeAnswers: true,
        );
        expect(writer.lastTitle, '我的练习笔记');
        expect(generated.notePath, '/note_1');
        expect(generated.pageCount, greaterThanOrEqualTo(3));
        expect(generated.itemCount, 2);
        expect(generated.failedFormulas, isEmpty);
        expect(renderer.requests, isNotEmpty);

        final loaded = await _loadNote(
          writer.bytes(generated.notePath),
          generated.notePath,
        );
        try {
          expect(loaded.pages.length, generated.pageCount);
          final text = _noteText(loaded);
          expect(text, contains('知识点：有理数的加法'));
          expect(text, contains('掌握加法法则。'));
          expect(text, contains('同号相加'));
          expect(text, contains('题目：章节练习卷 · 第 2 题'));
          // Bold Markdown markers become rich-text attributes, not literal text.
          expect(text, isNot(contains('**')));
          expect(text, contains('原答案： A'));
          expect(text, contains('原解析：同号相加。'));
          expect(text, isNot(contains('AI_ANSWER_SHOULD_NOT_APPEAR')));
          expect(_imageEmbedCount(loaded), greaterThanOrEqualTo(2));
        } finally {
          loaded.dispose();
        }

        final links = await harness.dataLayer.repository.getNoteLinks(
          '/note_1',
        );
        expect(
          links.map((link) => '${link.itemType.wireName}:${link.itemId}'),
          unorderedEquals(['knowledge_point:KP-NOTE', 'question:Q-NOTE']),
        );
        final kpNotes = await harness.dataLayer.repository.getLinksForItem(
          StudyNoteItemType.knowledgePoint,
          'KP-NOTE',
        );
        expect(kpNotes.map((link) => link.notePath), ['/note_1']);
      });
    },
  );

  testWidgets('generateNote rejects empty selection', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(MaterialApp));
    await expectLater(
      const StudyNoteGenerator().generateNote(
        context: context,
        repository: harness.dataLayer.repository,
        items: const [],
        includeAnswers: true,
      ),
      throwsA(isA<StateError>()),
    );
  });

  testWidgets(
    'appendStudyNotePages preserves existing pages and records links',
    (tester) async {
      final existing = EditorCoreInfo.createEmpty(filePath: '/existing');
      final oldPage = EditorPage(
        quill: QuillStruct(
          controller: QuillController(
            document: Document.fromJson([
              {'insert': '旧的手写/文字内容\n'},
            ]),
            selection: const TextSelection.collapsed(offset: 0),
          ),
          focusNode: FocusNode(debugLabel: 'existing'),
        ),
      );
      existing.pages.add(oldPage);
      final newPages = [
        EditorPage(
          quill: QuillStruct(
            controller: QuillController(
              document: Document.fromJson([
                {'insert': '新追加的学习库引用\n'},
              ]),
              selection: const TextSelection.collapsed(offset: 0),
            ),
            focusNode: FocusNode(debugLabel: 'new'),
          ),
        ),
        createBlankStudyNotePage(),
      ];
      final listened = <int>[];
      final start = appendStudyNotePages(
        existing,
        newPages,
        listenToQuillChanges: (_, pageIndex) => listened.add(pageIndex),
      );
      expect(start, 1);
      expect(existing.pages.length, 3);
      expect(identical(existing.pages.first, oldPage), isTrue);
      expect(oldPage.quill.controller.document.toPlainText(), '旧的手写/文字内容\n');
      expect(
        existing.pages[1].quill.controller.document.toPlainText(),
        '新追加的学习库引用\n',
      );
      expect(listened, [1, 2]);
      final refs = const [
        StudyNoteReference(
          itemType: StudyNoteItemType.question,
          itemId: 'Q-INSERT',
        ),
      ];
      await tester.runAsync(() async {
        await harness.dataLayer.repository.addNoteLinks('/existing', refs);
        expect(
          (await harness.dataLayer.repository.getNoteLinks('/existing'))
              .single
              .itemId,
          'Q-INSERT',
        );
      });
    },
  );

  testWidgets('StudyImageEmbedBuilder renders embedded PNG without throwing', (
    tester,
  ) async {
    final document = Document.fromJson([
      {'insert': '文字 '},
      {
        'insert': {
          BlockEmbed.imageType:
              'data:image/png;base64,${base64Encode(_tinyPng)}',
        },
      },
      {'insert': ' 后文\n'},
    ]);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates:
            FlutterQuillLocalizations.localizationsDelegates,
        supportedLocales: FlutterQuillLocalizations.supportedLocales,
        home: Scaffold(
          body: QuillEditor(
            controller: QuillController(
              document: document,
              selection: const TextSelection.collapsed(offset: 0),
            ),
            focusNode: FocusNode(),
            scrollController: ScrollController(),
            config: const QuillEditorConfig(
              embedBuilders: [StudyImageEmbedBuilder()],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('公式图片无法显示'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
