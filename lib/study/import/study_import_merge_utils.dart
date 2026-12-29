import 'package:saber/study/import/study_import_draft.dart';

/// Removes all whitespace so titles, stems and numbers can be compared
/// regardless of line breaks or full-width spacing.
String compactStudyImportWhitespace(String value) =>
    value.replaceAll(RegExp(r'\s+'), '');

/// Joins two text fragments from duplicate or continued drafts, avoiding
/// repeated content when one side already contains the other.
String combineStudyImportText(
  String first,
  String second, {
  String separator = '\n\n',
}) {
  final a = first.trim();
  final b = second.trim();
  if (b.isEmpty) return a;
  if (a.isEmpty) return b;
  if (a.contains(b)) return a;
  if (b.contains(a)) return b;
  return '$a$separator$b';
}

/// Keeps the longer of two text fragments (used to enrich duplicates).
String preferLongerStudyImportText(String first, String second) {
  final a = first.trim();
  final b = second.trim();
  return b.length > a.length ? b : a;
}

/// Combines two lists preserving order, dropping entries whose [keyOf] key was
/// already seen and optionally capping the merged length.
List<T> combineStudyImportLists<T>(
  List<T> first,
  List<T> second, {
  required String Function(T item) keyOf,
  int? maxItems,
}) {
  if (second.isEmpty && (maxItems == null || first.length <= maxItems)) {
    return first;
  }
  if (first.isEmpty && (maxItems == null || second.length <= maxItems)) {
    return second;
  }
  final seen = <String>{};
  final merged = <T>[];
  for (final item in [...first, ...second]) {
    if (seen.add(keyOf(item))) merged.add(item);
    if (maxItems != null && merged.length >= maxItems) break;
  }
  return merged;
}

/// Stable identity for a cropped-figure candidate across chunks.
String studyImportImageKey(StudyImportDraftImage image) =>
    '${image.chunkIndex}:${image.bbox.left.toStringAsFixed(3)}:'
    '${image.bbox.top.toStringAsFixed(3)}:'
    '${image.bbox.right.toStringAsFixed(3)}:'
    '${image.bbox.bottom.toStringAsFixed(3)}';

/// Shared merge counters for both draft mergers.
class StudyImportMergeCounts {
  int mergedCount = 0;
  int duplicateCount = 0;
  int enrichedCount = 0;

  int truncatedCount(Iterable<bool> truncatedFlags) =>
      truncatedFlags.where((flag) => flag).length;
}