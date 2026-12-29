import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_chunker.dart';
import 'package:saber/study/import/study_import_messages.dart';
import 'package:saber/study/import/study_import_prompts.dart';
import 'package:study_core/study_core.dart';

/// Stage of an AI-assisted import reported through [StudyImportAiProgress].
enum StudyImportAiStage { extracting, analyzing, assembling }

/// Progress snapshot shown while a document is being analyzed.
class StudyImportAiProgress {
  const StudyImportAiProgress({
    required this.stage,
    required this.current,
    required this.total,
    required this.label,
  });

  final StudyImportAiStage stage;
  final int current;
  final int total;
  final String label;
}

/// A readable, user-facing failure of the AI-assisted import.
class StudyImportAiException implements Exception {
  const StudyImportAiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Common view of an AI-organized import result: schema JSON bytes plus the
/// counts and warnings shown before the regular import preview.
abstract interface class StudyImportAiOutput {
  Uint8List get bytes;
  String get sourceName;
  List<String> get warnings;
}

/// Uniform view over the two draft mergers.
abstract interface class StudyImportDraftMergerApi<D> {
  void add(D draft);
  StudyImportMergeStats<D> finishStats();
}

/// Counters exposed by both draft mergers after all chunks were added.
class StudyImportMergeStats<D> {
  const StudyImportMergeStats({
    required this.drafts,
    required this.mergedCount,
    required this.duplicateCount,
    required this.enrichedCount,
    required this.truncatedCount,
  });

  final List<D> drafts;
  final int mergedCount;
  final int duplicateCount;
  final int enrichedCount;
  final int truncatedCount;
}

/// Result of cropping figure regions from the chunks of one document.
class StudyImportCropOutcome<D> {
  const StudyImportCropOutcome({
    required this.drafts,
    required this.assets,
    required this.warnings,
  });

  final List<D> drafts;
  final Map<String, StudyAsset> assets;
  final List<String> warnings;
}

/// Schema document assembled from the final drafts of one document type.
class StudyImportBuiltDocument {
  const StudyImportBuiltDocument({
    required this.json,
    required this.itemCount,
  });

  final Map<String, dynamic> json;
  final int itemCount;
}

/// Outcome of one full pipeline run, wrapped into the public result type by
/// each calling service.
class StudyImportPipelineOutcome {
  const StudyImportPipelineOutcome({
    required this.bytes,
    required this.sourceName,
    required this.itemCount,
    required this.chunkCount,
    required this.warnings,
  });

  final Uint8List bytes;
  final String sourceName;
  final int itemCount;
  final int chunkCount;
  final List<String> warnings;
}

/// Document-specific behavior plugged into [StudyImportPipeline].
abstract class StudyImportDocumentHandler<Parsed, Draft> {
  /// System prompt sent with every chunk.
  String get systemPrompt;

  /// Verb used in the analyzing progress label (`正在识别` / `正在整理`).
  String get analyzingVerb;

  String get cropProgressLabel;
  String get cropFailureWarning;
  String get dropAssetsWarning;
  String get emptyResultMessage;

  String buildPrompt({
    required PickedStudyFile file,
    required StudyImportChunk chunk,
    required int index,
    required int total,
    required String pending,
  });

  Parsed parse(String raw, {required int chunkIndex, required String chunkLabel});

  /// Absorbs document-level metadata (title, grade, subject, …) from a chunk.
  void absorbMetadata(Parsed parsed);

  String noteOf(Parsed parsed);
  int warningCountOf(Parsed parsed);
  List<Draft> itemsOf(Parsed parsed);
  String describePending(Draft last);
  bool isTruncated(Draft draft);
  Draft attachChunk(Draft draft, int index, String label);
  StudyImportDraftMergerApi<Draft> createMerger();
  List<String> mergeWarnings(
    StudyImportMergeStats<Draft> summary,
    int normalizationWarnings,
  );
  List<Draft> prepareDrafts(List<Draft> drafts);
  bool hasImages(Draft draft);
  Future<StudyImportCropOutcome<Draft>> cropDrafts(
    List<Draft> drafts,
    List<StudyImportChunk> chunks,
    int maxTotalBytes,
  );
  StudyImportBuiltDocument buildDocument({
    required String fileName,
    required List<Draft> drafts,
    required Map<String, StudyAsset> assets,
  });
  Draft clearAssetIds(Draft draft);
}

/// Shared chunk-by-chunk AI import pipeline used by question-bank and
/// knowledge-base imports: config validation, chunking, per-chunk analysis
/// with JSON repair retries, cross-chunk merging, figure cropping, size
/// limits and final JSON encoding.
class StudyImportPipeline {
  StudyImportPipeline({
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
  final int maxTotalAssetBytes;

  Future<StudyImportPipelineOutcome> run<Parsed, Draft>({
    required PickedStudyFile file,
    required StudyImportDocumentHandler<Parsed, Draft> handler,
    void Function(StudyImportAiProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final config = await configStore.load();
    if (config == null) {
      throw const StudyImportAiException(studyImportMissingAiConfigMessage);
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
      throw const StudyImportAiException(studyImportEmptyContentMessage);
    }

    final warnings = <String>[...chunkSet.warnings];
    final merger = handler.createMerger();
    var pending = '';
    var normalizationWarnings = 0;

    for (var i = 0; i < chunkSet.chunks.length; i++) {
      if (isCancelled?.call() ?? false) {
        throw const StudyImportAiException(studyImportCancelledMessage);
      }
      final chunk = chunkSet.chunks[i];
      final total = chunkSet.chunks.length;
      onProgress?.call(
        StudyImportAiProgress(
          stage: StudyImportAiStage.analyzing,
          current: i + 1,
          total: total,
          label: '${handler.analyzingVerb} ${chunk.label}（${i + 1}/$total）',
        ),
      );
      final parsed = await _analyzeChunk(
        config: config,
        file: file,
        chunk: chunk,
        index: i,
        total: total,
        pending: pending,
        handler: handler,
      );
      handler.absorbMetadata(parsed);
      final note = handler.noteOf(parsed);
      if (note.isNotEmpty) warnings.add('${chunk.label}：$note');
      normalizationWarnings += handler.warningCountOf(parsed);
      final items = handler.itemsOf(parsed);
      for (final item in items) {
        merger.add(handler.attachChunk(item, i, chunk.label));
      }
      pending = items.isNotEmpty && handler.isTruncated(items.last)
          ? handler.describePending(items.last)
          : '';
    }

    final summary = merger.finishStats();
    warnings.addAll(handler.mergeWarnings(summary, normalizationWarnings));
    var drafts = handler.prepareDrafts(summary.drafts);
    if (drafts.isEmpty) {
      throw StudyImportAiException(handler.emptyResultMessage);
    }

    onProgress?.call(
      StudyImportAiProgress(
        stage: StudyImportAiStage.assembling,
        current: 1,
        total: 2,
        label: handler.cropProgressLabel,
      ),
    );
    var assets = const <String, StudyAsset>{};
    final hasImageChunks = chunkSet.chunks.any((chunk) => chunk.isImage);
    if (hasImageChunks && drafts.any(handler.hasImages)) {
      try {
        final cropped = await handler.cropDrafts(
          drafts,
          chunkSet.chunks,
          maxTotalAssetBytes,
        );
        drafts = cropped.drafts;
        assets = cropped.assets;
        warnings.addAll(cropped.warnings);
      } catch (_) {
        warnings.add(handler.cropFailureWarning);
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
    var built = handler.buildDocument(
      fileName: file.name,
      drafts: drafts,
      assets: assets,
    );
    var encodedBytes = _encodeDocument(built.json);
    if (encodedBytes.length > StudyLimits.maxImportBytes) {
      if (assets.isNotEmpty) {
        warnings.add(handler.dropAssetsWarning);
        drafts = drafts.map(handler.clearAssetIds).toList();
        built = handler.buildDocument(
          fileName: file.name,
          drafts: drafts,
          assets: const {},
        );
        encodedBytes = _encodeDocument(built.json);
      }
      if (encodedBytes.length > StudyLimits.maxImportBytes) {
        throw const StudyImportAiException(studyImportResultTooLargeMessage);
      }
    }
    return StudyImportPipelineOutcome(
      bytes: encodedBytes,
      sourceName: '${file.name}（AI 整理）',
      itemCount: built.itemCount,
      chunkCount: chunkSet.chunks.length,
      warnings: List.unmodifiable(warnings),
    );
  }

  Uint8List _encodeDocument(Map<String, dynamic> json) {
    final encoded = const JsonEncoder.withIndent('  ').convert(json);
    return Uint8List.fromList(utf8.encode('$encoded\n'));
  }

  Future<Parsed> _analyzeChunk<Parsed, Draft>({
    required StudyAiConfig config,
    required PickedStudyFile file,
    required StudyImportChunk chunk,
    required int index,
    required int total,
    required String pending,
    required StudyImportDocumentHandler<Parsed, Draft> handler,
  }) async {
    final originalPrompt = handler.buildPrompt(
      file: file,
      chunk: chunk,
      index: index,
      total: total,
      pending: pending,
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
          systemPrompt: handler.systemPrompt,
          userPrompt: prompt,
          images: images,
          timeout: requestTimeout,
          maxTokens: maxOutputTokens,
        );
      } on StudyAiException catch (error) {
        throw StudyImportAiException('${chunk.label}：${error.message}');
      }
      try {
        return handler.parse(raw, chunkIndex: index, chunkLabel: chunk.label);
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