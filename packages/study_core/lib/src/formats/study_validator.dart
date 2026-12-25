import 'dart:convert';
import 'dart:typed_data';

import 'package:json_schema/json_schema.dart';

import '../data/study_models.dart';
import 'study_asset_codec.dart';

/// Parses and validates study JSON against the same Draft-07 schemas that are
/// shipped in `docs/study/formats/`, then applies cross-field/ID checks that
/// JSON Schema cannot express.
class StudyValidator {
  StudyValidator._(this._knowledgeBaseSchema, this._questionBankSchema);

  final JsonSchema _knowledgeBaseSchema;
  final JsonSchema _questionBankSchema;

  static const String knowledgeBaseSchemaAsset =
      'docs/study/formats/knowledge_base.schema.json';
  static const String questionBankSchemaAsset =
      'docs/study/formats/question_bank.schema.json';

  factory StudyValidator.fromSchemaText({
    required String knowledgeBaseSchemaText,
    required String questionBankSchemaText,
  }) {
    return StudyValidator._(
      JsonSchema.create(jsonDecode(knowledgeBaseSchemaText)),
      JsonSchema.create(jsonDecode(questionBankSchemaText)),
    );
  }

  StudyValidationResult validateBytes(Uint8List bytes, {String? sourceName}) {
    if (bytes.length > StudyLimits.maxImportBytes) {
      return StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$',
            code: 'file_too_large',
            message:
                '文件为 ${bytes.length} 字节，超过上限 ${StudyLimits.maxImportBytes} 字节（32 MiB）。',
          ),
        ],
      );
    }
    if (bytes.isEmpty) {
      return const StudyValidationResult(
        errors: [StudyIssue(path: r'$', code: 'empty_file', message: '文件为空。')],
      );
    }

    late final String text;
    try {
      text = utf8.decode(bytes, allowMalformed: false);
    } on FormatException catch (error) {
      return StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$',
            code: 'invalid_utf8',
            message: '文件不是有效的 UTF-8：${error.message}',
          ),
        ],
      );
    }
    return validateText(text, sourceName: sourceName);
  }

  StudyValidationResult validateText(String text, {String? sourceName}) {
    final source = text.startsWith('\uFEFF') ? text.substring(1) : text;
    if (source.trim().isEmpty) {
      return const StudyValidationResult(
        errors: [StudyIssue(path: r'$', code: 'empty_file', message: '文件为空。')],
      );
    }

    late final dynamic decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      final offset = error.offset;
      var location = '';
      if (offset != null) {
        final before = source.substring(0, offset.clamp(0, source.length));
        final line = '\n'.allMatches(before).length + 1;
        final lineStart = before.lastIndexOf('\n') + 1;
        final column = before.length - lineStart + 1;
        location = '（第 $line 行，第 $column 列）';
      }
      return StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$',
            code: 'json_syntax_error',
            message: 'JSON 语法错误$location：${error.message}',
          ),
        ],
      );
    }

    if (decoded is! Map) {
      return const StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$',
            code: 'root_not_object',
            message: 'JSON 根必须是对象。',
          ),
        ],
      );
    }
    final root = decoded.cast<String, dynamic>();

    final schemaVersion = root['schema_version'];
    if (schemaVersion != null && schemaVersion != studySchemaVersion) {
      return StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$.schema_version',
            code: 'unsupported_schema_version',
            message:
                '不支持的 schema_version：${jsonEncode(schemaVersion)}；当前仅支持 "$studySchemaVersion"。',
          ),
        ],
      );
    }

    final rawType = root['type'];
    final type = rawType is String
        ? StudyDocumentType.fromWireName(rawType)
        : null;
    if (root.containsKey('type') && type == null) {
      return StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$.type',
            code: 'unsupported_document_type',
            message:
                '不支持的 type：${jsonEncode(root['type'])}；只支持 "knowledge_base" 或 "question_bank"。',
          ),
        ],
      );
    }
    if (type == null) {
      // Let the schema validator report the missing required field.
      return const StudyValidationResult(
        errors: [
          StudyIssue(
            path: r'$.type',
            code: 'missing_required_field',
            message: '缺少必填字段“type”。',
          ),
        ],
      );
    }

    final schema = type == StudyDocumentType.knowledgeBase
        ? _knowledgeBaseSchema
        : _questionBankSchema;
    final collector = _IssueCollector();
    _collectSchemaIssues(
      collector,
      schema.validate(root, validateFormats: true),
      root,
    );
    if (collector.errors.isNotEmpty) {
      return StudyValidationResult(errors: collector.errors);
    }

    final assets = _validateAndDecodeAssets(root, collector);
    if (type == StudyDocumentType.knowledgeBase) {
      return _validateKnowledgeBase(root, assets, collector);
    }
    return _validateQuestionBank(root, assets, collector);
  }

  void _collectSchemaIssues(
    _IssueCollector collector,
    ValidationResults results,
    Map<String, dynamic> root,
  ) {
    final errors = results.errors;
    // The package emits missing-required errors twice: once on the parent and
    // once on the missing property. Keep the more useful property path only.
    for (final error in errors) {
      final message = error.message;
      final missingMatch = RegExp(r'^required prop missing: ([^ ]+) ')
          .firstMatch(message);
      var path = _pointerToJsonPath(error.instancePath);
      String code;
      String displayMessage;
      if (message.contains('allOf violated')) {
        if (error.instancePath.isEmpty) {
          collector.error(
            r'$.papers',
            'schema_violation',
            'questions 非空时，papers 至少需要一项有效试卷。',
          );
          continue;
        }
        final questionIndex = RegExp(r'^/questions/(\d+)$')
            .firstMatch(error.instancePath)
            ?.group(1);
        if (questionIndex != null) {
          final index = int.parse(questionIndex);
          final questions = root['questions'];
          final question = questions is List && index < questions.length
              ? questions[index]
              : null;
          if (question is Map &&
              question['type'] is String &&
              (question['type'] == 'single_choice' ||
                  question['type'] == 'multiple_choice') &&
              !question.containsKey('options')) {
            collector.error(
              '\$.questions[$index].options',
              'missing_required_field',
              '单选题和多选题必须提供 options。',
            );
            continue;
          }
        }
      }
      if (missingMatch != null) {
        if (!error.instancePath.endsWith('/${missingMatch.group(1)}')) {
          // Drop the duplicate parent-object error.
          continue;
        }
        code = 'missing_required_field';
        displayMessage = '缺少必填字段“${missingMatch.group(1)}”。';
      } else {
        final additionalMatch = RegExp(r'^unallowed additional property (.+)$')
            .firstMatch(message);
        if (additionalMatch != null) {
          code = 'unknown_field';
          final key = additionalMatch.group(1)!;
          path = _appendProperty(path, key);
          displayMessage = '不允许的未知字段“$key”。';
        } else {
          code = 'schema_violation';
          displayMessage = 'Schema 校验失败：$message';
        }
      }
      collector.error(path, code, displayMessage);
    }
  }

  Map<String, StudyAsset> _validateAndDecodeAssets(
    Map<String, dynamic> root,
    _IssueCollector collector,
  ) {
    final rawAssets = root['assets'] as Map<String, dynamic>? ?? const {};
    final result = <String, StudyAsset>{};
    final byHash = <String, String>{};
    for (final entry in rawAssets.entries) {
      final id = entry.key;
      final asset = entry.value as Map<String, dynamic>;
      final basePath = _appendProperty(r'$.assets', id);
      final dataPath = '$basePath.data_base64';
      final mime = asset['mime'] as String;
      final encoded = asset['data_base64'] as String;
      final bytes = decodeCanonicalBase64(encoded);
      if (bytes == null) {
        collector.error(
          dataPath,
          'invalid_base64',
          '附件不是规范的带填充标准 Base64（不允许空白或 URL-safe 变体）。',
        );
        continue;
      }
      if (bytes.length > StudyLimits.maxAssetBytes) {
        collector.error(
          dataPath,
          'asset_too_large',
          '附件大小为 ${bytes.length} 字节，超过单个附件 ${StudyLimits.maxAssetBytes} 字节（8 MiB）的上限。',
        );
        continue;
      }
      if (!assetBytesMatchMime(bytes, mime)) {
        collector.error(
          dataPath,
          'asset_mime_mismatch',
          '附件内容的文件头与声明的 MIME“$mime”不一致。',
        );
        continue;
      }
      final hash = sha256Hex(bytes);
      final previous = byHash[hash];
      if (previous != null) {
        collector.warning(
          basePath,
          'duplicate_asset_content',
          '附件内容与“$previous”相同，将按 SHA-256 共用同一个本地内容文件。',
        );
      } else {
        byHash[hash] = id;
      }
      result[id] = StudyAsset(id: id, mime: mime, bytes: bytes);
    }
    return result;
  }

  StudyValidationResult _validateKnowledgeBase(
    Map<String, dynamic> root,
    Map<String, StudyAsset> assets,
    _IssueCollector collector,
  ) {
    final rawPoints = (root['knowledge_points'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    _checkDuplicateIds(
      rawPoints,
      'knowledge_points',
      collector,
      pathSuffix: 'id',
    );
    final assetIds = assets.keys.toSet();
    for (var i = 0; i < rawPoints.length; i++) {
      final point = rawPoints[i];
      final ids = (point['asset_ids'] as List<dynamic>? ?? const [])
          .cast<String>();
      for (var j = 0; j < ids.length; j++) {
        if (!assetIds.contains(ids[j])) {
          collector.error(
            r'$.knowledge_points'
                '[$i].asset_ids[$j]',
            'unknown_asset',
            'asset_ids 引用了顶层 assets 中不存在的资源“${ids[j]}”。',
          );
        }
      }
    }
    if (collector.errors.isNotEmpty) {
      return StudyValidationResult(errors: collector.errors);
    }
    try {
      return StudyValidationResult(
        document: KnowledgeBaseDocument.fromJson(root, assets),
        warnings: collector.warnings,
      );
    } catch (error) {
      collector.error(
        r'$',
        'invalid_document',
        'JSON 通过 Schema，但无法转换为知识库模型：$error',
      );
      return StudyValidationResult(errors: collector.errors);
    }
  }

  StudyValidationResult _validateQuestionBank(
    Map<String, dynamic> root,
    Map<String, StudyAsset> assets,
    _IssueCollector collector,
  ) {
    final rawPapers = (root['papers'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final rawQuestions = (root['questions'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    _checkDuplicateIds(rawPapers, 'papers', collector, pathSuffix: 'id');
    _checkDuplicateIds(rawQuestions, 'questions', collector, pathSuffix: 'id');

    final paperIds = rawPapers.map((paper) => paper['id'] as String).toSet();
    final assetIds = assets.keys.toSet();
    final aiGenerationIds = <String, String>{};
    for (var i = 0; i < rawQuestions.length; i++) {
      final question = rawQuestions[i];
      final paperId = question['paper_id'] as String;
      if (!paperIds.contains(paperId)) {
        collector.error(
          r'$.questions'
              '[$i].paper_id',
          'unknown_paper',
          'paper_id 引用了不存在的试卷“$paperId”。',
        );
      }
      final referencedAssets = (question['asset_ids'] as List<dynamic>? ?? [])
          .cast<String>();
      for (var j = 0; j < referencedAssets.length; j++) {
        if (!assetIds.contains(referencedAssets[j])) {
          collector.error(
            r'$.questions'
                '[$i].asset_ids[$j]',
            'unknown_asset',
            'asset_ids 引用了顶层 assets 中不存在的资源“${referencedAssets[j]}”。',
          );
        }
      }
      final options = (question['options'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final labels = <String, int>{};
      for (var j = 0; j < options.length; j++) {
        final label = options[j]['label'] as String;
        if (labels.containsKey(label)) {
          collector.error(
            r'$.questions'
                '[$i].options[$j].label',
            'duplicate_option_label',
            '选项标签“$label”在同一题内重复（首次出现在 options[${labels[label]}]）。',
          );
        } else {
          labels[label] = j;
        }
      }
      _validatePersonal(question, i, collector, aiGenerationIds);
    }
    if (collector.errors.isNotEmpty) {
      return StudyValidationResult(errors: collector.errors);
    }
    try {
      return StudyValidationResult(
        document: QuestionBankDocument.fromJson(root, assets),
        warnings: collector.warnings,
      );
    } catch (error) {
      collector.error(
        r'$',
        'invalid_document',
        'JSON 通过 Schema，但无法转换为题库模型：$error',
      );
      return StudyValidationResult(errors: collector.errors);
    }
  }

  void _validatePersonal(
    Map<String, dynamic> question,
    int questionIndex,
    _IssueCollector collector,
    Map<String, String> aiGenerationIds,
  ) {
    final personal = question['personal'] as Map<String, dynamic>?;
    if (personal == null) return;
    final links = (personal['links'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final seenLinks = <String, int>{};
    for (var j = 0; j < links.length; j++) {
      final link = links[j];
      final kpId = link['knowledge_point_id'] as String;
      final path =
          r'$.questions'
          '[$questionIndex].personal.links[$j]';
      if (seenLinks.containsKey(kpId)) {
        collector.error(
          '$path.knowledge_point_id',
          'duplicate_personal_link',
          '同一题目的 personal.links 中知识点“$kpId”重复。',
        );
      } else {
        seenLinks[kpId] = j;
      }
      final createdAt = link['created_at'] as String?;
      if (createdAt != null && !_isRfc3339(createdAt)) {
        collector.error(
          '$path.created_at',
          'invalid_datetime',
          'created_at 必须是带时区的 RFC 3339 日期时间。',
        );
      }
    }

    final generations = (personal['ai_generations'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    var adoptedCount = 0;
    for (var j = 0; j < generations.length; j++) {
      final generation = generations[j];
      final path =
          r'$.questions'
          '[$questionIndex].personal.ai_generations[$j]';
      final id = generation['id'] as String;
      final previous = aiGenerationIds[id];
      if (previous != null) {
        collector.error(
          '$path.id',
          'duplicate_ai_generation_id',
          'AI 生成记录 ID“$id”重复（首次出现在 $previous）。',
        );
      } else {
        aiGenerationIds[id] = path;
      }
      if (generation['generated_at'] is String &&
          !_isRfc3339(generation['generated_at'] as String)) {
        collector.error(
          '$path.generated_at',
          'invalid_datetime',
          'generated_at 必须是带时区的 RFC 3339 日期时间。',
        );
      }
      if (generation['adopted'] == true) adoptedCount++;
      final suggested = (generation['suggested_links'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final seenSuggested = <String, int>{};
      for (var k = 0; k < suggested.length; k++) {
        final kpId = suggested[k]['knowledge_point_id'] as String;
        if (seenSuggested.containsKey(kpId)) {
          collector.error(
            '$path.suggested_links[$k].knowledge_point_id',
            'duplicate_ai_suggested_link',
            '同一次 AI 生成记录中知识点“$kpId”重复。',
          );
        } else {
          seenSuggested[kpId] = k;
        }
      }
    }
    if (adoptedCount > 1) {
      collector.error(
        r'$.questions'
            '[$questionIndex].personal.ai_generations',
        'multiple_adopted_ai_generations',
        '同一题目至多只能有一条 adopted=true 的 AI 生成记录。',
      );
    }
  }

  void _checkDuplicateIds(
    List<Map<String, dynamic>> items,
    String collection,
    _IssueCollector collector, {
    String pathSuffix = 'id',
  }) {
    final firstIndex = <String, int>{};
    for (var i = 0; i < items.length; i++) {
      final id = items[i]['id'] as String;
      if (firstIndex.containsKey(id)) {
        collector.error(
          '\$.$collection[$i].$pathSuffix',
          'duplicate_id',
          'ID“$id”在 $collection 中重复（首次出现在 ${collection}[${firstIndex[id]}]）。',
        );
      } else {
        firstIndex[id] = i;
      }
    }
  }

  bool _isRfc3339(String value) {
    if (!RegExp(
      r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$',
    ).hasMatch(value)) {
      return false;
    }
    return DateTime.tryParse(value) != null;
  }
}

class _IssueCollector {
  final List<StudyIssue> errors = [];
  final List<StudyIssue> warnings = [];
  final Set<String> _seen = {};

  void error(String path, String code, String message) {
    if (_seen.add('E|$path|$code|$message')) {
      errors.add(
        StudyIssue(
          path: path,
          code: code,
          message: message,
          severity: StudyIssueSeverity.error,
        ),
      );
    }
  }

  void warning(String path, String code, String message) {
    if (_seen.add('W|$path|$code|$message')) {
      warnings.add(
        StudyIssue(
          path: path,
          code: code,
          message: message,
          severity: StudyIssueSeverity.warning,
        ),
      );
    }
  }
}

String _pointerToJsonPath(String pointer) {
  if (pointer.isEmpty) return r'$';
  if (pointer.startsWith(r'$')) return pointer;
  if (!pointer.startsWith('/')) return '\$.$pointer';
  var path = r'$';
  String? previousSegment;
  for (final rawSegment in pointer.substring(1).split('/')) {
    final segment = rawSegment.replaceAll('~1', '/').replaceAll('~0', '~');
    if (RegExp(r'^\d+$').hasMatch(segment) &&
        _jsonArraySegmentNames.contains(previousSegment)) {
      path += '[$segment]';
    } else if (RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(segment)) {
      path += '.$segment';
    } else {
      path += '[${jsonEncode(segment)}]';
    }
    previousSegment = segment;
  }
  return path;
}

const Set<String> _jsonArraySegmentNames = {
  'knowledge_points',
  'papers',
  'questions',
  'options',
  'chapter_path',
  'keywords',
  'prerequisite_ids',
  'related_ids',
  'asset_ids',
  'knowledge_point_ids',
  'links',
  'ai_generations',
  'suggested_links',
};

String _appendProperty(String parent, String key) {
  if (RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(key)) {
    return '$parent.$key';
  }
  return '$parent[${jsonEncode(key)}]';
}
