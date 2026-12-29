import 'package:saber/study/import/study_import_draft.dart';
import 'package:study_core/study_core.dart';

/// Normalizes a question number printed in the source: converts full-width
/// digits and strips common wrappers such as `第…题`, brackets and trailing
/// punctuation. Returns `null` when nothing meaningful remains.
String? normalizeStudyImportNumber(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.isEmpty) return null;
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    if (rune >= 0xFF10 && rune <= 0xFF19) {
      buffer.writeCharCode(0x30 + rune - 0xFF10);
    } else {
      buffer.writeCharCode(rune);
    }
  }
  value = buffer.toString().replaceAll(RegExp(r'\s+'), '');
  value = value.replaceFirst(RegExp(r'^第'), '');
  value = value.replaceFirst(RegExp(r'题$'), '');
  value = value.replaceAllMapped(
    RegExp(r'^[（(](.+)[）)]$'),
    (match) => match.group(1) ?? '',
  );
  value = value.replaceAll(RegExp(r'[.、．:：]$'), '');
  return value.isEmpty ? null : value;
}

/// Result of merging all per-chunk drafts of one document.
class StudyImportMergeSummary {
  const StudyImportMergeSummary({
    required this.drafts,
    required this.mergedCount,
    required this.duplicateCount,
    required this.enrichedCount,
    required this.truncatedCount,
  });

  final List<StudyImportDraftQuestion> drafts;

  /// Number of times a continuation was merged into an earlier question.
  final int mergedCount;

  /// Number of duplicate questions that were skipped.
  final int duplicateCount;

  /// Number of duplicates that still filled in missing answer/explanation.
  final int enrichedCount;

  /// Questions still marked as truncated after all chunks were processed.
  final int truncatedCount;
}

/// Merges per-chunk draft questions sequentially:
///
/// * a question flagged `continuesPrevious` (or reusing the number of a
///   truncated question from the previous chunk) is appended to that question;
/// * repeated questions are de-duplicated by content fingerprint, while still
///   filling in missing answer / explanation fields from later copies.
class StudyImportDraftMerger {
  final List<StudyImportDraftQuestion> _drafts = [];
  final Map<String, int> _indexByNumber = {};
  var _mergedCount = 0;
  var _duplicateCount = 0;
  var _enrichedCount = 0;

  List<StudyImportDraftQuestion> get drafts => List.unmodifiable(_drafts);

  void add(StudyImportDraftQuestion draft) {
    final number = normalizeStudyImportNumber(draft.number);
    final key = _keyFor(draft.section, number);
    final lastIndex = _drafts.length - 1;

    if (draft.continuesPrevious && lastIndex >= 0) {
      final last = _drafts[lastIndex];
      final lastKey = _keyFor(
        last.section,
        normalizeStudyImportNumber(last.number),
      );
      if (key == null || lastKey == null || key == lastKey) {
        _drafts[lastIndex] = _merge(last, draft);
        _mergedCount++;
        if (key != null) _indexByNumber.putIfAbsent(key, () => lastIndex);
        return;
      }
    }

    if (key != null) {
      final existingIndex = _indexByNumber[key];
      if (existingIndex != null) {
        final existing = _drafts[existingIndex];
        if (existing.truncated || draft.continuesPrevious) {
          _drafts[existingIndex] = _merge(existing, draft);
          _mergedCount++;
          return;
        }
      }
    }

    final fingerprint = draft.fingerprint;
    for (var i = 0; i < _drafts.length; i++) {
      if (_drafts[i].fingerprint != fingerprint) continue;
      final enriched = _enrich(_drafts[i], draft);
      if (enriched != null) {
        _drafts[i] = enriched;
        _enrichedCount++;
      }
      _duplicateCount++;
      return;
    }

    _drafts.add(draft);
    if (key != null) _indexByNumber.putIfAbsent(key, () => _drafts.length - 1);
  }

  StudyImportMergeSummary finish() {
    final truncated = _drafts.where((draft) => draft.truncated).length;
    return StudyImportMergeSummary(
      drafts: List.unmodifiable(_drafts),
      mergedCount: _mergedCount,
      duplicateCount: _duplicateCount,
      enrichedCount: _enrichedCount,
      truncatedCount: truncated,
    );
  }

  String? _keyFor(String? section, String? number) {
    if (number == null) return null;
    final normalizedSection = (section ?? '').replaceAll(RegExp(r'\s+'), '');
    return '$normalizedSection|$number';
  }

  StudyImportDraftQuestion _merge(
    StudyImportDraftQuestion first,
    StudyImportDraftQuestion second,
  ) {
    final options = _combineOptions(first.options, second.options);
    final images = <StudyImportDraftImage>[];
    final seen = <String>{};
    for (final image in [...first.images, ...second.images]) {
      final key =
          '${image.chunkIndex}:${image.bbox.left.toStringAsFixed(3)}:'
          '${image.bbox.top.toStringAsFixed(3)}:'
          '${image.bbox.right.toStringAsFixed(3)}:'
          '${image.bbox.bottom.toStringAsFixed(3)}';
      if (seen.add(key)) images.add(image);
      if (images.length >= 4) break;
    }
    return first.copyWith(
      stem: _combineStems(first.stem, second.stem),
      section: first.section ?? second.section,
      number: first.number ?? second.number,
      options: options,
      answer: first.answer ?? second.answer,
      explanation: first.explanation ?? second.explanation,
      difficulty: first.difficulty ?? second.difficulty,
      score: first.score ?? second.score,
      groupStem: first.groupStem ?? second.groupStem,
      truncated: second.truncated,
      images: images,
    );
  }

  StudyImportDraftQuestion? _enrich(
    StudyImportDraftQuestion existing,
    StudyImportDraftQuestion incoming,
  ) {
    final answer = existing.answer ?? incoming.answer;
    final explanation = existing.explanation ?? incoming.explanation;
    final difficulty = existing.difficulty ?? incoming.difficulty;
    final score = existing.score ?? incoming.score;
    final groupStem = existing.groupStem ?? incoming.groupStem;
    var stem = existing.stem;
    final existingTrim = existing.stem.trim();
    final incomingTrim = incoming.stem.trim();
    if (incomingTrim.length > existingTrim.length &&
        incomingTrim.contains(existingTrim)) {
      stem = incoming.stem;
    }
    final options = existing.options.isNotEmpty
        ? existing.options
        : incoming.options;
    final unchanged =
        answer == existing.answer &&
        explanation == existing.explanation &&
        difficulty == existing.difficulty &&
        score == existing.score &&
        groupStem == existing.groupStem &&
        stem == existing.stem &&
        identical(options, existing.options);
    if (unchanged) return null;
    return existing.copyWith(
      stem: stem,
      options: options,
      answer: answer,
      explanation: explanation,
      difficulty: difficulty,
      score: score,
      groupStem: groupStem,
    );
  }
}

String _combineStems(String first, String second) {
  final a = first.trim();
  final b = second.trim();
  if (b.isEmpty) return a;
  if (a.isEmpty) return b;
  if (a.contains(b)) return a;
  if (b.contains(a)) return b;
  return '$a\n$b';
}

List<QuestionOption> _combineOptions(
  List<QuestionOption> first,
  List<QuestionOption> second,
) {
  if (second.isEmpty) return first;
  if (first.isEmpty) return second;
  final seen = <String>{for (final option in first) option.label.toUpperCase()};
  final merged = <QuestionOption>[...first];
  for (final option in second) {
    if (seen.add(option.label.toUpperCase())) merged.add(option);
  }
  return merged;
}
