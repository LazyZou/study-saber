import 'dart:math' as math;

import 'package:saber/study/import/study_import_draft.dart';

/// Strips a UTF-8 BOM, a surrounding Markdown code fence and whitespace from a
/// model response so the remaining text can be decoded as JSON.
String stripStudyModelJsonFence(String raw) {
  var cleaned = raw.trim();
  if (cleaned.startsWith('\uFEFF')) cleaned = cleaned.substring(1);
  if (cleaned.startsWith('```')) {
    final firstNewline = cleaned.indexOf('\n');
    cleaned = firstNewline < 0 ? '' : cleaned.substring(firstNewline + 1);
    if (cleaned.trimRight().endsWith('```')) {
      final right = cleaned.trimRight();
      cleaned = right.substring(0, right.length - 3);
    }
    cleaned = cleaned.trim();
  }
  return cleaned;
}

/// Converts a model-supplied value into trimmed text. Scalars are stringified,
/// lists are joined with commas; empty or structured values become `null`.
String? studyImportText(Object? value) {
  if (value == null) return null;
  String text;
  if (value is String) {
    text = value.trim();
  } else if (value is num || value is bool) {
    text = value.toString();
  } else if (value is List) {
    final parts = <String>[];
    for (final item in value) {
      final part = studyImportText(item);
      if (part != null) parts.add(part);
    }
    text = parts.join(',');
  } else {
    return null;
  }
  return text.isEmpty ? null : text;
}

/// Parses a list of short strings such as keywords, dropping blanks and
/// duplicates while keeping the model's order.
List<String> studyImportStringList(Object? raw) {
  if (raw == null) return const [];
  final Iterable<Object?> items;
  if (raw is List) {
    items = raw;
  } else if (raw is String) {
    items = raw.split(RegExp(r'[,，、;；]'));
  } else {
    return const [];
  }
  final seen = <String>{};
  final result = <String>[];
  for (final item in items) {
    final text = studyImportText(item);
    if (text == null) continue;
    if (seen.add(text)) result.add(text);
  }
  return result;
}

bool studyImportBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final lower = value.trim().toLowerCase();
    return lower == 'true' || lower == '1' || lower == 'yes' || lower == '是';
  }
  return false;
}

int? studyImportDifficulty(Object? raw) {
  final value = raw is num
      ? raw
      : (raw is String ? num.tryParse(raw.trim()) : null);
  if (value == null || !value.isFinite) return null;
  final rounded = value.round();
  if (rounded < 1) return 1;
  if (rounded > 5) return 5;
  return rounded;
}

double? _asFiniteDouble(Object? value) {
  final parsed = value is num
      ? value.toDouble()
      : (value is String ? double.tryParse(value.trim()) : null);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

/// Parses a figure box from `[x0, y0, x1, y1]` or
/// `{x0/x1/y0/y1 | left/top/right/bottom}`. Accepts the 0–1000 scale models
/// normally use as well as 0–1 fractions, and returns normalized 0–1 edges.
StudyImportBBox? studyImportBBox(Object? raw) {
  List<double>? values;
  if (raw is List && raw.length == 4) {
    final parsed = [for (final value in raw) _asFiniteDouble(value)];
    if (parsed.every((value) => value != null)) {
      values = parsed.cast<double>();
    }
  } else if (raw is Map) {
    final x0 = _asFiniteDouble(raw['x0'] ?? raw['left']);
    final y0 = _asFiniteDouble(raw['y0'] ?? raw['top']);
    final x1 = _asFiniteDouble(raw['x1'] ?? raw['right']);
    final y1 = _asFiniteDouble(raw['y1'] ?? raw['bottom']);
    if (x0 != null && y0 != null && x1 != null && y1 != null) {
      values = [x0, y0, x1, y1];
    }
  }
  if (values == null) return null;
  final maxValue = values.reduce(math.max);
  final scale = maxValue <= 1.0 ? 1.0 : 1000.0;
  var left = (values[0] / scale).clamp(0.0, 1.0).toDouble();
  var top = (values[1] / scale).clamp(0.0, 1.0).toDouble();
  var right = (values[2] / scale).clamp(0.0, 1.0).toDouble();
  var bottom = (values[3] / scale).clamp(0.0, 1.0).toDouble();
  if (right < left) {
    final swap = left;
    left = right;
    right = swap;
  }
  if (bottom < top) {
    final swap = top;
    top = bottom;
    bottom = swap;
  }
  final box = StudyImportBBox(
    left: left,
    top: top,
    right: right,
    bottom: bottom,
  );
  if (box.width < 0.02 || box.height < 0.02) return null;
  return box;
}

/// Parses the `images` array of one draft item. Malformed boxes are dropped
/// with a warning; at most [maxImages] regions are kept.
List<StudyImportDraftImage> studyImportDraftImages(
  Object? raw,
  List<String> warnings, {
  required int chunkIndex,
  int maxImages = 4,
  String invalidMessage = '已忽略一处无法定位的题图区域。',
}) {
  if (raw is! List) return const [];
  final images = <StudyImportDraftImage>[];
  for (final item in raw) {
    if (images.length >= maxImages) break;
    if (item is! Map) continue;
    final bbox = studyImportBBox(item['bbox']);
    if (bbox == null) {
      warnings.add(invalidMessage);
      continue;
    }
    images.add(
      StudyImportDraftImage(
        bbox: bbox,
        caption: studyImportText(item['caption']) ?? '',
        chunkIndex: chunkIndex,
      ),
    );
  }
  return images;
}