import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_ai_service.dart';
import 'package:saber/study/import/study_import_assets.dart';
import 'package:saber/study/import/study_import_chunker.dart';
import 'package:saber/study/import/study_import_parsing.dart';
import 'package:saber/study/import/study_import_pipeline.dart';
import 'package:saber/study/import/study_kb_import_draft.dart';
import 'package:saber/study/import/study_kb_import_merger.dart';
import 'package:saber/study/import/study_kb_import_prompts.dart';
import 'package:study_core/study_core.dart';

export 'package:saber/study/import/study_kb_import_draft.dart';

/// Output of a successful knowledge-base analysis: schema-1.0
/// knowledge-base JSON bytes ready to be handed to the regular
/// preview/validate/apply flow.
class StudyKbImportAiResult implements StudyImportAiOutput {
  const StudyKbImportAiResult({
    required this.bytes,
    required this.sourceName,
    required this.pointCount,
    required this.chunkCount,
    required this.warnings,
  });

  @override
  final Uint8List bytes;
  @override
  final String sourceName;
  final int pointCount;
  final int chunkCount;
  @override
  final List<String> warnings;
}

/// Parsed content of one knowledge-base model response.
class ParsedStudyKbImportChunk {
  const ParsedStudyKbImportChunk({
    required this.documentTitle,
    required this.grade,
    required this.subject,
    required this.textbookVersion,
    required this.volume,
    required this.points,
    this.note = '',
    this.warnings = const [],
  });

  final String documentTitle;
  final String grade;
  final String subject;
  final String textbookVersion;
  final String volume;
  final List<StudyKbImportDraft> points;
  final String note;
  final List<String> warnings;
}

/// Parses and normalizes one knowledge-base chunk response. Throws
/// [FormatException] when the response is not the agreed JSON envelope;
/// individual malformed items are skipped with a warning instead of failing
/// the whole chunk.
ParsedStudyKbImportChunk parseStudyKbImportChunk(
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
  final pointsRaw =
      decoded['knowledge_points'] ??
      decoded['knowledgePoints'] ??
      decoded['points'];
  if (pointsRaw is! List) {
    throw const FormatException('返回的 JSON 缺少 knowledge_points 数组');
  }
  final warnings = <String>[];
  final points = <StudyKbImportDraft>[];
  for (final item in pointsRaw) {
    if (item is! Map<String, dynamic>) {
      warnings.add('已忽略一条格式无效的知识点。');
      continue;
    }
    final draft = _parseKbDraft(
      item,
      warnings,
      chunkIndex: chunkIndex,
      chunkLabel: chunkLabel,
    );
    if (draft != null) points.add(draft);
  }
  return ParsedStudyKbImportChunk(
    documentTitle: studyImportText(decoded['document_title']) ?? '',
    grade: studyImportText(decoded['grade']) ?? '',
    subject: studyImportText(decoded['subject']) ?? '',
    textbookVersion: studyImportText(decoded['textbook_version']) ?? '',
    volume: studyImportText(decoded['volume']) ?? '',
    points: points,
    note: studyImportText(decoded['notes']) ?? '',
    warnings: warnings,
  );
}

StudyKbImportDraft? _parseKbDraft(
  Map<String, dynamic> json,
  List<String> warnings, {
  required int chunkIndex,
  required String chunkLabel,
}) {
  final title = studyImportText(json['title']) ?? '';
  final content =
      studyImportText(json['content']) ??
      studyImportText(json['body']) ??
      studyImportText(json['text']);
  final continuesPrevious = studyImportBool(
    json['continues_previous'] ?? json['continuesPrevious'],
  );
  if (content == null) {
    warnings.add(
      title.isEmpty ? '已忽略一条缺少标题和正文的知识点。' : '已忽略一条缺少正文的知识点。',
    );
    return null;
  }
  if (title.isEmpty && !continuesPrevious) {
    warnings.add('已忽略一条缺少标题的知识点。');
    return null;
  }
  return StudyKbImportDraft(
    title: title,
    content: content,
    summary: studyImportText(json['summary']),
    chapterPath: studyImportStringList(
      json['chapter_path'] ?? json['chapterPath'],
    ),
    keywords: studyImportStringList(json['keywords']),
    difficulty: studyImportDifficulty(json['difficulty']),
    textbookVersion: studyImportText(
      json['textbook_version'] ?? json['textbookVersion'],
    ),
    volume: studyImportText(json['volume']),
    source: studyImportText(json['source']),
    continuesPrevious: continuesPrevious,
    truncated: studyImportBool(json['truncated']),
    images: studyImportDraftImages(
      json['images'],
      warnings,
      chunkIndex: chunkIndex,
      maxImages: 2,
      invalidMessage: '已忽略一处无法定位的配图区域。',
    ),
    chunkIndex: chunkIndex,
    chunkLabel: chunkLabel,
  );
}

/// Assembles normalized knowledge-point drafts into a schema-1.0 knowledge
/// base with locally generated, content-stable identifiers and optional
/// cropped figure assets.
KnowledgeBaseDocument buildStudyKbImportDocument({
  required String fileName,
  required List<StudyKbImportDraft> points,
  String grade = '',
  String subject = '',
  String textbookVersion = '',
  String volume = '',
  Map<String, StudyAsset> assets = const {},
}) {
  final resolvedGrade = grade.trim().isNotEmpty ? grade.trim() : '未指定';
  final resolvedSubject = subject.trim().isNotEmpty ? subject.trim() : '未指定';
  final documentTextbook = textbookVersion.trim();
  final documentVolume = volume.trim();
  final usedIds = <String>{};
  final assembled = <KnowledgePoint>[];
  for (final draft in points) {
    final title = draft.title.trim();
    final content = draft.content.trim();
    if (title.isEmpty || content.isEmpty) continue;
    final seed = sha1
        .convert(
          utf8.encode(
            '${resolvedGrade.toLowerCase()}|${resolvedSubject.toLowerCase()}|'
            '${draft.fingerprint}',
          ),
        )
        .toString();
    final baseId = 'K-${seed.substring(0, 10)}';
    var id = baseId;
    var suffix = 2;
    while (!usedIds.add(id)) {
      id = '$baseId-$suffix';
      suffix++;
    }
    final draftTextbook = (draft.textbookVersion ?? '').trim();
    final draftVolume = (draft.volume ?? '').trim();
    final resolvedTextbook = draftTextbook.isNotEmpty
        ? draftTextbook
        : documentTextbook;
    final resolvedVolume = draftVolume.isNotEmpty
        ? draftVolume
        : documentVolume;
    final draftSource = (draft.source ?? '').trim();
    final resolvedSource = draftSource.isNotEmpty
        ? draftSource
        : _defaultKbSource(fileName, draft.chunkLabel);
    final summary = (draft.summary ?? '').trim();
    assembled.add(
      KnowledgePoint(
        id: id,
        grade: resolvedGrade,
        subject: resolvedSubject,
        textbookVersion: resolvedTextbook.isEmpty ? null : resolvedTextbook,
        volume: resolvedVolume.isEmpty ? null : resolvedVolume,
        chapterPath: draft.chapterPath,
        title: title,
        summary: summary.isEmpty ? null : summary,
        content: content,
        keywords: draft.keywords,
        difficulty: draft.difficulty,
        assetIds: draft.assetIds.where(assets.containsKey).toList(),
        source: resolvedSource.isEmpty ? null : resolvedSource,
      ),
    );
  }
  return KnowledgeBaseDocument(knowledgePoints: assembled, assets: assets);
}

String _defaultKbSource(String fileName, String chunkLabel) {
  final label = chunkLabel.trim();
  if (label.isEmpty) return fileName;
  return '$fileName · $label';
}

String _describePendingPoint(StudyKbImportDraft draft) {
  final title = draft.title.trim();
  final compact = draft.content.trim().replaceAll(RegExp(r'\s+'), ' ');
  final head = compact.length > 40 ? '${compact.substring(0, 40)}…' : compact;
  if (title.isEmpty) return '开头：$head';
  return '《$title》，开头：$head';
}

/// Turns a PDF, Word document, text file or image into knowledge-base JSON by
/// calling the configured OpenAI-compatible model chunk by chunk.
///
/// Like the question-bank import, the model only transcribes and structures
/// knowledge points. Parsing, JSON repair retries, cross-chunk merging, figure
/// cropping, identifier assignment, de-duplication and schema shape are all
/// done locally by [StudyImportPipeline]; the produced bytes still go through
/// the regular `prepare` → preview → `apply` flow and are never written
/// directly.
class StudyKbImportAiService {
  StudyKbImportAiService({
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

  Future<StudyKbImportAiResult> analyzeFile(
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
      handler: _KnowledgeBaseImportHandler(),
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    return StudyKbImportAiResult(
      bytes: outcome.bytes,
      sourceName: outcome.sourceName,
      pointCount: outcome.itemCount,
      chunkCount: outcome.chunkCount,
      warnings: outcome.warnings,
    );
  }
}

class _KnowledgeBaseImportHandler
    extends StudyImportDocumentHandler<ParsedStudyKbImportChunk, StudyKbImportDraft> {
  String documentTitle = '';
  String grade = '';
  String subject = '';
  String textbookVersion = '';
  String volume = '';

  @override
  String get systemPrompt => studyKbImportSystemPrompt;

  @override
  String get analyzingVerb => '正在整理';

  @override
  String get cropProgressLabel => '正在裁剪配图…';

  @override
  String get cropFailureWarning => '配图裁剪失败，已保留文字知识点。';

  @override
  String get dropAssetsWarning => '配图使整理结果超过导入大小上限，已改为只导入文字知识点。';

  @override
  String get emptyResultMessage =>
      'AI 没有从这份文件里整理出知识点。请确认文件清晰、确实包含讲解内容后重试。';

  @override
  String buildPrompt({
    required PickedStudyFile file,
    required StudyImportChunk chunk,
    required int index,
    required int total,
    required String pending,
  }) {
    return buildStudyKbImportUserPrompt(
      fileName: file.name,
      chunkLabel: chunk.label,
      index: index,
      total: total,
      isImage: chunk.isImage,
      text: chunk.text,
      hints: StudyKbImportHints(
        documentTitle: documentTitle,
        grade: grade,
        subject: subject,
        textbookVersion: textbookVersion,
        volume: volume,
        pendingPoint: pending,
      ),
    );
  }

  @override
  ParsedStudyKbImportChunk parse(
    String raw, {
    required int chunkIndex,
    required String chunkLabel,
  }) {
    return parseStudyKbImportChunk(raw, chunkIndex: chunkIndex, chunkLabel: chunkLabel);
  }

  @override
  void absorbMetadata(ParsedStudyKbImportChunk parsed) {
    if (documentTitle.isEmpty && parsed.documentTitle.isNotEmpty) {
      documentTitle = parsed.documentTitle;
    }
    if (grade.isEmpty && parsed.grade.isNotEmpty) grade = parsed.grade;
    if (subject.isEmpty && parsed.subject.isNotEmpty) {
      subject = parsed.subject;
    }
    if (textbookVersion.isEmpty && parsed.textbookVersion.isNotEmpty) {
      textbookVersion = parsed.textbookVersion;
    }
    if (volume.isEmpty && parsed.volume.isNotEmpty) volume = parsed.volume;
  }

  @override
  String noteOf(ParsedStudyKbImportChunk parsed) => parsed.note;

  @override
  int warningCountOf(ParsedStudyKbImportChunk parsed) =>
      parsed.warnings.length;

  @override
  List<StudyKbImportDraft> itemsOf(ParsedStudyKbImportChunk parsed) =>
      parsed.points;

  @override
  String describePending(StudyKbImportDraft last) => _describePendingPoint(last);

  @override
  bool isTruncated(StudyKbImportDraft draft) => draft.truncated;

  @override
  StudyKbImportDraft attachChunk(StudyKbImportDraft draft, int index, String label) =>
      draft.withChunk(index, label);

  @override
  StudyImportDraftMergerApi<StudyKbImportDraft> createMerger() =>
      StudyKbImportDraftMerger();

  @override
  List<String> mergeWarnings(
    StudyImportMergeStats<StudyKbImportDraft> summary,
    int normalizationWarnings,
  ) {
    return [
      if (summary.duplicateCount > 0)
        '已跳过 ${summary.duplicateCount} 个重复识别的知识点。',
      if (summary.mergedCount > 0)
        '已把 ${summary.mergedCount} 处跨页（段）续写的知识点合并为完整条目。',
      if (summary.enrichedCount > 0)
        '已从重复出现的知识点中补充 ${summary.enrichedCount} 处正文或信息。',
      if (summary.truncatedCount > 0)
        '有 ${summary.truncatedCount} 个知识点在页面末尾被截断且未找到后续内容，请在预览中核对。',
      if (normalizationWarnings > 0)
        '有 $normalizationWarnings 处知识点字段不完整，已尽量保留，请在预览中核对。',
    ];
  }

  @override
  List<StudyKbImportDraft> prepareDrafts(List<StudyKbImportDraft> drafts) {
    return drafts
        .where(
          (draft) =>
              draft.title.trim().isNotEmpty && draft.content.trim().isNotEmpty,
        )
        .toList();
  }

  @override
  bool hasImages(StudyKbImportDraft draft) => draft.images.isNotEmpty;

  @override
  Future<StudyImportCropOutcome<StudyKbImportDraft>> cropDrafts(
    List<StudyKbImportDraft> drafts,
    List<StudyImportChunk> chunks,
    int maxTotalBytes,
  ) async {
    final cropped = cropStudyKbImportAssets(
      drafts: drafts,
      chunks: chunks,
      maxTotalBytes: maxTotalBytes,
    );
    return StudyImportCropOutcome(
      drafts: cropped.drafts,
      assets: cropped.assets,
      warnings: [
        if (cropped.assets.isNotEmpty)
          '已为 ${cropped.pointCount} 个知识点裁剪 ${cropped.assets.length} 张配图。',
        if (cropped.skipped > 0)
          '有 ${cropped.skipped} 张配图未能保存（定位不准确、超出大小限制或读取失败）。',
      ],
    );
  }

  @override
  StudyImportBuiltDocument buildDocument({
    required String fileName,
    required List<StudyKbImportDraft> drafts,
    required Map<String, StudyAsset> assets,
  }) {
    final document = buildStudyKbImportDocument(
      fileName: fileName,
      points: drafts,
      grade: grade,
      subject: subject,
      textbookVersion: textbookVersion,
      volume: volume,
      assets: assets,
    );
    return StudyImportBuiltDocument(
      json: document.toJson(),
      itemCount: document.knowledgePoints.length,
    );
  }

  @override
  StudyKbImportDraft clearAssetIds(StudyKbImportDraft draft) =>
      draft.withAssetIds(const []);
}