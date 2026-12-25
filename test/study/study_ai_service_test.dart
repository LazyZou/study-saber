import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/study/ai/study_ai_candidates.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_prompts.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:study_core/study_core.dart';

import 'study_test_harness.dart';

StudyAiConfig _config({
  String baseUrl = 'https://api.example.test/v1',
  String model = 'fake-model',
  String apiKey = 'test-placeholder-key',
}) => StudyAiConfig(baseUrl: baseUrl, model: model, apiKey: apiKey);

Map<String, dynamic> _questionJson({
  String id = 'Q-1',
  String paperId = 'P-1',
  String stem = '计算 (-3)+5 的结果，并说明有理数加法法则。',
  List<Map<String, String>> options = const [
    {'label': 'A', 'text': '-8'},
    {'label': 'B', 'text': '2'},
  ],
  String? answer = 'B',
  String? explanation = '异号两数相加。',
  List<String> knowledgePointIds = const [],
}) => {
  'id': id,
  'paper_id': paperId,
  'type': 'single_choice',
  'stem': stem,
  'options': options,
  if (answer != null) 'answer': answer,
  if (explanation != null) 'explanation': explanation,
  if (knowledgePointIds.isNotEmpty) 'knowledge_point_ids': knowledgePointIds,
};

Map<String, dynamic> _paperJson({
  String id = 'P-1',
  String title = '七年级数学测试',
  String grade = '七年级',
  String subject = '数学',
}) => {'id': id, 'title': title, 'grade': grade, 'subject': subject};

Map<String, dynamic> _validAiJson({
  String answer = 'B',
  String explanation = '根据有理数加法：\$5-3=2\$。',
  List<Map<String, dynamic>> links = const [
    {'knowledge_point_id': 'MATH-ADD', 'reason': '考查有理数加法', 'confidence': 0.93},
  ],
  bool insufficient = false,
}) => {
  'answer': answer,
  'explanation_markdown': explanation,
  'suggested_links': links,
  'insufficient_basis': insufficient,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StudyAiConfig', () {
    test('validates URLs, local HTTP, endpoint path and redacts key', () {
      expect(_config().validate(), isNull);
      expect(_config(baseUrl: 'http://localhost:11434/v1').validate(), isNull);
      expect(
        _config(baseUrl: 'http://192.168.1.8:11434/v1').validate(),
        isNull,
      );
      expect(_config(baseUrl: 'http://172.16.0.3:8000/v1').validate(), isNull);
      expect(_config(baseUrl: 'http://example.com/v1').validate(), isNotNull);
      expect(_config(baseUrl: 'ftp://example.com').validate(), isNotNull);
      expect(_config(baseUrl: '').validate(), isNotNull);
      expect(_config(model: ' ').validate(), isNotNull);
      expect(
        _config(baseUrl: 'http://localhost:11434/v1').usesLocalHttp,
        isTrue,
      );
      expect(_config().usesLocalHttp, isFalse);
      expect(
        _config().endpointUri.toString(),
        'https://api.example.test/v1/chat/completions',
      );
      expect(
        _config(baseUrl: 'https://api.example.test/v1/chat/completions')
            .endpointUri
            .toString(),
        'https://api.example.test/v1/chat/completions',
      );
      expect(_config().toString(), isNot(contains('test-placeholder-key')));
    });

    test('secure store persists and clears the whole config', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = SecureStudyAiConfigStore();
      expect(await store.load(), isNull);
      await store.save(_config(apiKey: 'test-placeholder-secure-store-key'));
      final loaded = await store.load();
      expect(loaded?.baseUrl, 'https://api.example.test/v1');
      expect(loaded?.model, 'fake-model');
      expect(loaded?.apiKey, 'test-placeholder-secure-store-key');
      await store.clear();
      expect(await store.load(), isNull);
    });
  });

  group('StudyAi candidate selection and prompts', () {
    late Question question;
    late List<KnowledgePoint> points;

    setUp(() {
      question = Question.fromJson(
        _questionJson(knowledgePointIds: const ['MATH-OTHER']),
      );
      points = [
        const KnowledgePoint(
          id: 'MATH-ADD',
          grade: '七年级',
          subject: '数学',
          title: '有理数的加法',
          content: '同号相加，异号相减。',
          keywords: ['加法', '有理数'],
          chapterPath: ['第一章 有理数', '1.1 加法'],
          summary: '掌握有理数加法法则。',
        ),
        const KnowledgePoint(
          id: 'MATH-MUL',
          grade: '七年级',
          subject: '数学',
          title: '有理数的乘法',
          content: '负负得正。',
          keywords: ['乘法'],
        ),
        const KnowledgePoint(
          id: 'PHYS-FORCE',
          grade: '八年级',
          subject: '物理',
          title: '力的概念',
          content: '力是物体间的相互作用。',
          keywords: ['力'],
        ),
        const KnowledgePoint(
          id: 'MATH-OTHER',
          grade: '八年级',
          subject: '数学',
          title: '已关联的旧知识点',
          content: '已有确认关联优先保留。',
        ),
      ];
    });

    test('keeps existing links first and ranks matching local points', () {
      final selected = selectStudyAiCandidates(
        question: question,
        grade: '七年级',
        subject: '数学',
        knowledgePoints: points,
        existingLinkedIds: const ['MATH-OTHER'],
        maxCandidates: 3,
      );
      expect(selected.map((point) => point.id), [
        'MATH-OTHER',
        'MATH-ADD',
        'MATH-MUL',
      ]);
      expect(selected.any((point) => point.id == 'PHYS-FORCE'), isFalse);
    });

    test('prompt includes question context and only selected snippets', () {
      final prompt = buildStudyAiUserPrompt(
        question: question,
        paperTitle: '七年级数学测试',
        paperGrade: '七年级',
        paperSubject: '数学',
        candidates: points.take(2).toList(),
      );
      expect(prompt, contains('七年级数学测试'));
      expect(prompt, contains(question.stem));
      expect(prompt, contains('原答案】B'));
      expect(prompt, contains('MATH-ADD'));
      expect(prompt, contains('掌握有理数加法法则'));
      expect(studyAiSystemPrompt, contains('只输出一个合法的 JSON 对象'));
      expect(prompt, isNot(contains('PHYS-FORCE')));
      expect(prompt, isNot(contains('test-placeholder-key')));
      expect(studyAiSystemPrompt, contains('suggested_links'));
      expect(studyAiPromptVersion, '1');
    });
  });

  group('StudyAi response validation and conflict', () {
    test('parses valid JSON, filters unknown IDs and reports drops', () {
      final result = parseStudyAiResponse(
        rawResponse: jsonEncode(
          _validAiJson(
            links: [
              {
                'knowledge_point_id': 'MATH-ADD',
                'reason': '考查加法',
                'confidence': 0.9,
              },
              {
                'knowledge_point_id': 'NOT-IN-CONTEXT',
                'reason': '模型编造的关联',
                'confidence': 0.8,
              },
              {
                'knowledge_point_id': 'MATH-ADD',
                'reason': '重复建议',
                'confidence': 0.5,
              },
              {'knowledge_point_id': 'BAD', 'reason': '', 'confidence': 2},
            ],
          ),
        ),
        config: _config(),
        candidateIds: const {'MATH-ADD', 'MATH-MUL'},
        generatedAt: DateTime.utc(2026, 12, 25, 8, 30),
      );
      expect(result.answer, 'B');
      expect(result.suggestedLinks, hasLength(1));
      expect(result.suggestedLinks.single.knowledgePointId, 'MATH-ADD');
      expect(result.suggestedLinks.single.confidence, 0.9);
      expect(result.droppedSuggestions, hasLength(3));
      expect(result.droppedSuggestions.join('\n'), contains('NOT-IN-CONTEXT'));
      expect(result.model, 'fake-model');
      expect(result.promptVersion, '1');
      expect(result.generatedAt, DateTime.utc(2026, 12, 25, 8, 30));
      expect(result.insufficientBasis, isFalse);
      expect(result.hasAnswerConflict('B'), isFalse);
      expect(result.hasAnswerConflict('b'), isFalse);
      expect(result.hasAnswerConflict('A'), isTrue);
      expect(result.hasAnswerConflict(''), isFalse);
      expect(result.hasAnswerConflict(null), isFalse);
      final generation = result.toGeneration(id: 'AI-TEST-1');
      expect(generation.adopted, isTrue);
      expect(generation.model, 'fake-model');
      expect(generation.suggestedLinks.single.knowledgePointId, 'MATH-ADD');
    });

    test('accepts fenced JSON and reports insufficient basis', () {
      final json = jsonEncode(
        _validAiJson(
          answer: '',
          explanation: '依据不足。',
          links: [],
          insufficient: true,
        ),
      );
      final result = parseStudyAiResponse(
        rawResponse: '```json\n$json\n```',
        config: _config(),
        candidateIds: const {'MATH-ADD'},
        generatedAt: DateTime.utc(2026),
      );
      expect(result.insufficientBasis, isTrue);
      expect(result.answer, isEmpty);
      expect(result.suggestedLinks, isEmpty);
      expect(result.hasAnswerConflict('B'), isFalse);
    });

    test('rejects illegal JSON and wrong protocol field types', () {
      String? messageFor(String raw) {
        try {
          parseStudyAiResponse(
            rawResponse: raw,
            config: _config(),
            candidateIds: const {'MATH-ADD'},
            generatedAt: DateTime.utc(2026),
          );
          return null;
        } on StudyAiException catch (error) {
          return error.message;
        }
      }

      expect(messageFor('not json'), contains('不是合法 JSON'));
      expect(messageFor('[]'), contains('顶层必须是对象'));
      expect(messageFor(jsonEncode({'answer': 1})), contains('answer'));
      expect(
        messageFor(jsonEncode({'answer': '', 'explanation_markdown': 'x'})),
        contains('insufficient_basis'),
      );
      expect(
        messageFor(
          jsonEncode({
            'answer': '',
            'explanation_markdown': 'x',
            'insufficient_basis': false,
            'suggested_links': 'bad',
          }),
        ),
        contains('suggested_links'),
      );
    });
  });

  group('StudyAiService', () {
    late StudyUiHarness harness;
    late FakeStudyAiConfigStore store;
    late FakeStudyAiClient client;
    late StudyAiService service;

    setUp(() async {
      harness = await createStudyUiHarness();
      await importKnowledgePoints(harness.dataLayer, [
        makeKnowledgePoint(
          id: 'MATH-ADD',
          title: '有理数的加法',
          keywords: const ['加法', '有理数'],
          chapterPath: const ['第一章 有理数', '1.1 加法'],
          summary: '掌握有理数加法法则。',
        ),
      ]);
      store = FakeStudyAiConfigStore(config: _config());
      client = FakeStudyAiClient(response: jsonEncode(_validAiJson()));
      service = StudyAiService(
        store: store,
        client: client,
        now: () => DateTime.utc(2026, 12, 25, 8, 30),
        analysisTimeout: const Duration(seconds: 12),
        testTimeout: const Duration(seconds: 3),
      );
    });

    tearDown(() async {
      await harness.dispose();
    });

    test(
      'analyzeQuestion uses candidates, passes timeout and validates result',
      () async {
        final question = Question.fromJson(
          _questionJson(knowledgePointIds: const ['MATH-ADD']),
        );
        final result = await service.analyzeQuestion(
          config: _config(),
          question: question,
          paperTitle: '七年级数学测试',
          paperGrade: '七年级',
          paperSubject: '数学',
          knowledgePoints: await harness.dataLayer.repository
              .getAllKnowledgePoints(),
          existingLinkedIds: const ['MATH-ADD'],
        );
        expect(client.calls, 1);
        expect(client.lastTimeout, const Duration(seconds: 12));
        expect(client.lastConfig?.apiKey, 'test-placeholder-key');
        expect(client.lastUserPrompt, contains('MATH-ADD'));
        expect(client.lastSystemPrompt, studyAiSystemPrompt);
        expect(result.suggestedLinks.single.knowledgePointId, 'MATH-ADD');
        expect(result.promptVersion, '1');
      },
    );

    test(
      'invalid config and client failures propagate readable errors',
      () async {
        final question = Question.fromJson(_questionJson());
        await expectLater(
          service.analyzeQuestion(
            config: _config(baseUrl: 'http://example.com/v1'),
            question: question,
            paperTitle: 'p',
            paperGrade: '七年级',
            paperSubject: '数学',
            knowledgePoints: const [],
            existingLinkedIds: const [],
          ),
          throwsA(isA<StudyAiException>()),
        );
        expect(client.calls, 0);

        client.error = const StudyAiException('AI 请求超时（12 秒），请稍后重试。');
        await expectLater(
          service.analyzeQuestion(
            config: _config(),
            question: question,
            paperTitle: 'p',
            paperGrade: '七年级',
            paperSubject: '数学',
            knowledgePoints: const [],
            existingLinkedIds: const [],
          ),
          throwsA(
            isA<StudyAiException>().having(
              (error) => error.message,
              'message',
              contains('超时'),
            ),
          ),
        );
      },
    );

    test('testConnection succeeds and uses the short timeout', () async {
      await service.testConnection(_config());
      expect(client.calls, 1);
      expect(client.lastTimeout, const Duration(seconds: 3));
      expect(client.lastUserPrompt, contains('OK'));
    });
  });

  group('HttpStudyAiClient', () {
    test(
      'sends OpenAI-compatible request without leaking key in errors',
      () async {
        late http.Request captured;
        final aiClient = HttpStudyAiClient(
          clientFactory: () => MockClient((request) async {
            captured = request;
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': '{"answer":"B"}'},
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final content = await aiClient.complete(
          config: _config(),
          systemPrompt: 'system prompt',
          userPrompt: 'user prompt',
          timeout: const Duration(seconds: 3),
        );
        expect(content, '{"answer":"B"}');
        expect(captured.method, 'POST');
        expect(
          captured.url.toString(),
          'https://api.example.test/v1/chat/completions',
        );
        expect(
          captured.headers['Authorization'],
          'Bearer test-placeholder-key',
        );
        final body = jsonDecode(captured.body) as Map<String, dynamic>;
        expect(body['model'], 'fake-model');
        expect(body['stream'], isFalse);
        expect((body['messages'] as List<dynamic>), hasLength(2));
      },
    );

    test('non-2xx returns readable status without including API key', () async {
      final aiClient = HttpStudyAiClient(
        clientFactory: () => MockClient(
          (request) async => http.Response(
            '{"error":{"message":"invalid model"}}',
            401,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      try {
        await aiClient.complete(
          config: _config(),
          systemPrompt: 's',
          userPrompt: 'u',
          timeout: const Duration(seconds: 3),
        );
        fail('Expected StudyAiException');
      } on StudyAiException catch (error) {
        expect(error.message, contains('HTTP 401'));
        expect(error.message, contains('invalid model'));
        expect(error.message, isNot(contains('test-placeholder-key')));
      }
    });

    test(
      'timeouts and socket failures become Chinese user-facing errors',
      () async {
        final timeoutClient = HttpStudyAiClient(
          clientFactory: () => MockClient((request) async {
            await Future<void>.delayed(const Duration(milliseconds: 120));
            return http.Response('{}', 200);
          }),
        );
        await expectLater(
          timeoutClient.complete(
            config: _config(),
            systemPrompt: 's',
            userPrompt: 'u',
            timeout: const Duration(milliseconds: 20),
          ),
          throwsA(
            isA<StudyAiException>().having(
              (error) => error.message,
              'message',
              contains('超时'),
            ),
          ),
        );
        final socketClient = HttpStudyAiClient(
          clientFactory: () => MockClient((request) async {
            throw const SocketException('offline');
          }),
        );
        await expectLater(
          socketClient.complete(
            config: _config(),
            systemPrompt: 's',
            userPrompt: 'u',
            timeout: const Duration(seconds: 1),
          ),
          throwsA(
            isA<StudyAiException>().having(
              (error) => error.message,
              'message',
              contains('无法连接'),
            ),
          ),
        );
      },
    );
  });
}
