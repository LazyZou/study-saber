import 'package:saber/study/import/study_import_draft.dart';
import 'package:saber/study/import/study_import_merge_utils.dart';
import 'package:saber/study/import/study_import_pipeline.dart';
import 'package:saber/study/import/study_kb_import_draft.dart';

/// Result of merging all per-chunk knowledge-point drafts of one document.
class StudyKbImportMergeSummary {
  const StudyKbImportMergeSummary({
    required this.drafts,
    required this.mergedCount,
    required this.duplicateCount,
    required this.enrichedCount,
    required this.truncatedCount,
  });

  final List<StudyKbImportDraft> drafts;

  /// Number of times a continuation was merged into an earlier knowledge
  /// point.
  final int mergedCount;

  /// Number of duplicate knowledge points that were skipped.
  final int duplicateCount;

  /// Number of duplicates that still filled in missing content or metadata.
  final int enrichedCount;

  /// Knowledge points still marked as truncated after all chunks were
  /// processed.
  final int truncatedCount;
}

/// Merges per-chunk knowledge-point drafts sequentially:
///
/// * an item flagged `continuesPrevious` is appended to the previous item's
///   Markdown body (and keeps its title and metadata);
/// * a repeated item (same normalized title and compatible chapter path) is
///   de-duplicated, keeping the more complete body and filling in missing
///   summary, keywords, difficulty and figures from later copies.
class StudyKbImportDraftMerger
    implements StudyImportDraftMergerApi<StudyKbImportDraft> {
  final List<StudyKbImportDraft> _drafts = [];
  final _counts = StudyImportMergeCounts();

  List<StudyKbImportDraft> get drafts => List.unmodifiable(_drafts);

  void add(StudyKbImportDraft draft) {
    final lastIndex = _drafts.length - 1;
    if (draft.continuesPrevious && lastIndex >= 0) {
      final last = _drafts[lastIndex];
      _drafts[lastIndex] = _merge(last, draft);
      _counts.mergedCount++;
      return;
    }

    final title = draft.normalizedTitle;
    if (title.isEmpty) return;
    for (var i = 0; i < _drafts.length; i++) {
      if (_drafts[i].normalizedTitle != title) continue;
      if (!_chaptersCompatible(_drafts[i].chapterKey, draft.chapterKey)) {
        continue;
      }
      final enriched = _enrich(_drafts[i], draft);
      if (enriched != null) {
        _drafts[i] = enriched;
        _counts.enrichedCount++;
      }
      _counts.duplicateCount++;
      return;
    }

    _drafts.add(draft);
  }

  StudyKbImportMergeSummary finish() {
    return StudyKbImportMergeSummary(
      drafts: List.unmodifiable(_drafts),
      mergedCount: _counts.mergedCount,
      duplicateCount: _counts.duplicateCount,
      enrichedCount: _counts.enrichedCount,
      truncatedCount: _counts.truncatedCount(
        _drafts.map((draft) => draft.truncated),
      ),
    );
  }

  @override
  StudyImportMergeStats<StudyKbImportDraft> finishStats() {
    final summary = finish();
    return StudyImportMergeStats(
      drafts: summary.drafts,
      mergedCount: summary.mergedCount,
      duplicateCount: summary.duplicateCount,
      enrichedCount: summary.enrichedCount,
      truncatedCount: summary.truncatedCount,
    );
  }

  bool _chaptersCompatible(String first, String second) {
    if (first.isEmpty || second.isEmpty) return true;
    return first.toLowerCase() == second.toLowerCase();
  }

  StudyKbImportDraft _merge(
    StudyKbImportDraft first,
    StudyKbImportDraft second,
  ) {
    return first.copyWith(
      title: first.title.trim().isEmpty ? second.title : first.title,
      content: combineStudyImportText(first.content, second.content),
      summary: first.summary ?? second.summary,
      chapterPath: first.chapterPath.isNotEmpty
          ? first.chapterPath
          : second.chapterPath,
      keywords: _mergeKeywords(first.keywords, second.keywords),
      difficulty: first.difficulty ?? second.difficulty,
      textbookVersion: first.textbookVersion ?? second.textbookVersion,
      volume: first.volume ?? second.volume,
      source: first.source ?? second.source,
      truncated: second.truncated,
      images: _mergeImages(first.images, second.images),
    );
  }

  StudyKbImportDraft? _enrich(
    StudyKbImportDraft existing,
    StudyKbImportDraft incoming,
  ) {
    final content = preferLongerStudyImportText(
      existing.content,
      incoming.content,
    );
    final summary = existing.summary ?? incoming.summary;
    final chapterPath = existing.chapterPath.isNotEmpty
        ? existing.chapterPath
        : incoming.chapterPath;
    final keywords = _mergeKeywords(existing.keywords, incoming.keywords);
    final difficulty = existing.difficulty ?? incoming.difficulty;
    final textbookVersion = existing.textbookVersion ?? incoming.textbookVersion;
    final volume = existing.volume ?? incoming.volume;
    final source = existing.source ?? incoming.source;
    final truncated = existing.truncated && incoming.truncated;
    final images = _mergeImages(existing.images, incoming.images);
    final unchanged =
        content == existing.content &&
        summary == existing.summary &&
        chapterPath == existing.chapterPath &&
        keywords.length == existing.keywords.length &&
        difficulty == existing.difficulty &&
        textbookVersion == existing.textbookVersion &&
        volume == existing.volume &&
        source == existing.source &&
        truncated == existing.truncated &&
        images.length == existing.images.length;
    if (unchanged) return null;
    return existing.copyWith(
      content: content,
      summary: summary,
      chapterPath: chapterPath,
      keywords: keywords,
      difficulty: difficulty,
      textbookVersion: textbookVersion,
      volume: volume,
      source: source,
      truncated: truncated,
      images: images,
    );
  }
}

List<String> _mergeKeywords(List<String> first, List<String> second) {
  return combineStudyImportLists(first, second, keyOf: (keyword) => keyword);
}

List<StudyImportDraftImage> _mergeImages(
  List<StudyImportDraftImage> first,
  List<StudyImportDraftImage> second,
) {
  return combineStudyImportLists(
    first,
    second,
    keyOf: studyImportImageKey,
    maxItems: 4,
  );
}