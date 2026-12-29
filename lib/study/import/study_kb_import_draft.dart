import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:saber/study/import/study_import_draft.dart';
import 'package:saber/study/import/study_import_merge_utils.dart';

/// One normalized knowledge point produced by the model, before local
/// identifiers are assigned.
class StudyKbImportDraft {
  const StudyKbImportDraft({
    required this.title,
    required this.content,
    this.summary,
    this.chapterPath = const [],
    this.keywords = const [],
    this.difficulty,
    this.textbookVersion,
    this.volume,
    this.source,
    this.continuesPrevious = false,
    this.truncated = false,
    this.images = const [],
    this.chunkIndex = -1,
    this.chunkLabel = '',
    this.assetIds = const [],
  });

  /// Knowledge-point title as printed in the source. May be empty only for a
  /// `continuesPrevious` fragment, which is merged into the previous point.
  final String title;

  /// Markdown body with LaTeX formulas.
  final String content;
  final String? summary;
  final List<String> chapterPath;
  final List<String> keywords;
  final int? difficulty;
  final String? textbookVersion;
  final String? volume;
  final String? source;

  /// True when this item continues an unfinished knowledge point from the
  /// previous chunk.
  final bool continuesPrevious;

  /// True when this item is cut off at the end of its chunk.
  final bool truncated;

  /// Figure regions to cut out of the source page image.
  final List<StudyImportDraftImage> images;

  /// Index / label of the chunk this item was read from.
  final int chunkIndex;
  final String chunkLabel;

  /// Ids of locally cropped assets attached to this item.
  final List<String> assetIds;

  /// Title with whitespace removed and lower-cased, used for de-duplication.
  String get normalizedTitle =>
      compactStudyImportWhitespace(title).toLowerCase();

  /// Chapter path joined with `/` for fingerprints and compatibility checks.
  String get chapterKey =>
      chapterPath.map((part) => part.trim()).where((part) => part.isNotEmpty).join('/');

  /// Content fingerprint used for de-duplication and stable local IDs.
  String get fingerprint {
    final parts = <String>[
      normalizedTitle,
      chapterKey.replaceAll(RegExp(r'\s+'), '').toLowerCase(),
    ];
    return sha1.convert(utf8.encode(parts.join('|'))).toString();
  }

  StudyKbImportDraft copyWith({
    String? title,
    String? content,
    String? summary,
    List<String>? chapterPath,
    List<String>? keywords,
    int? difficulty,
    String? textbookVersion,
    String? volume,
    String? source,
    bool? truncated,
    List<StudyImportDraftImage>? images,
    int? chunkIndex,
    String? chunkLabel,
    List<String>? assetIds,
  }) {
    return StudyKbImportDraft(
      title: title ?? this.title,
      content: content ?? this.content,
      summary: summary ?? this.summary,
      chapterPath: chapterPath ?? this.chapterPath,
      keywords: keywords ?? this.keywords,
      difficulty: difficulty ?? this.difficulty,
      textbookVersion: textbookVersion ?? this.textbookVersion,
      volume: volume ?? this.volume,
      source: source ?? this.source,
      continuesPrevious: continuesPrevious,
      truncated: truncated ?? this.truncated,
      images: images ?? this.images,
      chunkIndex: chunkIndex ?? this.chunkIndex,
      chunkLabel: chunkLabel ?? this.chunkLabel,
      assetIds: assetIds ?? this.assetIds,
    );
  }

  /// Returns a copy attached to the chunk it was read from.
  StudyKbImportDraft withChunk(int index, String label) {
    return StudyKbImportDraft(
      title: title,
      content: content,
      summary: summary,
      chapterPath: chapterPath,
      keywords: keywords,
      difficulty: difficulty,
      textbookVersion: textbookVersion,
      volume: volume,
      source: source,
      continuesPrevious: continuesPrevious,
      truncated: truncated,
      images: images,
      chunkIndex: index,
      chunkLabel: label,
      assetIds: assetIds,
    );
  }

  /// Returns a copy carrying locally cropped [assetIds].
  StudyKbImportDraft withAssetIds(List<String> ids) {
    return StudyKbImportDraft(
      title: title,
      content: content,
      summary: summary,
      chapterPath: chapterPath,
      keywords: keywords,
      difficulty: difficulty,
      textbookVersion: textbookVersion,
      volume: volume,
      source: source,
      continuesPrevious: continuesPrevious,
      truncated: truncated,
      images: images,
      chunkIndex: chunkIndex,
      chunkLabel: chunkLabel,
      assetIds: ids,
    );
  }
}