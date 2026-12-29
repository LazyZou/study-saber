import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_assets.dart';
import 'package:saber/study/import/study_import_chunker.dart';
import 'package:saber/study/import/study_import_draft.dart';
import 'package:saber/study/import/study_import_merger.dart';
import 'package:saber/study/import/study_import_parsing.dart';
import 'package:saber/study/import/study_import_pipeline.dart';
import 'package:saber/study/import/study_import_prompts.dart';
import 'package:study_core/study_core.dart';

export 'package:saber/study/import/study_import_draft.dart';
export 'package:saber/study/import/study_import_pipeline.dart'
    show
        StudyImportAiException,
        StudyImportAiOutput,
        StudyImportAiProgress,
        StudyImportAiStage;

/// Output of a successful analysis: schema-1.0 question-bank JSON bytes ready
/// to be handed to the regular preview/validate/apply flow.
class StudyImportAiResult implements StudyImportAiOutput {
  const StudyImportAiResult({
    required this.bytes,
    required this.sourceName,
    required this.questionCount,
    required this.chunkCount,
    required this.warnings,
  });

  @override
  final Uint8List bytes;
  @override
  final String sourceName;
  final int questionCount;
  final int chunkCount;
  @override
  final List<String> warnings;
}

/// Parsed content of one model response.
class ParsedStudyImportChunk {
  const ParsedStudyImportChunk({
    required this.paperTitle,
    required this.grade,
    required this.subject,
    required this.questions,
    this.note = '',
    this.warnings = const [],
  });

  final String paperTitle;
  final String grade;
  final String subject;
  final List<StudyImportDraftQuestion> questions;
  final String note;
  final List<String> warnings;
}

const Map<String, StudyQuestionType> _questionTypeAliases = {
  '单选题': StudyQuestionType.singleChoice,
  '单项选择': StudyQuestionType.singleChoice,
  '单选': StudyQuestionType.singleChoice,
  'singlechoice': StudyQuestionType.singleChoice,
  'single-choice': StudyQuestionType.singleChoice,
  '多选题': StudyQuestionType.multipleChoice,
  '多项选择': StudyQuestionType.multipleChoice,
  '不定项选择': StudyQuestionType.multipleChoice,
  '多选': StudyQuestionType.multipleChoice,
  'multiplechoice': StudyQuestionType.multipleChoice,
  'multiple-choice': StudyQuestionType.multipleChoice,
  '判断题': StudyQuestionType.trueFalse,
  '判断': StudyQuestionType.trueFalse,
  '对错题': StudyQuestionType.trueFalse,
  'truefalse': StudyQuestionType.trueFalse,
  'true-false': StudyQuestionType.trueFalse,
  '填空题': StudyQuestionType.fillBlank,
  '填空': StudyQuestionType.fillBlank,
  'fillblank': StudyQuestionType.fillBlank,
  'fill-blank': StudyQuestionType.fillBlank,
  '简答题': StudyQuestionType.shortAnswer,
  '简答': StudyQuestionType.shortAnswer,
  'shortanswer': StudyQuestionType.shortAnswer,
  'short-answer': StudyQuestionType.shortAnswer,
  '计算题': StudyQuestionType.calculation,
  '计算': StudyQuestionType.calculation,
  '证明题': StudyQuestionType.proof,
  '证明': StudyQuestionType.proof,
  '应用题': StudyQuestionType.application,
  '应用': StudyQuestionType.application,
};

/// Maps a model-supplied question type (wire name or common Chinese alias) to
/// the fixed [StudyQuestionType] enum.
StudyQuestionType normalizeStudyImportQuestionType(Object? raw) {
  final value = raw is String ? raw.trim() : '';
  if (value.isEmpty) return StudyQuestionType.other;
  final lower = value.toLowerCase();
  for (final type in StudyQuestionType.values) {
    if (type.wireName == lower) return type;
  }
  return _questionTypeAliases[lower] ?? StudyQuestionType.other;
}

/// Parses and normalizes one chunk response. Throws [FormatException] when the
/// response is not the agreed JSON envelope; individual malformed questions
/// are skipped or downgraded with a warning instead of failing the chunk.
ParsedStudyImportChunk parseStudyImportChunk(
  String raw, {
  int chunkIndex = -1,
  String chunkLabel = '',
}) {
  final cleaned = stripStudyModelJsonFence(raw);
  final dynamic decoded;
  try {
    decoded = jsonDecode(cleaned);
  } on FormatException catch (error) {
    throw FormatException('返回的内容不是合法 JSON（${error.message}）');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('返回的 JSON 顶层不是对象');
  }
  final questionsRaw = decoded['questions'];
  if (questionsRaw is! List) {
    throw const FormatException('返回的 JSON 缺少 questions 数组');
  }
  final warnings = <String>[];
  final questions = <StudyImportDraftQuestion>[];
  for (final item in questionsRaw) {
    if (item is! Map<String, dynamic>) {
      warnings.add('已忽略一条格式无效的题目。');
      continue;
    }
    final draft = _parseDraftQuestion(
      item,
      warnings,
      chunkIndex: chunkIndex,
      chunkLabel: chunkLabel,
    );
    if (draft != null) questions.add(draft);
  }
  return ParsedStudyImportChunk(
    paperTitle: studyImportText(decoded['paper_title']) ?? '',
    grade: studyImportText(decoded['grade']) ?? '',
    subject: studyImportText(decoded['subject']) ?? '',
    questions: questions,
    note: studyImportText(decoded['notes']) ?? '',
    warnings: warnings,
  );
}

StudyImportDraftQuestion? _parseDraftQuestion(
  Map<String, dynamic> json,
  List<String> warnings, {
  required int chunkIndex,
  required String chunkLabel,
}) {
  final stem = studyImportText(json['stem']);
  if (stem == null) {
    warnings.add('已忽略一道没有题干的题目。');
    return null;
  }
  var type = normalizeStudyImportQuestionType(json['type']);
  var options = _parseOptions(json['options']);
  if (type.isChoice) {
    if (options.length < 2) {
      warnings.add('有一道选择题的选项不足两项，已改为“其他”题型保留。');
      type = StudyQuestionType.other;
      options = const [];
    }
  } else if (options.isNotEmpty && options.length < 2) {
    // Non-choice questions may omit options or carry at least two.
    options = const [];
  }
  return StudyImportDraftQuestion(
    type: type,
    stem: stem,
    section: studyImportText(json['section']),
    options: options,
    answer: studyImportText(json['answer']),
    explanation: studyImportText(json['explanation']),
    difficulty: studyImportDifficulty(json['difficulty']),
    score: _parseScore(json['score']),
    number: studyImportText(json['number']),
    groupStem:
        studyImportText(json['group_stem']) ??
        studyImportText(json['groupStem']),
    continuesPrevious: studyImportBool(
      json['continues_previous'] ?? json['continuesPrevious'],
    ),
    truncated: studyImportBool(json['truncated']),
    images: studyImportDraftImages(
      json['images'],
      warnings,
      chunkIndex: chunkIndex,
    ),
    chunkIndex: chunkIndex,
    chunkLabel: chunkLabel,
  );
}

List<QuestionOption> _parseOptions(Object? raw) {
  if (raw is! List) return const [];
  final seenLabels = <String>{};
  final options = <QuestionOption>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final label = studyImportText(item['label']);
    final text = studyImportText(item['text']);
    if (label == null || text == null) continue;
    if (!seenLabels.add(label.toUpperCase())) continue;
    options.add(QuestionOption(label: label, text: text));
  }
  return options;
}

num? _parseScore(Object? raw) {
  final value = raw is num
      ? raw
      : (raw is String ? num.tryParse(raw.trim()) : null);
  if (value == null || !value.isFinite || value < 0) return null;
  return value;
}

/// Assembles normalized draft questions into a schema-1.0 question-bank
/// document with locally generated, content-stable identifiers and optional
/// cropped figure assets.
QuestionBankDocument buildStudyImportDocument({
  required String fileName,
  required List<StudyImportDraftQuestion> questions,
  String paperTitle = '',
  String grade = '',
  String subject = '',
  Map<String, StudyAsset> assets = const {},
}) {
  final title = paperTitle.trim().isNotEmpty
      ? paperTitle.trim()
      : _titleFromFileName(fileName);
  final resolvedGrade = grade.trim().isNotEmpty ? grade.trim() : '未指定';
  final resolvedSubject = subject.trim().isNotEmpty ? subject.trim() : '未指定';
  final paperSeed = sha1
      .convert(
        utf8.encode(
          'paper|${fileName.toLowerCase()}|$title|$resolvedGrade|$resolvedSubject',
        ),
      )
      .toString();
  final paperId = 'P-${paperSeed.substring(0, 10)}';
  final paper = QuestionPaper(
    id: paperId,
    title: title,
    grade: resolvedGrade,
    subject: resolvedSubject,
  );
  final assembled = <Question>[];
  var order = 0;
  for (final draft in questions) {
    order++;
    final assetIds = draft.assetIds.where(assets.containsKey).toList();
    assembled.add(
      Question(
        id: 'Q-${draft.fingerprint.substring(0, 12)}',
        paperId: paperId,
        type: draft.type,
        section: draft.section,
        order: order,
        stem: draft.effectiveStem,
        options: draft.options,
        answer: draft.answer,
        explanation: draft.explanation,
        difficulty: draft.difficulty,
        score: draft.score,
        assetIds: assetIds,
      ),
    );
  }
  return QuestionBankDocument(
    papers: [paper],
    questions: assembled,
    assets: assets,
  );
}

String _titleFromFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final base = (dot > 0 ? fileName.substring(0, dot) : fileName).trim();
  return base.isEmpty ? '未命名试卷' : base;
}

String _describePendingQuestion(StudyImportDraftQuestion draft) {
  final number = draft.number?.trim() ?? '';
  final compact = draft.stem.trim().replaceAll(RegExp(r'\s+'), ' ');
  final head = compact.length > 40 ? '${compact.substring(0, 40)}…' : compact;
  if (number.isEmpty) return '开头：$head';
  return '第 $number 题，开头：$head';
}

/// Turns a PDF, Word document, text file or image into question-bank JSON by
/// calling the configured OpenAI-compatible model chunk by chunk.
///
/// The model only transcribes and structures questions. Parsing, JSON repair
/// retries, cross-chunk merging, figure cropping, identifier assignment,
/// de-duplication and schema shape are all done locally by
/// [StudyImportPipeline]; the produced bytes still go through the regular
/// `prepare` → preview → `apply` flow and are never written directly.
class StudyImportAiService {
  StudyImportAiService({
    required this.configStore,
    required this.client,
    StudyImportChunker chunker = const StudyImportChunker(),
    this.requestTimeout = const Duration(seconds: 180),
    this.maxRepairAttempts = 2,
    this.maxOutputTokens = 8192,
    this.maxTotalAssetBytes = 8 * 1024 * 1024,
  }) : _chunker = chunker;

  final StudyAiConfigStore configStore;
  final StudyAiVisionClient client;
  final StudyImportChunker _chunker;
  final Duration requestTimeout;
  final int maxRepairAttempts;
  final int maxOutputTokens;

  /// Raw byte budget for cropped figures embedded into the result JSON.
  final int maxTotalAssetBytes;

  Future<StudyImportAiResult> analyzeFile(
    PickedStudyFile file, {
    void Function(StudyImportAiProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final outcome = await StudyImportPipeline(
      configStore: configStore,
      client: client,
      chunker: _chunker,
      requestTimeout: requestTimeout,
      maxRepairAttempts: maxRepairAttempts,
      maxOutputTokens: maxOutputTokens,
      maxTotalAssetBytes: maxTotalAssetBytes,
    ).run(
      file: file,
      handler: _QuestionBankImportHandler(),
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    return StudyImportAiResult(
      bytes: outcome.bytes,
      sourceName: outcome.sourceName,
      questionCount: outcome.itemCount,
      chunkCount: outcome.chunkCount,
      warnings: outcome.warnings,
    );
  }
}

class _QuestionBankImportHandler
    extends
        StudyImportDocumentHandler<
          ParsedStudyImportChunk,
          StudyImportDraftQuestion
        > {
  String paperTitle = '';
  String grade = '';
  String subject = '';

  @override
  String get systemPrompt => studyImportSystemPrompt;

  @override
  String get analyzingVerb => '正在识别';

  @override
  String get cropProgressLabel => '正在裁剪题图…';

  @override
  String get cropFailureWarning => '题图裁剪失败，已保留文字题目。';

  @override
  String get dropAssetsWarning => '题图使整理结果超过导入大小上限，已改为只导入文字题目。';

  @override
  String get emptyResultMessage =>
      'AI 没有从这份文件里识别出题目。请确认文件清晰、确实包含题目后重试。';

  @override
  String buildPrompt({
    required PickedStudyFile file,
    required StudyImportChunk chunk,
    required int index,
    required int total,
    required String pending,
  }) {
    return buildStudyImportUserPrompt(
      fileName: file.name,
      chunkLabel: chunk.label,
      index: index,
      total: total,
      isImage: chunk.isImage,
      text: chunk.text,
      hints: StudyImportPaperHints(
        paperTitle: paperTitle,
        grade: grade,
        subject: subject,
        pendingQuestion: pending,
      ),
    );
  }

  @override
  ParsedStudyImportChunk parse(
    String raw, {
    required int chunkIndex,
    required String chunkLabel,
  }) {
    return parseStudyImportChunk(
      raw,
      chunkIndex: chunkIndex,
      chunkLabel: chunkLabel,
    );
  }

  @override
  void absorbMetadata(ParsedStudyImportChunk parsed) {
    if (paperTitle.isEmpty && parsed.paperTitle.isNotEmpty) {
      paperTitle = parsed.paperTitle;
    }
    if (grade.isEmpty && parsed.grade.isNotEmpty) grade = parsed.grade;
    if (subject.isEmpty && parsed.subject.isNotEmpty) {
      subject = parsed.subject;
    }
  }

  @override
  String noteOf(ParsedStudyImportChunk parsed) => parsed.note;

  @override
  int warningCountOf(ParsedStudyImportChunk parsed) => parsed.warnings.length;

  @override
  List<StudyImportDraftQuestion> itemsOf(ParsedStudyImportChunk parsed) =>
      parsed.questions;

  @override
  String describePending(StudyImportDraftQuestion last) =>
      _describePendingQuestion(last);

  @override
  bool isTruncated(StudyImportDraftQuestion draft) => draft.truncated;

  @override
  StudyImportDraftQuestion attachChunk(
    StudyImportDraftQuestion draft,
    int index,
    String label,
  ) => draft.withChunk(index, label);

  @override
  StudyImportDraftMergerApi<StudyImportDraftQuestion> createMerger() =>
      StudyImportDraftMerger();

  @override
  List<String> mergeWarnings(
    StudyImportMergeStats<StudyImportDraftQuestion> summary,
    int normalizationWarnings,
  ) {
    return [
      if (summary.duplicateCount > 0)
        '已跳过 ${summary.duplicateCount} 道重复识别的题目。',
      if (summary.mergedCount > 0)
        '已把 ${summary.mergedCount} 处跨页（段）续写的题目合并为完整题目。',
      if (summary.enrichedCount > 0)
        '已从重复出现的题目中补充 ${summary.enrichedCount} 处答案或解析。',
      if (summary.truncatedCount > 0)
        '有 ${summary.truncatedCount} 道题在页面末尾被截断且未找到后续内容，请在预览中核对。',
      if (normalizationWarnings > 0)
        '有 $normalizationWarnings 处题目字段不完整，已按最接近的题型保留，请在预览中核对。',
    ];
  }

  @override
  List<StudyImportDraftQuestion> prepareDrafts(
    List<StudyImportDraftQuestion> drafts,
  ) => drafts;

  @override
  bool hasImages(StudyImportDraftQuestion draft) => draft.images.isNotEmpty;

  @override
  Future<StudyImportCropOutcome<StudyImportDraftQuestion>> cropDrafts(
    List<StudyImportDraftQuestion> drafts,
    List<StudyImportChunk> chunks,
    int maxTotalBytes,
  ) async {
    final cropped = cropStudyImportAssets(
      drafts: drafts,
      chunks: chunks,
      maxTotalBytes: maxTotalBytes,
    );
    return StudyImportCropOutcome(
      drafts: cropped.drafts,
      assets: cropped.assets,
      warnings: [
        if (cropped.assets.isNotEmpty)
          '已为 ${cropped.questionCount} 道题裁剪 ${cropped.assets.length} 张题图。',
        if (cropped.skipped > 0)
          '有 ${cropped.skipped} 张题图未能保存（定位不准确、超出大小限制或读取失败）。',
      ],
    );
  }

  @override
  StudyImportBuiltDocument buildDocument({
    required String fileName,
    required List<StudyImportDraftQuestion> drafts,
    required Map<String, StudyAsset> assets,
  }) {
    final document = buildStudyImportDocument(
      fileName: fileName,
      questions: drafts,
      paperTitle: paperTitle,
      grade: grade,
      subject: subject,
      assets: assets,
    );
    return StudyImportBuiltDocument(
      json: document.toJson(),
      itemCount: document.questions.length,
    );
  }

  @override
  StudyImportDraftQuestion clearAssetIds(StudyImportDraftQuestion draft) =>
      draft.withAssetIds(const []);
}