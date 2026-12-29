import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:saber/study/import/study_import_merge_utils.dart';
import 'package:study_core/study_core.dart';

/// A normalized rectangle in page coordinates; each edge is between 0 and 1,
/// with (0, 0) at the top-left and (1, 1) at the bottom-right of the page
/// image that was shown to the model.
class StudyImportBBox {
  const StudyImportBBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;
}

/// One figure region the model asked to cut out of the source page image.
class StudyImportDraftImage {
  const StudyImportDraftImage({
    required this.bbox,
    this.caption = '',
    this.chunkIndex = -1,
  });

  final StudyImportBBox bbox;
  final String caption;

  /// Index of the chunk (page) this region refers to. `-1` means "same chunk
  /// as the question".
  final int chunkIndex;
}

/// One normalized question produced by the model, before local identifiers
/// are assigned.
class StudyImportDraftQuestion {
  const StudyImportDraftQuestion({
    required this.type,
    required this.stem,
    this.section,
    this.options = const [],
    this.answer,
    this.explanation,
    this.difficulty,
    this.score,
    this.number,
    this.groupStem,
    this.continuesPrevious = false,
    this.truncated = false,
    this.images = const [],
    this.chunkIndex = -1,
    this.chunkLabel = '',
    this.assetIds = const [],
  });

  final StudyQuestionType type;
  final String stem;
  final String? section;
  final List<QuestionOption> options;
  final String? answer;
  final String? explanation;
  final int? difficulty;
  final num? score;

  /// Question number printed in the source (e.g. `12`, `（3）`), if any.
  final String? number;

  /// Shared material / common stem for a group of sub-questions.
  final String? groupStem;

  /// True when this question continues an unfinished question from the
  /// previous chunk.
  final bool continuesPrevious;

  /// True when this question is cut off at the end of its chunk.
  final bool truncated;

  /// Figure regions to cut out of the source page image.
  final List<StudyImportDraftImage> images;

  /// Index / label of the chunk this question was read from.
  final int chunkIndex;
  final String chunkLabel;

  /// Ids of locally cropped assets attached to this question.
  final List<String> assetIds;

  /// Stem with any shared material ([groupStem]) prepended so every question
  /// can be reviewed standalone.
  String get effectiveStem {
    final group = groupStem?.trim() ?? '';
    final body = stem.trim();
    if (group.isEmpty) return body;
    if (body.startsWith(group)) return body;
    return '$group\n\n$body';
  }

  /// Content fingerprint used for de-duplication and stable local IDs.
  String get fingerprint {
    final parts = <String>[
      type.wireName,
      compactStudyImportWhitespace(effectiveStem),
      for (final option in options)
        '${option.label.toUpperCase()}:${compactStudyImportWhitespace(option.text)}',
    ];
    return sha1.convert(utf8.encode(parts.join('|'))).toString();
  }

  StudyImportDraftQuestion copyWith({
    String? stem,
    String? section,
    List<QuestionOption>? options,
    String? answer,
    String? explanation,
    int? difficulty,
    num? score,
    String? number,
    String? groupStem,
    bool? truncated,
    List<StudyImportDraftImage>? images,
    int? chunkIndex,
    String? chunkLabel,
    List<String>? assetIds,
  }) {
    return StudyImportDraftQuestion(
      type: type,
      stem: stem ?? this.stem,
      section: section ?? this.section,
      options: options ?? this.options,
      answer: answer ?? this.answer,
      explanation: explanation ?? this.explanation,
      difficulty: difficulty ?? this.difficulty,
      score: score ?? this.score,
      number: number ?? this.number,
      groupStem: groupStem ?? this.groupStem,
      continuesPrevious: continuesPrevious,
      truncated: truncated ?? this.truncated,
      images: images ?? this.images,
      chunkIndex: chunkIndex ?? this.chunkIndex,
      chunkLabel: chunkLabel ?? this.chunkLabel,
      assetIds: assetIds ?? this.assetIds,
    );
  }

  /// Returns a copy attached to the chunk it was read from.
  StudyImportDraftQuestion withChunk(int index, String label) {
    return StudyImportDraftQuestion(
      type: type,
      stem: stem,
      section: section,
      options: options,
      answer: answer,
      explanation: explanation,
      difficulty: difficulty,
      score: score,
      number: number,
      groupStem: groupStem,
      continuesPrevious: continuesPrevious,
      truncated: truncated,
      images: images,
      chunkIndex: index,
      chunkLabel: label,
      assetIds: assetIds,
    );
  }

  /// Returns a copy carrying locally cropped [assetIds].
  StudyImportDraftQuestion withAssetIds(List<String> ids) {
    return StudyImportDraftQuestion(
      type: type,
      stem: stem,
      section: section,
      options: options,
      answer: answer,
      explanation: explanation,
      difficulty: difficulty,
      score: score,
      number: number,
      groupStem: groupStem,
      continuesPrevious: continuesPrevious,
      truncated: truncated,
      images: images,
      chunkIndex: chunkIndex,
      chunkLabel: chunkLabel,
      assetIds: ids,
    );
  }
}
