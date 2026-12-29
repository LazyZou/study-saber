import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/formats/study_schema_assets.dart';
import 'package:saber/study/import/study_import_ai_service.dart';
import 'package:saber/study/import/study_import_assets.dart';
import 'package:saber/study/import/study_import_chunker.dart';
import 'package:saber/study/import/study_kb_import_ai_service.dart';
import 'package:saber/study/import/study_kb_import_merger.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudyValidator validator;

  setUpAll(() async {
    validator = await StudySchemaAssets.load(rootBundle);
  });

  group('parseStudyKbImportChunk', () {
    test('parses metadata, fields, continuation flags and figure boxes', () {
      const raw = '''```json
{
  "document_title": "七年级数学上册讲义",
  "grade": "七年级",
  "subject": "数学",
  "textbook_version": "人教版",
  "volume": "上册",
  "knowledge_points": [
    {
      "title": "数轴",
      "chapter_path": ["第一章 有理数", "1.1 正数和负数"],
      "summary": "理解数轴的三要素。",
      "content": "规定了原点、正方向和单位长度的直线叫数轴。",
      "keywords": ["数轴", "原点"],
      "difficulty": 1,
      "images": [{"bbox": [100, 200, 500, 600], "caption": "数轴示意"}]
    },
    {
      "title": "有理数的加法",
      "content": "同号两数相加。",
      "truncated": true,
      "continues_previous": false,
      "images": [{"bbox": [1, 2, 3], "caption": "无效区域"}]
    },
    {
      "title": "",
      "content": "异号两数相加。",
      "continues_previous": true
    },
    {
      "title": "缺少正文的知识点",
      "summary": "只给了摘要"
    }
  ],
  "notes": "第二页有续写"
}
```''';
      final parsed = parseStudyKbImportChunk(
        raw,
        chunkIndex: 1,
        chunkLabel: '第 2 页',
      );
      expect(parsed.documentTitle, '七年级数学上册讲义');
      expect(parsed.grade, '七年级');
      expect(parsed.subject, '数学');
      expect(parsed.textbookVersion, '人教版');
      expect(parsed.volume, '上册');
      expect(parsed.note, '第二页有续写');
      expect(parsed.points, hasLength(3));

      final axis = parsed.points[0];
      expect(axis.title, '数轴');
      expect(axis.chapterPath, ['第一章 有理数', '1.1 正数和负数']);
      expect(axis.summary, '理解数轴的三要素。');
      expect(axis.keywords, ['数轴', '原点']);
      expect(axis.difficulty, 1);
      expect(axis.chunkIndex, 1);
      expect(axis.chunkLabel, '第 2 页');
      final bbox = axis.images.single.bbox;
      expect(bbox.left, closeTo(0.1, 1e-9));
      expect(bbox.top, closeTo(0.2, 1e-9));
      expect(bbox.right, closeTo(0.5, 1e-9));
      expect(bbox.bottom, closeTo(0.6, 1e-9));
      expect(axis.images.single.caption, '数轴示意');

      final addition = parsed.points[1];
      expect(addition.truncated, isTrue);
      expect(addition.continuesPrevious, isFalse);
      expect(addition.images, isEmpty);
      expect(parsed.warnings, contains('已忽略一处无法定位的配图区域。'));
      expect(parsed.warnings, contains('已忽略一条缺少正文的知识点。'));

      final continuation = parsed.points[2];
      expect(continuation.title, '');
      expect(continuation.continuesPrevious, isTrue);
    });

    test(
      'accepts 0–1 fractions, object boxes, camelCase aliases and loose lists',
      () {
        const raw = '''
{"knowledgePoints":[
  {"title":"一次函数","content":"图象是一条直线。","chapterPath":["第二章 函数"],
   "keywords":"一次函数，斜率、截距","difficulty":"9",
   "images":[{"bbox":[0.2,0.2,0.8,0.8]},{"bbox":{"x0":0.1,"y0":0.1,"x1":0.5,"y1":0.5}}]},
  {"content":"没有标题的续写","continuesPrevious":"true"},
  {"title":"缺正文"}
]}''';
        final parsed = parseStudyKbImportChunk(raw);
        expect(parsed.points, hasLength(2));
        final first = parsed.points[0];
        expect(first.chapterPath, ['第二章 函数']);
        expect(first.keywords, ['一次函数', '斜率', '截距']);
        expect(first.difficulty, 5);
        final images = first.images;
        expect(images, hasLength(2));
        expect(images[0].bbox.left, closeTo(0.2, 1e-9));
        expect(images[1].bbox.right, closeTo(0.5, 1e-9));
        expect(parsed.points[1].continuesPrevious, isTrue);
        expect(parsed.warnings, contains('已忽略一条缺少正文的知识点。'));
      },
    );

    test('rejects responses without a knowledge_points array', () {
      expect(
        () => parseStudyKbImportChunk('{"questions": []}'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('knowledge_points'),
          ),
        ),
      );
      expect(
        () => parseStudyKbImportChunk('不是 JSON'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('StudyKbImportDraftMerger', () {
    test('merges a cross-chunk continuation into the previous point', () {
      final merger = StudyKbImportDraftMerger();
      merger.add(
        const StudyKbImportDraft(
          title: '有理数的加法',
          content: '同号两数相加，取相同的符号，并把绝对值相加。',
          chapterPath: ['第一章 有理数', '1.3 有理数的加减法'],
          keywords: ['有理数', '加法'],
          difficulty: 2,
          truncated: true,
          chunkIndex: 0,
          chunkLabel: '第 1 页',
        ),
      );
      merger.add(
        const StudyKbImportDraft(
          title: '',
          content: '异号两数相加，取绝对值较大的加数的符号。',
          keywords: ['加法', '绝对值'],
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
      expect(merged.title, '有理数的加法');
      expect(merged.content, contains('同号两数相加'));
      expect(merged.content, contains('异号两数相加'));
      expect(merged.content, contains('\n\n'));
      expect(merged.keywords, ['有理数', '加法', '绝对值']);
      expect(merged.difficulty, 2);
      expect(merged.chunkLabel, '第 1 页');
    });

    test('enriches a duplicate with the longer body and missing metadata', () {
      final merger = StudyKbImportDraftMerger();
      merger.add(
        const StudyKbImportDraft(
          title: '勾股定理',
          content: '直角三角形两直角边的平方和等于斜边的平方。',
        ),
      );
      merger.add(
        const StudyKbImportDraft(
          title: ' 勾股定理 ',
          content:
              r'直角三角形两直角边的平方和等于斜边的平方，即 $a^2+b^2=c^2$。'
              '常用勾股数有 3、4、5 等。',
          summary: '掌握勾股定理及其常见应用。',
          chapterPath: ['第十七章 勾股定理'],
          keywords: ['勾股定理', '直角三角形'],
          difficulty: 2,
        ),
      );
      final summary = merger.finish();
      expect(summary.drafts, hasLength(1));
      expect(summary.duplicateCount, 1);
      expect(summary.enrichedCount, 1);
      final point = summary.drafts.single;
      expect(point.content, contains(r'$a^2+b^2=c^2$'));
      expect(point.content, contains('常用勾股数'));
      expect(point.summary, '掌握勾股定理及其常见应用。');
      expect(point.chapterPath, ['第十七章 勾股定理']);
      expect(point.keywords, ['勾股定理', '直角三角形']);
      expect(point.difficulty, 2);
    });

    test('keeps same-title points in different chapters apart', () {
      final merger = StudyKbImportDraftMerger();
      merger.add(
        const StudyKbImportDraft(
          title: '复习',
          content: '第一章复习内容。',
          chapterPath: ['第一章'],
        ),
      );
      merger.add(
        const StudyKbImportDraft(
          title: '复习',
          content: '第二章复习内容。',
          chapterPath: ['第二章'],
        ),
      );
      final summary = merger.finish();
      expect(summary.drafts, hasLength(2));
      expect(summary.duplicateCount, 0);

      // A later copy with the same title but no chapter path is treated as a
      // duplicate of the first one, not as a third point.
      merger.add(
        const StudyKbImportDraft(
          title: '复习',
          content: '第一章复习内容，附典型例题。',
        ),
      );
      final after = merger.finish();
      expect(after.drafts, hasLength(2));
      expect(after.duplicateCount, 1);
      expect(after.drafts.first.content, contains('典型例题'));
    });

    test('drops stray continuations without a previous point', () {
      final merger = StudyKbImportDraftMerger();
      merger.add(
        const StudyKbImportDraft(
          title: '',
          content: '没有前文的续写片段。',
          continuesPrevious: true,
        ),
      );
      merger.add(
        const StudyKbImportDraft(
          title: '实数',
          content: '有理数和无理数统称实数。',
        ),
      );
      final summary = merger.finish();
      expect(summary.drafts, hasLength(1));
      expect(summary.drafts.single.title, '实数');
    });
  });

  group('cropStudyKbImportAssets', () {
    test('crops, deduplicates and attaches figure assets', () {
      final page = _samplePageJpeg();
      final chunks = [
        StudyImportChunk(
          label: '第 1 页',
          imageBytes: page,
          imageMime: 'image/jpeg',
        ),
      ];
      const bbox = StudyImportBBox(
        left: 0.25,
        top: 0.25,
        right: 0.75,
        bottom: 0.75,
      );
      final result = cropStudyKbImportAssets(
        drafts: const [
          StudyKbImportDraft(
            title: '知识点一',
            content: '正文一',
            images: [StudyImportDraftImage(bbox: bbox)],
            chunkIndex: 0,
          ),
          StudyKbImportDraft(
            title: '知识点二',
            content: '正文二',
            images: [StudyImportDraftImage(bbox: bbox)],
            chunkIndex: 0,
          ),
        ],
        chunks: chunks,
      );
      expect(result.assets, hasLength(1));
      expect(result.pointCount, 2);
      expect(result.skipped, 0);
      final asset = result.assets.values.single;
      expect(asset.mime, 'image/jpeg');
      expect(asset.id, startsWith('A-'));
      expect(result.drafts[0].assetIds, [asset.id]);
      expect(result.drafts[1].assetIds, [asset.id]);
      final decoded = img.decodeJpg(asset.bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, inInclusiveRange(180, 240));
      expect(decoded.height, inInclusiveRange(80, 140));
    });

    test('skips figures when the asset budget is exhausted', () {
      final page = _samplePageJpeg();
      final result = cropStudyKbImportAssets(
        drafts: const [
          StudyKbImportDraft(
            title: '知识点',
            content: '正文',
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

  group('buildStudyKbImportDocument', () {
    test('assigns stable unique ids and fills document-level defaults', () {
      final jpeg = _samplePageJpeg();
      const assetId = 'A-0123456789ab';
      final points = [
        const StudyKbImportDraft(
          title: '数轴',
          content: '规定了原点、正方向和单位长度的直线叫数轴。',
          chapterPath: ['第一章 有理数', '1.1 正数和负数'],
          summary: '',
          keywords: ['数轴'],
          difficulty: 1,
          chunkLabel: '第 1 页',
          assetIds: [assetId, 'A-not-present'],
        ),
        const StudyKbImportDraft(
          title: '数轴',
          content: '另一章里的同名知识点。',
          chapterPath: ['第二章 实数'],
          textbookVersion: '北师大版',
          volume: '下册',
          source: '北师大版八年级上册 p.3',
        ),
        const StudyKbImportDraft(title: '  ', content: '没有标题会被跳过。'),
        const StudyKbImportDraft(title: '没有正文会被跳过', content: '  '),
      ];
      KnowledgeBaseDocument build({String textbook = '', String volume = ''}) {
        return buildStudyKbImportDocument(
          fileName: '数学讲义.pdf',
          points: points,
          grade: '七年级',
          subject: '数学',
          textbookVersion: textbook,
          volume: volume,
          assets: {
            assetId: StudyAsset(id: assetId, mime: 'image/jpeg', bytes: jpeg),
          },
        );
      }

      final document = build(textbook: '人教版', volume: '上册');
      expect(document.knowledgePoints, hasLength(2));
      final first = document.knowledgePoints[0];
      final second = document.knowledgePoints[1];
      expect(first.id, matches(RegExp(r'^K-[0-9a-f]{10}$')));
      expect(second.id, matches(RegExp(r'^K-[0-9a-f]{10}(-\d+)?$')));
      expect(first.id, isNot(second.id));
      expect(first.grade, '七年级');
      expect(first.subject, '数学');
      expect(first.textbookVersion, '人教版');
      expect(first.volume, '上册');
      expect(first.summary, isNull);
      expect(first.chapterPath, ['第一章 有理数', '1.1 正数和负数']);
      expect(first.keywords, ['数轴']);
      expect(first.difficulty, 1);
      expect(first.assetIds, [assetId]);
      expect(first.source, '数学讲义.pdf · 第 1 页');
      expect(second.textbookVersion, '北师大版');
      expect(second.volume, '下册');
      expect(second.source, '北师大版八年级上册 p.3');
      expect(second.assetIds, isEmpty);

      // Deterministic ids: rebuilding gives the same identifiers.
      final rebuilt = build(textbook: '人教版', volume: '上册');
      expect(
        rebuilt.knowledgePoints.map((point) => point.id).toList(),
        [first.id, second.id],
      );
      final json = document.toJson();
      expect(json['schema_version'], '1.0');
      expect(json['type'], 'knowledge_base');
      final validation = validator.validateBytes(
        Uint8List.fromList(utf8.encode(jsonEncode(json))),
      );
      expect(validation.isValid, isTrue, reason: '${validation.errors}');
    });

    test('falls back to 未指定 when grade or subject is unknown', () {
      final document = buildStudyKbImportDocument(
        fileName: 'notes.txt',
        points: const [
          StudyKbImportDraft(title: '知识点', content: '正文内容。'),
        ],
      );
      expect(document.knowledgePoints.single.grade, '未指定');
      expect(document.knowledgePoints.single.subject, '未指定');
      expect(document.knowledgePoints.single.textbookVersion, isNull);
      expect(document.knowledgePoints.single.volume, isNull);
      expect(document.knowledgePoints.single.source, 'notes.txt');
    });
  });

  group('StudyKbImportAiService', () {
    test(
      'organizes page images, merges continuations and crops figures',
      () async {
        final config = StudyAiConfig(
          baseUrl: 'https://api.example.test/v1',
          model: 'fake-vision',
          apiKey: 'test-key',
        );
        final client = _FakeVisionClient([
          jsonEncode({
            'document_title': '七年级数学上册讲义',
            'grade': '七年级',
            'subject': '数学',
            'textbook_version': '人教版',
            'volume': '上册',
            'knowledge_points': [
              {
                'title': '有理数的加法',
                'chapter_path': ['第一章 有理数', '1.3 有理数的加减法'],
                'summary': '掌握有理数加法法则。',
                'content': '### 加法法则\n\n同号两数相加，取相同的符号，并把绝对值相加。',
                'keywords': ['有理数', '加法'],
                'difficulty': 2,
                'truncated': true,
                'images': [
                  {'bbox': [250, 300, 750, 700], 'caption': '数轴示意'},
                ],
              },
            ],
          }),
          jsonEncode({
            'knowledge_points': [
              {
                'title': '有理数的加法',
                'content': '异号两数相加，取绝对值较大的加数的符号。',
                'continues_previous': true,
              },
              {
                'title': '有理数的减法',
                'content': r'减去一个数，等于加上这个数的相反数：$a-b=a+(-b)$。',
                'keywords': ['有理数', '减法'],
              },
            ],
          }),
        ]);
        final page = _samplePageJpeg();
        final service = StudyKbImportAiService(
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
        expect(client.userPrompts[1], contains('上一份末尾未写完的知识点'));
        expect(client.userPrompts[1], contains('标题：七年级数学上册讲义'));
        expect(client.userPrompts[1], contains('教材版本：人教版'));
        expect(result.chunkCount, 2);
        expect(result.pointCount, 2);
        expect(result.sourceName, 'math.pdf（AI 整理）');
        expect(
          result.warnings.any((warning) => warning.contains('跨页（段）续写')),
          isTrue,
        );
        expect(result.warnings.any((warning) => warning.contains('裁剪')), isTrue);

        final validation = validator.validateBytes(result.bytes);
        expect(validation.isValid, isTrue, reason: '${validation.errors}');
        final json =
            jsonDecode(utf8.decode(result.bytes)) as Map<String, dynamic>;
        expect(json['type'], 'knowledge_base');
        final points = (json['knowledge_points'] as List)
            .cast<Map<String, dynamic>>();
        expect(points, hasLength(2));
        // Canonical export sorts knowledge points by id, so look up by title.
        final byTitle = {
          for (final point in points) point['title'] as String: point,
        };

        final addition = byTitle['有理数的加法']!;
        expect(addition['title'], '有理数的加法');
        expect(addition['grade'], '七年级');
        expect(addition['subject'], '数学');
        expect(addition['textbook_version'], '人教版');
        expect(addition['volume'], '上册');
        expect(addition['chapter_path'], ['第一章 有理数', '1.3 有理数的加减法']);
        expect(addition['summary'], '掌握有理数加法法则。');
        expect(addition['difficulty'], 2);
        expect(addition['source'], 'math.pdf · 第 1 页');
        final content = addition['content'] as String;
        expect(content, contains('同号两数相加'));
        expect(content, contains('异号两数相加'));
        final assetIds = (addition['asset_ids'] as List).cast<String>();
        expect(assetIds, hasLength(1));
        final assets = json['assets'] as Map<String, dynamic>;
        expect(assets.keys, [assetIds.single]);
        final encoded = (assets[assetIds.single] as Map)['data_base64'] as String;
        expect(base64Decode(encoded).sublist(0, 3), [0xFF, 0xD8, 0xFF]);

        final subtraction = byTitle['有理数的减法']!;
        expect(subtraction['title'], '有理数的减法');
        expect(subtraction['content'], contains(r'$a-b=a+(-b)$'));
        expect(subtraction['keywords'], ['有理数', '减法']);
        expect(subtraction['asset_ids'], isNull);
        expect(subtraction['source'], 'math.pdf · 第 2 页');
      },
    );

    test('retries with a repair prompt after an unparsable response', () async {
      final config = StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-vision',
        apiKey: 'test-key',
      );
      final client = _FakeVisionClient([
        '这不是 JSON',
        jsonEncode({
          'knowledge_points': [
            {'title': '实数', 'content': '有理数和无理数统称实数。'},
          ],
        }),
      ]);
      final service = StudyKbImportAiService(
        configStore: _MemoryConfigStore(config),
        client: client,
      );
      final result = await service.analyzeFile(
        PickedStudyFile(
          name: 'notes.txt',
          bytes: Uint8List.fromList(utf8.encode('有理数和无理数统称实数。')),
        ),
      );
      expect(client.calls, 2);
      expect(client.userPrompts[1], contains('上一次输出的问题'));
      expect(result.pointCount, 1);
    });

    test('reports a readable error when no knowledge point is found', () async {
      final config = StudyAiConfig(
        baseUrl: 'https://api.example.test/v1',
        model: 'fake-vision',
        apiKey: 'test-key',
      );
      final service = StudyKbImportAiService(
        configStore: _MemoryConfigStore(config),
        client: _FakeVisionClient([jsonEncode({'knowledge_points': []})]),
      );
      await expectLater(
        service.analyzeFile(
          PickedStudyFile(
            name: 'notes.txt',
            bytes: Uint8List.fromList(utf8.encode('这是一页封面。')),
          ),
        ),
        throwsA(
          isA<StudyImportAiException>().having(
            (error) => error.message,
            'message',
            contains('没有从这份文件里整理出知识点'),
          ),
        ),
      );
    });

    test('requires a configured AI service before reading files', () async {
      final service = StudyKbImportAiService(
        configStore: _MemoryConfigStore(null),
        client: _FakeVisionClient(const []),
      );
      await expectLater(
        service.analyzeFile(
          PickedStudyFile(name: 'notes.txt', bytes: Uint8List(0)),
        ),
        throwsA(
          isA<StudyImportAiException>().having(
            (error) => error.message,
            'message',
            contains('还没有配置 AI 服务'),
          ),
        ),
      );
    });
  });
}