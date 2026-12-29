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
import 'package:saber/study/import/study_import_prompts.dart';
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
/// done locally; the produced bytes still go through the regular `prepare` →
/// preview → `apply` flow and are never written directly.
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
    final config = await configStore.load();
    if (config == null) {
      throw const StudyImportAiException('还没有配置 AI 服务。请先在“AI 设置”里填写 Base URL 和模型名称。');
    }
    final configError = config.validate();
    if (configError != null) throw StudyImportAiException(configError);

    onProgress?.call(
      const StudyImportAiProgress(
        stage: StudyImportAiStage.extracting,
        current: 0,
        total: 1,
        label: '正在读取文件…',
      ),
    );
    final StudyImportChunkSet chunkSet;
    try {
      chunkSet = await _chunker.chunk(
        file: file,
        onExtractProgress: (done, total, label) {
          onProgress?.call(
            StudyImportAiProgress(
              stage: StudyImportAiStage.extracting,
              current: done,
              total: total,
              label: '正在处理 $label',
            ),
          );
        },
      );
    } on StudyImportChunkException catch (error) {
      throw StudyImportAiException(error.message);
    }
    if (chunkSet.chunks.isEmpty) {
      throw const StudyImportAiException('没有从文件里读到可整理的内容。');
    }

    final warnings = <String>[...chunkSet.warnings];
    final merger = StudyKbImportDraftMerger();
    var documentTitle = '';
    var grade = '';
    var subject = '';
    var textbookVersion = '';
    var volume = '';
    var pendingPoint = '';
    var normalizationWarnings = 0;

    for (var i = 0; i < chunkSet.chunks.length; i++) {
      if (isCancelled?.call() ?? false) {
        throw const StudyImportAiException('已取消。');
      }
      final chunk = chunkSet.chunks[i];
      onProgress?.call(
        StudyImportAiProgress(
          stage: StudyImportAiStage.analyzing,
          current: i + 1,
          total: chunkSet.chunks.length,
          label: '正在整理 ${chunk.label}（${i + 1}/${chunkSet.chunks.length}）',
        ),
      );
      final parsed = await _analyzeChunk(
        config: config,
        file: file,
        chunk: chunk,
        index: i,
        total: chunkSet.chunks.length,
        hints: StudyKbImportHints(
          documentTitle: documentTitle,
          grade: grade,
          subject: subject,
          textbookVersion: textbookVersion,
          volume: volume,
          pendingPoint: pendingPoint,
        ),
      );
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
      if (parsed.note.isNotEmpty) warnings.add('${chunk.label}：${parsed.note}');
      normalizationWarnings += parsed.warnings.length;
      for (final draft in parsed.points) {
        merger.add(draft.withChunk(i, chunk.label));
      }
      final lastParsed = parsed.points.isEmpty ? null : parsed.points.last;
      pendingPoint = lastParsed != null && lastParsed.truncated
          ? _describePendingPoint(lastParsed)
          : '';
    }

    final summary = merger.finish();
    if (summary.duplicateCount > 0) {
      warnings.add('已跳过 ${summary.duplicateCount} 个重复识别的知识点。');
    }
    if (summary.mergedCount > 0) {
      warnings.add('已把 ${summary.mergedCount} 处跨页（段）续写的知识点合并为完整条目。');
    }
    if (summary.enrichedCount > 0) {
      warnings.add('已从重复出现的知识点中补充 ${summary.enrichedCount} 处正文或信息。');
    }
    if (summary.truncatedCount > 0) {
      warnings.add('有 ${summary.truncatedCount} 个知识点在页面末尾被截断且未找到后续内容，请在预览中核对。');
    }
    if (normalizationWarnings > 0) {
      warnings.add('有 $normalizationWarnings 处知识点字段不完整，已尽量保留，请在预览中核对。');
    }
    var drafts = summary.drafts
        .where(
          (draft) =>
              draft.title.trim().isNotEmpty && draft.content.trim().isNotEmpty,
        )
        .toList();
    if (drafts.isEmpty) {
      throw const StudyImportAiException('AI 没有从这份文件里整理出知识点。请确认文件清晰、确实包含讲解内容后重试。');
    }

    onProgress?.call(
      const StudyImportAiProgress(
        stage: StudyImportAiStage.assembling,
        current: 1,
        total: 2,
        label: '正在裁剪配图…',
      ),
    );
    var assets = const <String, StudyAsset>{};
    final hasImageChunks = chunkSet.chunks.any((chunk) => chunk.isImage);
    if (hasImageChunks && drafts.any((draft) => draft.images.isNotEmpty)) {
      try {
        final cropped = cropStudyKbImportAssets(
          drafts: drafts,
          chunks: chunkSet.chunks,
          maxTotalBytes: maxTotalAssetBytes,
        );
        drafts = cropped.drafts;
        assets = cropped.assets;
        if (assets.isNotEmpty) {
          warnings.add('已为 ${cropped.pointCount} 个知识点裁剪 ${assets.length} 张配图。');
        }
        if (cropped.skipped > 0) {
          warnings.add('有 ${cropped.skipped} 张配图未能保存（定位不准确、超出大小限制或读取失败）。');
        }
      } catch (_) {
        warnings.add('配图裁剪失败，已保留文字知识点。');
      }
    }

    onProgress?.call(
      const StudyImportAiProgress(
        stage: StudyImportAiStage.assembling,
        current: 2,
        total: 2,
        label: '正在整理识别结果…',
      ),
    );
    var document = buildStudyKbImportDocument(
      fileName: file.name,
      points: drafts,
      grade: grade,
      subject: subject,
      textbookVersion: textbookVersion,
      volume: volume,
      assets: assets,
    );
    var encoded = const JsonEncoder.withIndent('  ').convert(document.toJson());
    var encodedBytes = Uint8List.fromList(utf8.encode('$encoded\n'));
    if (encodedBytes.length > StudyLimits.maxImportBytes) {
      if (assets.isNotEmpty) {
        warnings.add('配图使整理结果超过导入大小上限，已改为只导入文字知识点。');
        drafts = drafts.map((draft) => draft.withAssetIds(const [])).toList();
        document = buildStudyKbImportDocument(
          fileName: file.name,
          points: drafts,
          grade: grade,
          subject: subject,
          textbookVersion: textbookVersion,
          volume: volume,
        );
        encoded = const JsonEncoder.withIndent('  ').convert(document.toJson());
        encodedBytes = Uint8List.fromList(utf8.encode('$encoded\n'));
        assets = const {};
      }
      if (encodedBytes.length > StudyLimits.maxImportBytes) {
        throw const StudyImportAiException('识别结果过大，超过单次导入上限（32 MiB）。请拆分文件后分批导入。');
      }
    }
    return StudyKbImportAiResult(
      bytes: encodedBytes,
      sourceName: '${file.name}（AI 整理）',
      pointCount: document.knowledgePoints.length,
      chunkCount: chunkSet.chunks.length,
      warnings: List.unmodifiable(warnings),
    );
  }

  Future<ParsedStudyKbImportChunk> _analyzeChunk({
    required StudyAiConfig config,
    required PickedStudyFile file,
    required StudyImportChunk chunk,
    required int index,
    required int total,
    required StudyKbImportHints hints,
  }) async {
    final originalPrompt = buildStudyKbImportUserPrompt(
      fileName: file.name,
      chunkLabel: chunk.label,
      index: index,
      total: total,
      isImage: chunk.isImage,
      text: chunk.text,
      hints: hints,
    );
    final images = chunk.isImage
        ? <StudyAiImage>[
            StudyAiImage(
              base64: base64Encode(chunk.imageBytes!),
              mime: chunk.imageMime ?? 'image/jpeg',
            ),
          ]
        : const <StudyAiImage>[];
    var prompt = originalPrompt;
    Object? lastError;
    for (var attempt = 0; attempt <= maxRepairAttempts; attempt++) {
      final String raw;
      try {
        raw = await client.completeWithImages(
          config: config,
          systemPrompt: studyKbImportSystemPrompt,
          userPrompt: prompt,
          images: images,
          timeout: requestTimeout,
          maxTokens: maxOutputTokens,
        );
      } on StudyAiException catch (error) {
        throw StudyImportAiException('${chunk.label}：${error.message}');
      }
      try {
        return parseStudyKbImportChunk(
          raw,
          chunkIndex: index,
          chunkLabel: chunk.label,
        );
      } catch (error) {
        lastError = error;
        if (attempt == maxRepairAttempts) break;
        prompt = buildStudyImportRepairPrompt(
          originalPrompt: originalPrompt,
          previousOutput: raw,
          reason: '$error',
        );
      }
    }
    throw StudyImportAiException('${chunk.label}：AI 返回的内容多次无法解析（$lastError）。');
  }
}