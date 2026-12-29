import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:study_core/study_core.dart';

import 'study_ai_candidates.dart';
import 'study_ai_config.dart';
import 'study_ai_prompts.dart';

class StudyAiException implements Exception {
  const StudyAiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Validated result of one AI analysis request, before persistence.
class StudyAiResult {
  const StudyAiResult({
    required this.model,
    required this.promptVersion,
    required this.generatedAt,
    required this.rawResponse,
    required this.answer,
    required this.explanationMarkdown,
    required this.suggestedLinks,
    required this.insufficientBasis,
    required this.droppedSuggestions,
  });

  final String model;
  final String promptVersion;
  final DateTime generatedAt;
  final String rawResponse;
  final String answer;
  final String explanationMarkdown;
  final List<AiSuggestedLink> suggestedLinks;
  final bool insufficientBasis;

  /// Human-readable reasons for invalid or unknown suggestions that were
  /// discarded during local validation.
  final List<String> droppedSuggestions;

  bool hasAnswerConflict(String? originalAnswer) {
    final original = originalAnswer?.trim() ?? '';
    final ai = answer.trim();
    if (original.isEmpty || ai.isEmpty) return false;
    String normalize(String value) =>
        value.replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    return normalize(original) != normalize(ai);
  }

  AiGeneration toGeneration({required String id}) {
    return AiGeneration(
      id: id,
      model: model,
      promptVersion: promptVersion,
      generatedAt: generatedAt.toUtc().toIso8601String(),
      rawResponse: rawResponse,
      answer: answer,
      explanationMarkdown: explanationMarkdown,
      suggestedLinks: suggestedLinks,
      insufficientBasis: insufficientBasis,
      adopted: true,
    );
  }
}

abstract class StudyAiClient {
  Future<String> complete({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required Duration timeout,
  });
}

/// An image attached to a multimodal chat request.
class StudyAiImage {
  const StudyAiImage({required this.base64, required this.mime});

  /// Standard base64 payload without a `data:` URL prefix.
  final String base64;
  final String mime;
}

/// Optional capability of an OpenAI-compatible chat client: sending images
/// alongside the text prompt to a vision-capable model. Kept separate from
/// [StudyAiClient] so text-only clients and test fakes remain valid.
abstract class StudyAiVisionClient {
  Future<String> completeWithImages({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required List<StudyAiImage> images,
    required Duration timeout,
    int? maxTokens,
  });
}

/// Sends a minimal OpenAI-compatible chat-completions request and returns the
/// raw assistant message content. API keys and headers are never logged or
/// included in thrown errors.
class HttpStudyAiClient implements StudyAiClient, StudyAiVisionClient {
  HttpStudyAiClient({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? http.Client.new;

  final http.Client Function() _clientFactory;

  @override
  Future<String> complete({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required Duration timeout,
  }) {
    return _post(
      config: config,
      systemPrompt: systemPrompt,
      userContent: userPrompt,
      timeout: timeout,
      maxTokens: null,
    );
  }

  @override
  Future<String> completeWithImages({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required List<StudyAiImage> images,
    required Duration timeout,
    int? maxTokens,
  }) {
    final Object userContent;
    if (images.isEmpty) {
      userContent = userPrompt;
    } else {
      userContent = <Map<String, Object?>>[
        {'type': 'text', 'text': userPrompt},
        for (final image in images)
          {
            'type': 'image_url',
            'image_url': {'url': 'data:${image.mime};base64,${image.base64}'},
          },
      ];
    }
    return _post(
      config: config,
      systemPrompt: systemPrompt,
      userContent: userContent,
      timeout: timeout,
      maxTokens: maxTokens,
    );
  }

  Future<String> _post({
    required StudyAiConfig config,
    required String systemPrompt,
    required Object userContent,
    required Duration timeout,
    required int? maxTokens,
  }) async {
    final validationError = config.validate();
    if (validationError != null) throw StudyAiException(validationError);
    final endpoint = config.endpointUri;
    if (endpoint == null) throw const StudyAiException('Base URL 格式无效。');
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };
    final apiKey = config.apiKey.trim();
    if (apiKey.isNotEmpty) headers['Authorization'] = 'Bearer $apiKey';
    final body = jsonEncode({
      'model': config.model.trim(),
      'stream': false,
      'temperature': 0.2,
      if (maxTokens != null) 'max_tokens': maxTokens,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userContent},
      ],
    });

    final client = _clientFactory();
    try {
      final response = await client
          .post(endpoint, headers: headers, body: body)
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StudyAiException(
          'AI 服务返回 HTTP ${response.statusCode}：${_snippet(response.body)}',
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const StudyAiException('AI 服务响应不是有效的 JSON 对象。');
      }
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) {
        throw const StudyAiException('AI 服务响应缺少 choices。');
      }
      final first = choices.first;
      if (first is! Map<String, dynamic>) {
        throw const StudyAiException('AI 服务响应 choices 格式无效。');
      }
      final message = first['message'];
      if (message is! Map<String, dynamic> || message['content'] is! String) {
        throw const StudyAiException('AI 服务响应缺少 message.content。');
      }
      return message['content'] as String;
    } on StudyAiException {
      rethrow;
    } on TimeoutException {
      throw StudyAiException('AI 请求超时（${timeout.inSeconds} 秒），请检查网络或模型服务后重试。');
    } on SocketException {
      throw const StudyAiException('无法连接 AI 服务，请检查 Base URL、网络和本地服务是否已启动。');
    } on HandshakeException {
      throw const StudyAiException('AI 服务安全连接失败，请检查 HTTPS 证书或 Base URL。');
    } on http.ClientException {
      throw const StudyAiException('AI 网络请求失败，请检查 Base URL 和网络连接。');
    } on FormatException {
      throw const StudyAiException('AI 服务返回了无法解析的响应。');
    } finally {
      client.close();
    }
  }

  String _snippet(String body) {
    var text = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length > 260) text = '${text.substring(0, 260)}…';
    return text.isEmpty ? '（无响应正文）' : text;
  }
}

/// Parses and validates the model's JSON answer locally. Suggested link IDs
/// outside [candidateIds] are discarded and reported; malformed protocol
/// fields reject the whole result.
StudyAiResult parseStudyAiResponse({
  required String rawResponse,
  required StudyAiConfig config,
  required Set<String> candidateIds,
  required DateTime generatedAt,
  String promptVersion = studyAiPromptVersion,
}) {
  var cleaned = rawResponse.trim();
  if (cleaned.startsWith('\uFEFF')) cleaned = cleaned.substring(1);
  if (cleaned.startsWith('```')) {
    final firstNewline = cleaned.indexOf('\n');
    cleaned = firstNewline < 0 ? '' : cleaned.substring(firstNewline + 1);
    if (cleaned.trimRight().endsWith('```')) {
      cleaned = cleaned.trimRight();
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }
    cleaned = cleaned.trim();
  }
  final dynamic decoded;
  try {
    decoded = jsonDecode(cleaned);
  } on FormatException catch (error) {
    throw StudyAiException('AI 返回的不是合法 JSON：${error.message}');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const StudyAiException('AI 返回的 JSON 顶层必须是对象。');
  }
  final answer = decoded['answer'];
  final explanation = decoded['explanation_markdown'];
  final insufficient = decoded['insufficient_basis'];
  final linksRaw = decoded['suggested_links'];
  if (answer is! String) {
    throw const StudyAiException('AI 返回字段 answer 缺失或不是字符串。');
  }
  if (explanation is! String) {
    throw const StudyAiException('AI 返回字段 explanation_markdown 缺失或不是字符串。');
  }
  if (insufficient is! bool) {
    throw const StudyAiException('AI 返回字段 insufficient_basis 缺失或不是布尔值。');
  }
  if (linksRaw is! List) {
    throw const StudyAiException('AI 返回字段 suggested_links 缺失或不是数组。');
  }

  final validLinks = <AiSuggestedLink>[];
  final seenIds = <String>{};
  final dropped = <String>[];
  for (var i = 0; i < linksRaw.length; i++) {
    final item = linksRaw[i];
    if (item is! Map<String, dynamic>) {
      dropped.add('suggested_links[$i] 不是对象');
      continue;
    }
    final id = item['knowledge_point_id'];
    final reason = item['reason'];
    final confidence = item['confidence'];
    if (id is! String ||
        id.trim().isEmpty ||
        reason is! String ||
        reason.trim().isEmpty ||
        confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1) {
      dropped.add('suggested_links[$i] 字段类型或取值无效');
      continue;
    }
    final trimmedId = id.trim();
    if (!candidateIds.contains(trimmedId)) {
      dropped.add('建议引用了不存在或不在候选内的知识点：$trimmedId');
      continue;
    }
    if (!seenIds.add(trimmedId)) {
      dropped.add('建议重复引用知识点：$trimmedId');
      continue;
    }
    validLinks.add(
      AiSuggestedLink(
        knowledgePointId: trimmedId,
        reason: reason.trim(),
        confidence: confidence,
      ),
    );
  }
  validLinks.sort((a, b) => a.knowledgePointId.compareTo(b.knowledgePointId));
  return StudyAiResult(
    model: config.model.trim(),
    promptVersion: promptVersion,
    generatedAt: generatedAt.toUtc(),
    rawResponse: rawResponse,
    answer: answer.trim(),
    explanationMarkdown: explanation.trim(),
    suggestedLinks: List.unmodifiable(validLinks),
    insufficientBasis: insufficient,
    droppedSuggestions: List.unmodifiable(dropped),
  );
}

class StudyAiService {
  StudyAiService({
    required this.store,
    required this.client,
    DateTime Function()? now,
    this.analysisTimeout = const Duration(seconds: 60),
    this.testTimeout = const Duration(seconds: 20),
  }) : _now = now ?? DateTime.now;

  final StudyAiConfigStore store;
  final StudyAiClient client;
  final Duration analysisTimeout;
  final Duration testTimeout;
  final DateTime Function() _now;

  Future<void> testConnection(StudyAiConfig config) async {
    final error = config.validate();
    if (error != null) throw StudyAiException(error);
    await client.complete(
      config: config,
      systemPrompt: '你是连通性测试助手。',
      userPrompt: '请只回复 OK。',
      timeout: testTimeout,
    );
  }

  Future<StudyAiResult> analyzeQuestion({
    required StudyAiConfig config,
    required Question question,
    required String paperTitle,
    required String paperGrade,
    required String paperSubject,
    required List<KnowledgePoint> knowledgePoints,
    required List<String> existingLinkedIds,
    int maxCandidates = 8,
  }) async {
    final error = config.validate();
    if (error != null) throw StudyAiException(error);
    final candidates = selectStudyAiCandidates(
      question: question,
      grade: paperGrade,
      subject: paperSubject,
      knowledgePoints: knowledgePoints,
      existingLinkedIds: existingLinkedIds,
      maxCandidates: maxCandidates,
    );
    final raw = await client.complete(
      config: config,
      systemPrompt: studyAiSystemPrompt,
      userPrompt: buildStudyAiUserPrompt(
        question: question,
        paperTitle: paperTitle,
        paperGrade: paperGrade,
        paperSubject: paperSubject,
        candidates: candidates,
      ),
      timeout: analysisTimeout,
    );
    return parseStudyAiResponse(
      rawResponse: raw,
      config: config,
      candidateIds: {for (final point in candidates) point.id},
      generatedAt: _now(),
      promptVersion: studyAiPromptVersion,
    );
  }
}

/// Shared production dependencies for AI settings and question analysis.
class StudyAiDependencies {
  StudyAiDependencies({required this.store, required this.service});

  factory StudyAiDependencies.production() {
    final store = SecureStudyAiConfigStore();
    return StudyAiDependencies(
      store: store,
      service: StudyAiService(store: store, client: HttpStudyAiClient()),
    );
  }

  final StudyAiConfigStore store;
  final StudyAiService service;
}
