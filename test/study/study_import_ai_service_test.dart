import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_ai_service.dart';
import 'package:saber/study/import/study_import_assets.dart';
import 'package:saber/study/import/study_import_chunker.dart';
import 'package:saber/study/import/study_import_merger.dart';
import 'package:study_core/study_core.dart';

class _MemoryConfigStore implements StudyAiConfigStore {
  _MemoryConfigStore(this.config);

  StudyAiConfig? config;

  @override
  Future<void> clear() async => config = null;

  @override
  Future<StudyAiConfig?> load() async => config;

  @override
  Future<void> save(StudyAiConfig config) async => this.config = config;
}

class _FakeVisionClient implements StudyAiVisionClient {
  _FakeVisionClient(this.responses);

  final List<String> responses;
  int calls = 0;
  final List<String> userPrompts = [];

  @override
  Future<String> completeWithImages({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required List<StudyAiImage> images,
    required Duration timeout,
    int? maxTokens,
  }) async {
    userPrompts.add(userPrompt);
    final index = calls < responses.length ? calls : responses.length - 1;
    calls++;
    return responses[index];
  }
}

Uint8List _samplePageJpeg() {
  final image = img.Image(width: 400, height: 200);
  img.fillRect(
    image,
    x1: 0,
    y1: 0,
    x2: 399,
    y2: 199,
    color: img.ColorRgb8(255, 255, 255),
  );
  img.fillRect(
    image,
    x1: 100,
    y1: 50,
    x2: 300,
    y2: 150,
    color: img.ColorRgb8(200, 30, 30),
  );
  return img.encodeJpg(image, quality: 90);
}

void main() {
  group('parseStudyImportChunk (prompt v2 fields)', () {
    test('parses number, continuation flags, shared stem and image boxes', () {
      const raw = '''```json
{
  "paper_title": "七年级数学测试",
  "grade": "七年级",
  "subject": "数学",
  "questions": [
    {
      "type": "single_choice",
      "number": "12",
      "stem": "如图，求阴影部分的面积。",
      "options": [
        {"label": "A", "text": "3"},
        {"label": "B", "text": "4"}
      ],
      "images": [{"bbox": [100, 200, 500, 600], "caption": "阴影图形"}]
    },
    {
      "type": "calculation",
      "number": "（13）",
      "stem": "先化简，再求值：",
      "continues_previous": true,
      "truncated": true,
      "group_stem": "阅读材料：已知 a+b=5。"
    },
    {
      "type": "short_answer",
      "stem": "已知 x>0。",
      "images": [{"bbox": [1, 2, 3], "caption": "无效区域"}]
    }
  ],
  "notes": "第 13 题在本页末尾被截断"
}
```''';
      final parsed = parseStudyImportChunk(
        raw,
        chunkIndex: 2,
        chunkLabel: '第 3 页',
      );
      expect(parsed.questions, hasLength(3));
      final first = parsed.questions[0];
      expect(first.number, '12');
      expect(first.chunkIndex, 2);
      expect(first.chunkLabel, '第 3 页');
      expect(first.images, hasLength(1));
      final bbox = first.images.single.bbox;
      expect(bbox.left, closeTo(0.1, 1e-9));
      expect(bbox.top, closeTo(0.2, 1e-9));
      expect(bbox.right, closeTo(0.5, 1e-9));
      expect(bbox.bottom, closeTo(0.6, 1e-9));
      expect(first.images.single.chunkIndex, 2);
      expect(first.images.single.caption, '阴影图形');

      final second = parsed.questions[1];
      expect(second.continuesPrevious, isTrue);
      expect(second.truncated, isTrue);
      expect(second.groupStem, '阅读材料：已知 a+b=5。');
      expect(second.effectiveStem, startsWith('阅读材料：已知 a+b=5。'));

      final third = parsed.questions[2];
      expect(third.images, isEmpty);
      expect(parsed.warnings, contains('已忽略一处无法定位的题图区域。'));
      expect(parsed.note, '第 13 题在本页末尾被截断');
    });

    test('accepts 0–1 fractions and object boxes, normalizes numbers', () {
      const raw = '''
{"questions":[
  {"type":"single_choice","stem":"题一","options":[{"label":"A","text":"1"},{"label":"B","text":"2"}],
   "images":[{"bbox":[0.2,0.2,0.8,0.8]},{"bbox":{"x0":0.1,"y0":0.1,"x1":0.5,"y1":0.5}}]},
  {"type":"fill_blank","number":"第７题","stem":"题二","truncated":"true"}
]}''';
      final parsed = parseStudyImportChunk(raw);
      final images = parsed.questions[0].images;
      expect(images, hasLength(2));
      expect(images[0].bbox.left, closeTo(0.2, 1e-9));
      expect(images[1].bbox.right, closeTo(0.5, 1e-9));
      expect(parsed.questions[1].truncated, isTrue);
      expect(normalizeStudyImportNumber('第７题'), '7');
      expect(normalizeStudyImportNumber('（2）'), '2');
      expect(normalizeStudyImportNumber('12.'), '12');
      expect(normalizeStudyImportNumber('  '), isNull);
    });
  });

  group('StudyImportDraftMerger', () {
    test('merges a cross-chunk continuation by number and flag', () {
      final merger = StudyImportDraftMerger();
      merger.add(
        const StudyImportDraftQuestion(
          type: StudyQuestionType.singleChoice,
          number: '5',
          section: '二、选择题',
          stem: '如图，抛物线经过点 A(0, 3)，',
          options: [
            QuestionOption(label: 'A', text: '1'),
            QuestionOption(label: 'B', text: '2'),
          ],
          truncated: true,
          chunkIndex: 0,
          chunkLabel: '第 1 页',
        ),
      );
      merger.add(
        const StudyImportDraftQuestion(
          type: StudyQuestionType.singleChoice,
          number: '5',
          section: '二、选择题',
          stem: '顶点坐标为 (1, 4)，求解析式。',
          options: [
            QuestionOption(label: 'B', text: '2'),
            QuestionOption(label: 'C', text: '3'),
          ],
          answer: 'B',
          explanation: '待定系数法。',
          continuesPrevious: true,
          chunkIndex: 1,
          chunkLabel: '第 2 页',
        ),
      );
      final summary = merger.finish();
      expect(summary.drafts, hasLength(1));
      expect(summary.mergedCount, 1);
      expect(summary.truncatedCount, 0);
      final merged = summary.drafts.single;
      expect(merged.stem, contains('抛物线经过点'));
      expect(merged.stem, contains('顶点坐标为'));
      expect(merged.options.map((option) => option.label), ['A', 'B', 'C']);
      expect(merged.answer, 'B');
      expect(merged.explanation, '待定系数法。');
      expect(merged.chunkLabel, '第 1 页');
    });

    test('enriches a duplicate instead of dropping missing answer data', () {
      final merger = StudyImportDraftMerger();
      const base = StudyImportDraftQuestion(
        type: StudyQuestionType.trueFalse,
        number: '1',
        stem: '地球是圆的。',
      );
      merger.add(base);
      merger.add(
        const StudyImportDraftQuestion(
          type: StudyQuestionType.trueFalse,
          number: '1',
          stem: '地球是圆的。',
          answer: '对',
          explanation: '常识。',
          chunkIndex: 1,
        ),
      );
      final summary = merger.finish();
      expect(summary.drafts, hasLength(1));
      expect(summary.duplicateCount, 1);
      expect(summary.enrichedCount, 1);
      expect(summary.drafts.single.answer, '对');
      expect(summary.drafts.single.explanation, '常识。');
    });

    test('does not merge same-number questions without continuation marks', () {
      final merger = StudyImportDraftMerger();
      merger.add(
        const StudyImportDraftQuestion(
          type: StudyQuestionType.shortAnswer,
          number: '1',
          stem: '第一套卷的第一题。',
          chunkIndex: 0,
        ),
      );
      merger.add(
        const StudyImportDraftQuestion(
          type: StudyQuestionType.shortAnswer,
          number: '1',
          stem: '第二套卷的第一题。',
          chunkIndex: 1,
        ),
      );
      final summary = merger.finish();
      expect(summary.drafts, hasLength(2));
      expect(summary.mergedCount, 0);
    });

    test('keeps shared material and reports remaining truncated questions', () {
      final merger = StudyImportDraftMerger();
      merger.add(
        const StudyImportDraftQuestion(
          type: StudyQuestionType.calculation,
          number: '（1）',
          stem: '求 a 的值。',
          groupStem: '阅读材料：已知 a+b=5，ab=6。',
          truncated: true,
        ),
      );
      final summary = merger.finish();
      expect(summary.truncatedCount, 1);
      final stem = summary.drafts.single.effectiveStem;
      expect(stem, startsWith('阅读材料：已知 a+b=5，ab=6。'));
      expect(stem, contains('求 a 的值。'));
    });
  });

  group('cropStudyImportAssets', () {
    test('crops, deduplicates and attaches figure assets', () {
      final page = _samplePageJpeg();
      const chunk = StudyImportChunk(
        label: '第 1 页',
        imageMime: 'image/jpeg',
      );
      final chunkWithImage = StudyImportChunk(
        label: chunk.label,
        imageBytes: page,
        imageMime: chunk.imageMime,
      );
      const bbox = StudyImportBBox(
        left: 0.25,
        top: 0.25,
        right: 0.75,
        bottom: 0.75,
      );
      final drafts = [
        const StudyImportDraftQuestion(
          type: StudyQuestionType.other,
          stem: '第一题',
          images: [StudyImportDraftImage(bbox: bbox)],
          chunkIndex: 0,
        ),
        const StudyImportDraftQuestion(
          type: StudyQuestionType.other,
          stem: '第二题',
          images: [StudyImportDraftImage(bbox: bbox)],
          chunkIndex: 0,
        ),
      ];
      final result = cropStudyImportAssets(
        drafts: drafts,
        chunks: [chunkWithImage],
      );
      expect(result.assets, hasLength(1));
      expect(result.questionCount, 2);
      expect(result.skipped, 0);
      final asset = result.assets.values.single;
      expect(asset.mime, 'image/jpeg');
      expect(asset.id, startsWith('A-'));
      expect(asset.bytes.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
      expect(result.drafts[0].assetIds, [asset.id]);
      expect(result.drafts[1].assetIds, [asset.id]);
      final decoded = img.decodeJpg(asset.bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, inInclusiveRange(180, 240));
      expect(decoded.height, inInclusiveRange(80, 140));
    });

    test('skips figures when the asset budget is exhausted', () {
      final page = _samplePageJpeg();
      final result = cropStudyImportAssets(
        drafts: const [
          StudyImportDraftQuestion(
            type: StudyQuestionType.other,
            stem: '第一题',
            images: [
              StudyImportDraftImage(
                bbox: StudyImportBBox(
                  left: 0.25,
                  top: 0.25,
                  right: 0.75,
                  bottom: 0.75,
                ),
              ),
            ],
            chunkIndex: 0,
          ),
        ],
        chunks: [
          StudyImportChunk(
            label: '第 1 页',
            imageBytes: page,
            imageMime: 'image/jpeg',
          ),
        ],
        maxAssets: 0,
      );
      expect(result.assets, isEmpty);
      expect(result.skipped, 1);
      expect(result.drafts.single.assetIds, isEmpty);
    });
  });

  group('buildStudyImportDocument', () {
    test('wires cropped asset ids and keeps effective stems', () {
      final jpeg = _samplePageJpeg();
      const assetId = 'A-0123456789ab';
      final document = buildStudyImportDocument(
        fileName: '七年级数学.pdf',
        paperTitle: '七年级数学测试',
        grade: '七年级',
        subject: '数学',
        questions: const [
          StudyImportDraftQuestion(
            type: StudyQuestionType.singleChoice,
            stem: '（1）求面积。',
            groupStem: '阅读材料：矩形边长为 3 和 4。',
            options: [
              QuestionOption(label: 'A', text: '12'),
              QuestionOption(label: 'B', text: '7'),
            ],
            answer: 'A',
            assetIds: [assetId, 'A-not-present'],
          ),
        ],
        assets: {
          assetId: StudyAsset(
            id: assetId,
            mime: 'image/jpeg',
            bytes: jpeg,
          ),
        },
      );
      final json = document.toJson();
      final question = (json['questions'] as List).single as Map;
      expect(question['asset_ids'], [assetId]);
      expect(question['stem'], startsWith('阅读材料：矩形边长为 3 和 4。'));
      final assets = json['assets'] as Map;
      expect(assets.keys, [assetId]);
    });
  });

  group('StudyImportAiService', () {
    test('analyzes page images, merges continuation and crops figures', () async {
      final config = StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-vision',
        apiKey: 'test-key',
      );
      final client = _FakeVisionClient([
        jsonEncode({
          'paper_title': '七年级数学测试',
          'grade': '七年级',
          'subject': '数学',
          'questions': [
            {
              'type': 'single_choice',
              'number': '1',
              'stem': '如图所示，求阴影部分的面积。',
              'options': [
                {'label': 'A', 'text': '3'},
                {'label': 'B', 'text': '4'},
              ],
              'truncated': true,
              'images': [
                {
                  'bbox': [250, 300, 750, 700],
                  'caption': '阴影图形',
                },
              ],
            },
          ],
        }),
        jsonEncode({
          'questions': [
            {
              'type': 'single_choice',
              'number': '1',
              'stem': '已知边长为 2。',
              'options': [
                {'label': 'B', 'text': '4'},
                {'label': 'C', 'text': '5'},
              ],
              'answer': 'B',
              'continues_previous': true,
            },
          ],
        }),
      ]);
      final page = _samplePageJpeg();
      final service = StudyImportAiService(
        configStore: _MemoryConfigStore(config),
        client: client,
        chunker: StudyImportChunker(
          renderPdfPages: (file, maxPages) async => [page, page],
        ),
      );
      final result = await service.analyzeFile(
        PickedStudyFile(name: 'math.pdf', bytes: Uint8List(0)),
      );
      expect(client.calls, 2);
      expect(client.userPrompts[1], contains('上一份末尾未结束的题目'));
      expect(result.chunkCount, 2);
      expect(result.questionCount, 1);
      expect(
        result.warnings.any((warning) => warning.contains('跨页（段）续写')),
        isTrue,
      );
      expect(
        result.warnings.any((warning) => warning.contains('裁剪')),
        isTrue,
      );
      final json = jsonDecode(utf8.decode(result.bytes)) as Map<String, dynamic>;
      final question = (json['questions'] as List).single as Map<String, dynamic>;
      final stem = question['stem'] as String;
      expect(stem, contains('阴影部分的面积'));
      expect(stem, contains('已知边长为 2。'));
      expect((question['options'] as List), hasLength(3));
      expect(question['answer'], 'B');
      final assetIds = (question['asset_ids'] as List).cast<String>();
      expect(assetIds, hasLength(1));
      final assets = json['assets'] as Map<String, dynamic>;
      expect(assets.keys, [assetIds.single]);
      final encoded = (assets[assetIds.single] as Map)['data_base64'] as String;
      final bytes = base64Decode(encoded);
      expect(bytes.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
    });
  });
}
