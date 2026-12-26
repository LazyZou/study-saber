import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/formats/study_schema_assets.dart';
import 'package:saber/study/organizer/study_organizer_file_extractor.dart';
import 'package:saber/study/organizer/study_question_organizer.dart';
import 'package:study_core/study_core.dart';

class _FakeClient implements StudyAiClient {
  _FakeClient(this.responses);
  final List<String> responses;
  final List<String> prompts = [];
  @override
  Future<String> complete({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required Duration timeout,
  }) async {
    prompts.add(userPrompt);
    if (responses.isEmpty) throw const StudyAiException('no fake response');
    return responses.removeAt(0);
  }
}

const _config = StudyAiConfig(
  baseUrl: 'https://example.invalid/v1',
  model: 'fake-model',
  apiKey: 'fake-key',
);
const _source =
    '1. 下列关于集合的说法正确的是（ ）\nA. 空集是任何集合的子集\nB. 空集不是任何集合的子集\n'
    '2. 已知集合A等于一二，求集合A的子集个数\nA. 2个\nB. 4个\n答案：B\n解析：两个元素共有四个子集';

String _trialResponse({bool includeAnswer = false}) => jsonEncode({
  'status': 'ok',
  'paper': {'title': '集合测试', 'grade': '高一', 'subject': '数学'},
  'questions': [
    {
      'type': 'single_choice',
      'order': 1,
      'stem': '下列关于集合的说法正确的是',
      'options': [
        {'label': 'A', 'text': '空集是任何集合的子集'},
        {'label': 'B', 'text': '空集不是任何集合的子集'},
      ],
      if (includeAnswer) 'answer': 'A',
      'source_page': 1,
      'source_quote': '下列关于集合的说法正确的是',
    },
  ],
});

String _fullResponse() => jsonEncode({
  'status': 'ok',
  'questions': [
    {
      'type': 'single_choice',
      'stem': '下列关于集合的说法正确的是',
      'options': [
        {'label': 'A', 'text': '空集是任何集合的子集'},
        {'label': 'B', 'text': '空集不是任何集合的子集'},
      ],
    },
    {
      'type': 'single_choice',
      'stem': '已知集合A等于一二，求集合A的子集个数',
      'options': [
        {'label': 'A', 'text': '2个'},
        {'label': 'B', 'text': '4个'},
      ],
      'answer': 'B',
      'explanation': '两个元素共有四个子集',
      'source_page': 1,
      'source_quote': '求集合A的子集个数',
    },
  ],
  'skipped': [
    {'reason': '依赖图形', 'source_page': 2, 'source_quote': '如图所示'},
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late StudyValidator validator;
  late StudySourceDocument document;

  setUpAll(() async {
    validator = await StudySchemaAssets.load(rootBundle);
    document = await const StudyOrganizerFileExtractor().extract(
      fileName: '集合测试.txt',
      bytes: Uint8List.fromList(utf8.encode(_source)),
    );
  });

  test('纯文字文件可提取，不支持扩展名/GBK/空文件被拒绝', () async {
    expect(document.fullText, contains('下列关于集合'));
    const extractor = StudyOrganizerFileExtractor();
    await expectLater(
      extractor.extract(fileName: 'x.doc', bytes: Uint8List.fromList([1])),
      throwsA(isA<StudyOrganizerFileException>()),
    );
    await expectLater(
      extractor.extract(fileName: 'x.pdf', bytes: Uint8List.fromList([1, 2])),
      throwsA(isA<StudyOrganizerFileException>()),
    );
    await expectLater(
      extractor.extract(
        fileName: 'x.txt',
        bytes: Uint8List.fromList([0xC4, 0xE3, 0xBA, 0xC3]),
      ),
      throwsA(isA<StudyOrganizerFileException>()),
    );
    await expectLater(
      extractor.extract(fileName: 'x.txt', bytes: Uint8List(0)),
      throwsA(isA<StudyOrganizerFileException>()),
    );
  });

  test('试生成只整理 1 题；没有原答案时不生成答案或 AI 记录', () async {
    final client = _FakeClient([_trialResponse()]);
    final organizer = StudyQuestionOrganizer(
      validator: validator,
      client: client,
    );
    final trial = await organizer.generateTrial(
      config: _config,
      document: document,
    );
    expect(trial.question.question.answer, isNull);
    expect(trial.question.question.explanation, isNull);
    expect(client.prompts.single, contains('试生成'));
    expect(client.prompts.single, contains('不自行解答'));

    final trialWithAnswer = await StudyQuestionOrganizer(
      validator: validator,
      client: _FakeClient([_trialResponse(includeAnswer: true)]),
    ).generateTrial(config: _config, document: document);
    expect(trialWithAnswer.question.question.answer, 'A');
  });

  test('试生成不支持时立即停止，不继续全文，也不自动重试', () async {
    final client = _FakeClient([
      jsonEncode({'status': 'unsupported', 'reason': '题目依赖图片'}),
    ]);
    final organizer = StudyQuestionOrganizer(
      validator: validator,
      client: client,
    );
    await expectLater(
      organizer.generateTrial(config: _config, document: document),
      throwsA(
        isA<StudyOrganizerException>().having(
          (e) => e.message,
          'message',
          contains('不支持整理'),
        ),
      ),
    );
    expect(client.prompts, hasLength(1));
  });

  test('全文合并试生成题并去重、跳过问题题、只填原文答案，导入包通过严格校验', () async {
    final client = _FakeClient([_trialResponse(), _fullResponse()]);
    final organizer = StudyQuestionOrganizer(
      validator: validator,
      client: client,
    );
    final trial = await organizer.generateTrial(
      config: _config,
      document: document,
    );
    final result = await organizer.organizeAll(config: _config, trial: trial);
    expect(result.questions, hasLength(2));
    expect(result.questions.first.question.stem, '下列关于集合的说法正确的是');
    expect(result.questions.first.question.answer, isNull);
    expect(result.questions.last.question.answer, 'B');
    expect(result.questions.last.question.explanation, '两个元素共有四个子集');
    expect(result.skipped.single.reason, '依赖图形');

    final bundle = organizer.buildImportBundle(
      paper: result.paper,
      selected: result.questions,
      document: document,
    );
    final root = jsonDecode(utf8.decode(bundle.bytes)) as Map<String, dynamic>;
    expect(root['type'], 'question_bank');
    expect((root['questions'] as List), hasLength(2));
    final first = (root['questions'] as List).first as Map<String, dynamic>;
    expect(first.containsKey('answer'), isFalse);
    expect(first.containsKey('explanation'), isFalse);
    expect(first.containsKey('personal'), isFalse);
    expect(jsonEncode(root), isNot(contains('ai_generations')));
    expect(validator.validateBytes(bundle.bytes).isValid, isTrue);
  });
}
