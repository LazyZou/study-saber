import 'dart:convert';
import 'dart:typed_data';

/// The on-disk JSON format version supported by this build.
const String studySchemaVersion = '1.0';

/// Safety limits applied before parsing or decoding a study JSON file.
class StudyLimits {
  static const int maxImportBytes = 32 * 1024 * 1024;
  static const int maxAssetBytes = 8 * 1024 * 1024;
  static const int maxAssets = 200;
}

enum StudyDocumentType {
  knowledgeBase('knowledge_base', '知识库'),
  questionBank('question_bank', '题库');

  const StudyDocumentType(this.wireName, this.label);

  final String wireName;
  final String label;

  static StudyDocumentType? fromWireName(String? value) {
    for (final type in values) {
      if (type.wireName == value) return type;
    }
    return null;
  }
}

enum StudyQuestionType {
  singleChoice('single_choice'),
  multipleChoice('multiple_choice'),
  trueFalse('true_false'),
  fillBlank('fill_blank'),
  shortAnswer('short_answer'),
  calculation('calculation'),
  proof('proof'),
  application('application'),
  other('other');

  const StudyQuestionType(this.wireName);

  final String wireName;

  bool get isChoice =>
      this == StudyQuestionType.singleChoice ||
      this == StudyQuestionType.multipleChoice;

  static StudyQuestionType fromWireName(String value) =>
      values.firstWhere((type) => type.wireName == value);
}

enum StudyLinkSource {
  imported('imported'),
  manual('manual'),
  ai('ai');

  const StudyLinkSource(this.wireName);

  final String wireName;

  static StudyLinkSource fromWireName(String value) =>
      values.firstWhere((source) => source.wireName == value);
}

enum StudyLinkStatus {
  suggested('suggested'),
  confirmed('confirmed'),
  ignored('ignored');

  const StudyLinkStatus(this.wireName);

  final String wireName;

  static StudyLinkStatus fromWireName(String value) =>
      values.firstWhere((status) => status.wireName == value);
}

enum StudyIssueSeverity { error, warning }

class StudyIssue {
  const StudyIssue({
    required this.path,
    required this.code,
    required this.message,
    this.severity = StudyIssueSeverity.error,
  });

  /// A JSONPath-like location such as `$.questions[0].options`.
  final String path;
  final String code;
  final String message;
  final StudyIssueSeverity severity;

  bool get isError => severity == StudyIssueSeverity.error;
  bool get isWarning => severity == StudyIssueSeverity.warning;

  Map<String, dynamic> toJson() => {
    'path': path,
    'code': code,
    'message': message,
    'severity': severity.name,
  };

  @override
  String toString() => '[$code] $path: $message';
}

class StudyValidationResult {
  const StudyValidationResult({
    this.document,
    this.errors = const [],
    this.warnings = const [],
  });

  final StudyDocument? document;
  final List<StudyIssue> errors;
  final List<StudyIssue> warnings;

  bool get isValid => errors.isEmpty && document != null;
}

String? _optionalString(Map<String, dynamic> json, String key) =>
    json[key] as String?;

String _requiredString(Map<String, dynamic> json, String key) =>
    json[key] as String;

int? _optionalInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is int) return value;
  // Draft-07 considers integral JSON numbers such as `2.0` valid integers.
  if (value is num && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw FormatException('字段 $key 不是整数：$value');
}

num? _optionalNumber(Map<String, dynamic> json, String key) =>
    json[key] as num?;

List<String> _stringList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return const [];
  return List<String>.unmodifiable(value.cast<String>());
}

void _putIfNotNull(Map<String, dynamic> json, String key, Object? value) {
  if (value != null) json[key] = value;
}

void _putIfNotEmpty(Map<String, dynamic> json, String key, List<String> value) {
  if (value.isNotEmpty) json[key] = value;
}

List<String> _sortedUnique(List<String> values) {
  final sorted = values.toSet().toList()..sort();
  return sorted;
}

class KnowledgePoint {
  const KnowledgePoint({
    required this.id,
    required this.grade,
    required this.subject,
    this.textbookVersion,
    this.volume,
    this.chapterPath = const [],
    required this.title,
    this.summary,
    required this.content,
    this.keywords = const [],
    this.difficulty,
    this.prerequisiteIds = const [],
    this.relatedIds = const [],
    this.assetIds = const [],
    this.source,
  });

  final String id;
  final String grade;
  final String subject;
  final String? textbookVersion;
  final String? volume;
  final List<String> chapterPath;
  final String title;
  final String? summary;
  final String content;
  final List<String> keywords;
  final int? difficulty;
  final List<String> prerequisiteIds;
  final List<String> relatedIds;
  final List<String> assetIds;
  final String? source;

  factory KnowledgePoint.fromJson(Map<String, dynamic> json) {
    return KnowledgePoint(
      id: _requiredString(json, 'id'),
      grade: _requiredString(json, 'grade'),
      subject: _requiredString(json, 'subject'),
      textbookVersion: _optionalString(json, 'textbook_version'),
      volume: _optionalString(json, 'volume'),
      chapterPath: _stringList(json, 'chapter_path'),
      title: _requiredString(json, 'title'),
      summary: _optionalString(json, 'summary'),
      content: _requiredString(json, 'content'),
      keywords: _stringList(json, 'keywords'),
      difficulty: _optionalInt(json, 'difficulty'),
      prerequisiteIds: _stringList(json, 'prerequisite_ids'),
      relatedIds: _stringList(json, 'related_ids'),
      assetIds: _stringList(json, 'asset_ids'),
      source: _optionalString(json, 'source'),
    );
  }

  /// Canonical export form: deterministic reference order and omitted empties.
  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'id': id,
      'grade': grade,
      'subject': subject,
    };
    _putIfNotNull(json, 'textbook_version', textbookVersion);
    _putIfNotNull(json, 'volume', volume);
    _putIfNotEmpty(json, 'chapter_path', chapterPath);
    json['title'] = title;
    _putIfNotNull(json, 'summary', summary);
    json['content'] = content;
    _putIfNotEmpty(json, 'keywords', keywords);
    _putIfNotNull(json, 'difficulty', difficulty);
    _putIfNotEmpty(json, 'prerequisite_ids', _sortedUnique(prerequisiteIds));
    _putIfNotEmpty(json, 'related_ids', _sortedUnique(relatedIds));
    _putIfNotEmpty(json, 'asset_ids', _sortedUnique(assetIds));
    _putIfNotNull(json, 'source', source);
    return json;
  }
}

class StudyAsset {
  const StudyAsset({required this.id, required this.mime, required this.bytes});

  final String id;
  final String mime;
  final Uint8List bytes;

  String get base64Data => base64Encode(bytes);

  factory StudyAsset.fromJson(String id, Map<String, dynamic> json) {
    return StudyAsset(
      id: id,
      mime: _requiredString(json, 'mime'),
      bytes: Uint8List.fromList(
        base64Decode(_requiredString(json, 'data_base64')),
      ),
    );
  }

  Map<String, dynamic> toJson() => {'mime': mime, 'data_base64': base64Data};
}

class QuestionPaper {
  const QuestionPaper({
    required this.id,
    required this.title,
    required this.grade,
    required this.subject,
    this.term,
    this.year,
    this.examType,
    this.totalScore,
    this.durationMinutes,
  });

  final String id;
  final String title;
  final String grade;
  final String subject;
  final String? term;
  final int? year;
  final String? examType;
  final num? totalScore;
  final int? durationMinutes;

  factory QuestionPaper.fromJson(Map<String, dynamic> json) {
    return QuestionPaper(
      id: _requiredString(json, 'id'),
      title: _requiredString(json, 'title'),
      grade: _requiredString(json, 'grade'),
      subject: _requiredString(json, 'subject'),
      term: _optionalString(json, 'term'),
      year: _optionalInt(json, 'year'),
      examType: _optionalString(json, 'exam_type'),
      totalScore: _optionalNumber(json, 'total_score'),
      durationMinutes: _optionalInt(json, 'duration_minutes'),
    );
  }

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'id': id,
      'title': title,
      'grade': grade,
      'subject': subject,
    };
    _putIfNotNull(json, 'term', term);
    _putIfNotNull(json, 'year', year);
    _putIfNotNull(json, 'exam_type', examType);
    _putIfNotNull(json, 'total_score', totalScore);
    _putIfNotNull(json, 'duration_minutes', durationMinutes);
    return json;
  }
}

class QuestionOption {
  const QuestionOption({required this.label, required this.text});

  final String label;
  final String text;

  factory QuestionOption.fromJson(Map<String, dynamic> json) => QuestionOption(
    label: _requiredString(json, 'label'),
    text: _requiredString(json, 'text'),
  );

  Map<String, dynamic> toJson() => {'label': label, 'text': text};
}

class PersonalLink {
  const PersonalLink({
    required this.knowledgePointId,
    required this.source,
    required this.status,
    this.reason,
    this.confidence,
    this.createdAt,
  });

  final String knowledgePointId;
  final StudyLinkSource source;
  final StudyLinkStatus status;
  final String? reason;
  final num? confidence;
  final String? createdAt;

  factory PersonalLink.fromJson(Map<String, dynamic> json) => PersonalLink(
    knowledgePointId: _requiredString(json, 'knowledge_point_id'),
    source: StudyLinkSource.fromWireName(_requiredString(json, 'source')),
    status: StudyLinkStatus.fromWireName(_requiredString(json, 'status')),
    reason: _optionalString(json, 'reason'),
    confidence: _optionalNumber(json, 'confidence'),
    createdAt: _optionalString(json, 'created_at'),
  );

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'knowledge_point_id': knowledgePointId,
      'source': source.wireName,
      'status': status.wireName,
    };
    _putIfNotNull(json, 'reason', reason);
    _putIfNotNull(json, 'confidence', confidence);
    _putIfNotNull(json, 'created_at', createdAt);
    return json;
  }
}

class AiSuggestedLink {
  const AiSuggestedLink({
    required this.knowledgePointId,
    required this.reason,
    required this.confidence,
  });

  final String knowledgePointId;
  final String reason;
  final num confidence;

  factory AiSuggestedLink.fromJson(Map<String, dynamic> json) =>
      AiSuggestedLink(
        knowledgePointId: _requiredString(json, 'knowledge_point_id'),
        reason: _requiredString(json, 'reason'),
        confidence: _optionalNumber(json, 'confidence')!,
      );

  Map<String, dynamic> toJson() => {
    'knowledge_point_id': knowledgePointId,
    'reason': reason,
    'confidence': confidence,
  };
}

class AiGeneration {
  const AiGeneration({
    required this.id,
    required this.model,
    required this.promptVersion,
    required this.generatedAt,
    required this.rawResponse,
    required this.answer,
    required this.explanationMarkdown,
    required this.suggestedLinks,
    required this.insufficientBasis,
    required this.adopted,
  });

  final String id;
  final String model;
  final String promptVersion;
  final String generatedAt;
  final String rawResponse;
  final String answer;
  final String explanationMarkdown;
  final List<AiSuggestedLink> suggestedLinks;
  final bool insufficientBasis;
  final bool adopted;

  factory AiGeneration.fromJson(Map<String, dynamic> json) => AiGeneration(
    id: _requiredString(json, 'id'),
    model: _requiredString(json, 'model'),
    promptVersion: _requiredString(json, 'prompt_version'),
    generatedAt: _requiredString(json, 'generated_at'),
    rawResponse: _requiredString(json, 'raw_response'),
    answer: _requiredString(json, 'answer'),
    explanationMarkdown: _requiredString(json, 'explanation_markdown'),
    suggestedLinks: (json['suggested_links'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(AiSuggestedLink.fromJson)
        .toList(growable: false),
    insufficientBasis: json['insufficient_basis'] as bool,
    adopted: json['adopted'] as bool,
  );

  Map<String, dynamic> toJson() {
    final links = suggestedLinks.toList()
      ..sort((a, b) {
        final byId = a.knowledgePointId.compareTo(b.knowledgePointId);
        if (byId != 0) return byId;
        return a.reason.compareTo(b.reason);
      });
    return {
      'id': id,
      'model': model,
      'prompt_version': promptVersion,
      'generated_at': generatedAt,
      'raw_response': rawResponse,
      'answer': answer,
      'explanation_markdown': explanationMarkdown,
      'suggested_links': links.map((link) => link.toJson()).toList(),
      'insufficient_basis': insufficientBasis,
      'adopted': adopted,
    };
  }
}

class PersonalQuestionData {
  const PersonalQuestionData({
    this.links = const [],
    this.aiGenerations = const [],
  });

  final List<PersonalLink> links;
  final List<AiGeneration> aiGenerations;

  bool get isEmpty => links.isEmpty && aiGenerations.isEmpty;

  factory PersonalQuestionData.fromJson(Map<String, dynamic> json) {
    return PersonalQuestionData(
      links: (json['links'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(PersonalLink.fromJson)
          .toList(growable: false),
      aiGenerations: (json['ai_generations'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(AiGeneration.fromJson)
          .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() {
    final sortedLinks = links.toList()
      ..sort((a, b) => a.knowledgePointId.compareTo(b.knowledgePointId));
    final sortedGenerations = aiGenerations.toList()
      ..sort((a, b) {
        final byTime = a.generatedAt.compareTo(b.generatedAt);
        if (byTime != 0) return byTime;
        return a.id.compareTo(b.id);
      });
    return {
      'links': sortedLinks.map((link) => link.toJson()).toList(),
      'ai_generations': sortedGenerations
          .map((generation) => generation.toJson())
          .toList(),
    };
  }
}

class Question {
  const Question({
    required this.id,
    required this.paperId,
    required this.type,
    this.section,
    this.order,
    required this.stem,
    this.options = const [],
    this.answer,
    this.explanation,
    this.knowledgePointIds = const [],
    this.difficulty,
    this.score,
    this.assetIds = const [],
    this.personal,
  });

  final String id;
  final String paperId;
  final StudyQuestionType type;
  final String? section;
  final int? order;
  final String stem;
  final List<QuestionOption> options;
  final String? answer;
  final String? explanation;
  final List<String> knowledgePointIds;
  final int? difficulty;
  final num? score;
  final List<String> assetIds;
  final PersonalQuestionData? personal;

  Question withPersonal(PersonalQuestionData? value) => Question(
    id: id,
    paperId: paperId,
    type: type,
    section: section,
    order: order,
    stem: stem,
    options: options,
    answer: answer,
    explanation: explanation,
    knowledgePointIds: knowledgePointIds,
    difficulty: difficulty,
    score: score,
    assetIds: assetIds,
    personal: value,
  );

  factory Question.fromJson(Map<String, dynamic> json) {
    final personalJson = json['personal'] as Map<String, dynamic>?;
    return Question(
      id: _requiredString(json, 'id'),
      paperId: _requiredString(json, 'paper_id'),
      type: StudyQuestionType.fromWireName(_requiredString(json, 'type')),
      section: _optionalString(json, 'section'),
      order: _optionalInt(json, 'order'),
      stem: _requiredString(json, 'stem'),
      options: (json['options'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(QuestionOption.fromJson)
          .toList(growable: false),
      answer: _optionalString(json, 'answer'),
      explanation: _optionalString(json, 'explanation'),
      knowledgePointIds: _stringList(json, 'knowledge_point_ids'),
      difficulty: _optionalInt(json, 'difficulty'),
      score: _optionalNumber(json, 'score'),
      assetIds: _stringList(json, 'asset_ids'),
      personal: personalJson == null
          ? null
          : PersonalQuestionData.fromJson(personalJson),
    );
  }

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'id': id,
      'paper_id': paperId,
      'type': type.wireName,
    };
    _putIfNotNull(json, 'section', section);
    _putIfNotNull(json, 'order', order);
    json['stem'] = stem;
    if (options.isNotEmpty) {
      json['options'] = options.map((option) => option.toJson()).toList();
    }
    _putIfNotNull(json, 'answer', answer);
    _putIfNotNull(json, 'explanation', explanation);
    _putIfNotEmpty(
      json,
      'knowledge_point_ids',
      _sortedUnique(knowledgePointIds),
    );
    _putIfNotNull(json, 'difficulty', difficulty);
    _putIfNotNull(json, 'score', score);
    _putIfNotEmpty(json, 'asset_ids', _sortedUnique(assetIds));
    final personal = this.personal;
    if (personal != null && !personal.isEmpty) {
      json['personal'] = personal.toJson();
    }
    return json;
  }
}

sealed class StudyDocument {
  const StudyDocument();

  StudyDocumentType get type;
  Map<String, StudyAsset> get assets;
  Map<String, dynamic> toJson();
}

class KnowledgeBaseDocument extends StudyDocument {
  const KnowledgeBaseDocument({
    required this.knowledgePoints,
    this.assets = const {},
  });

  final List<KnowledgePoint> knowledgePoints;
  @override
  final Map<String, StudyAsset> assets;

  @override
  StudyDocumentType get type => StudyDocumentType.knowledgeBase;

  factory KnowledgeBaseDocument.fromJson(
    Map<String, dynamic> json,
    Map<String, StudyAsset> assets,
  ) {
    return KnowledgeBaseDocument(
      knowledgePoints: (json['knowledge_points'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(KnowledgePoint.fromJson)
          .toList(growable: false),
      assets: assets,
    );
  }

  /// Canonical export form, including top-level envelope and sorted assets.
  @override
  Map<String, dynamic> toJson() {
    final points = knowledgePoints.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final assetIds = assets.keys.toList()..sort();
    return {
      'schema_version': studySchemaVersion,
      'type': type.wireName,
      'knowledge_points': points.map((point) => point.toJson()).toList(),
      'assets': {for (final id in assetIds) id: assets[id]!.toJson()},
    };
  }
}

class QuestionBankDocument extends StudyDocument {
  const QuestionBankDocument({
    required this.papers,
    required this.questions,
    this.assets = const {},
  });

  final List<QuestionPaper> papers;
  final List<Question> questions;
  @override
  final Map<String, StudyAsset> assets;

  @override
  StudyDocumentType get type => StudyDocumentType.questionBank;

  factory QuestionBankDocument.fromJson(
    Map<String, dynamic> json,
    Map<String, StudyAsset> assets,
  ) {
    return QuestionBankDocument(
      papers: (json['papers'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(QuestionPaper.fromJson)
          .toList(growable: false),
      questions: (json['questions'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(Question.fromJson)
          .toList(growable: false),
      assets: assets,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    final sortedPapers = papers.toList()..sort((a, b) => a.id.compareTo(b.id));
    final sortedQuestions = questions.toList()
      ..sort((a, b) {
        final byPaper = a.paperId.compareTo(b.paperId);
        if (byPaper != 0) return byPaper;
        final aOrder = a.order;
        final bOrder = b.order;
        if (aOrder != bOrder) {
          if (aOrder == null) return 1;
          if (bOrder == null) return -1;
          final byOrder = aOrder.compareTo(bOrder);
          if (byOrder != 0) return byOrder;
        }
        return a.id.compareTo(b.id);
      });
    final assetIds = assets.keys.toList()..sort();
    return {
      'schema_version': studySchemaVersion,
      'type': type.wireName,
      'papers': sortedPapers.map((paper) => paper.toJson()).toList(),
      'questions': sortedQuestions
          .map((question) => question.toJson())
          .toList(),
      'assets': {for (final id in assetIds) id: assets[id]!.toJson()},
    };
  }
}

class StudyImportCounts {
  const StudyImportCounts({
    this.knowledgePoints = 0,
    this.papers = 0,
    this.questions = 0,
    this.assets = 0,
    this.newKnowledgePoints = 0,
    this.updatedKnowledgePoints = 0,
    this.newPapers = 0,
    this.updatedPapers = 0,
    this.newQuestions = 0,
    this.updatedQuestions = 0,
    this.newAssets = 0,
    this.updatedAssets = 0,
    this.newLinks = 0,
    this.newAiGenerations = 0,
    this.unknownReferences = 0,
  });

  final int knowledgePoints;
  final int papers;
  final int questions;
  final int assets;
  final int newKnowledgePoints;
  final int updatedKnowledgePoints;
  final int newPapers;
  final int updatedPapers;
  final int newQuestions;
  final int updatedQuestions;
  final int newAssets;
  final int updatedAssets;
  final int newLinks;
  final int newAiGenerations;
  final int unknownReferences;

  int get newCount =>
      newKnowledgePoints +
      newPapers +
      newQuestions +
      newAssets +
      newLinks +
      newAiGenerations;

  int get updatedCount =>
      updatedKnowledgePoints + updatedPapers + updatedQuestions + updatedAssets;

  Map<String, dynamic> toJson() => {
    'knowledge_points': knowledgePoints,
    'papers': papers,
    'questions': questions,
    'assets': assets,
    'new': newCount,
    'updated': updatedCount,
    'new_knowledge_points': newKnowledgePoints,
    'updated_knowledge_points': updatedKnowledgePoints,
    'new_papers': newPapers,
    'updated_papers': updatedPapers,
    'new_questions': newQuestions,
    'updated_questions': updatedQuestions,
    'new_assets': newAssets,
    'updated_assets': updatedAssets,
    'new_links': newLinks,
    'new_ai_generations': newAiGenerations,
    'unknown_references': unknownReferences,
  };
}

class StudyImportPreview {
  const StudyImportPreview({
    required this.valid,
    this.type,
    this.sourceName,
    this.counts = const StudyImportCounts(),
    this.errors = const [],
    this.warnings = const [],
    this.unknownReferences = const [],
  });

  final bool valid;
  final StudyDocumentType? type;
  final String? sourceName;
  final StudyImportCounts counts;
  final List<StudyIssue> errors;
  final List<StudyIssue> warnings;
  final List<StudyIssue> unknownReferences;

  bool get canImport => valid && errors.isEmpty;

  Map<String, dynamic> toJson() => {
    'valid': valid,
    'file_type': type?.wireName,
    'source_name': sourceName,
    'counts': counts.toJson(),
    'errors': errors.map((issue) => issue.toJson()).toList(),
    'warnings': warnings.map((issue) => issue.toJson()).toList(),
  };
}

class StudyImportResult {
  const StudyImportResult({
    required this.preview,
    this.inserted = 0,
    this.updated = 0,
    this.unchanged = 0,
    this.linksInserted = 0,
    this.aiGenerationsInserted = 0,
  });

  /// The preview that was confirmed and applied.
  final StudyImportPreview preview;
  final int inserted;
  final int updated;
  final int unchanged;
  final int linksInserted;
  final int aiGenerationsInserted;
}

class StudyImportException implements Exception {
  const StudyImportException(this.preview);

  final StudyImportPreview preview;

  @override
  String toString() =>
      'StudyImportException: ${preview.errors.map((issue) => issue.toString()).join('; ')}';
}

class StudyExportException implements Exception {
  const StudyExportException(this.message);

  final String message;

  @override
  String toString() => 'StudyExportException: $message';
}

/// The kind of study-library item a note can be linked to.
enum StudyNoteItemType {
  knowledgePoint('knowledge_point'),
  question('question');

  const StudyNoteItemType(this.wireName);

  final String wireName;

  static StudyNoteItemType fromWireName(String value) =>
      values.firstWhere((type) => type.wireName == value);
}

/// One item a note should be associated with, independent of the note path.
///
/// Value equality makes it convenient to de-duplicate references in the UI and
/// when passing them to `StudyRepository.addNoteLinks`.
class StudyNoteReference {
  const StudyNoteReference({required this.itemType, required this.itemId});

  final StudyNoteItemType itemType;
  final String itemId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudyNoteReference &&
          other.itemType == itemType &&
          other.itemId == itemId;

  @override
  int get hashCode => Object.hash(itemType, itemId);

  @override
  String toString() =>
      'StudyNoteReference(itemType: ${itemType.wireName}, itemId: $itemId)';
}

/// A persisted association between a note path and a study-library item.
class StudyNoteLink {
  const StudyNoteLink({
    required this.notePath,
    required this.itemType,
    required this.itemId,
    required this.createdAt,
  });

  /// The note path exactly as supplied by the caller (without `.sbn2`).
  final String notePath;
  final StudyNoteItemType itemType;
  final String itemId;

  /// UTC ISO8601 timestamp recorded when the link was first inserted.
  final String createdAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StudyNoteLink &&
          other.notePath == notePath &&
          other.itemType == itemType &&
          other.itemId == itemId &&
          other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(notePath, itemType, itemId, createdAt);

  @override
  String toString() =>
      'StudyNoteLink(notePath: $notePath, itemType: ${itemType.wireName}, '
      'itemId: $itemId, createdAt: $createdAt)';
}
