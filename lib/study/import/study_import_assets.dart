import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:saber/study/import/study_import_chunker.dart';
import 'package:saber/study/import/study_import_draft.dart';
import 'package:saber/study/import/study_kb_import_draft.dart';
import 'package:study_core/study_core.dart';

/// Outcome of cropping figure regions out of page images for a list of items
/// (questions or knowledge points) that requested them.
class StudyImportRegionCropResult {
  const StudyImportRegionCropResult({
    required this.assets,
    required this.itemAssetIds,
    required this.skipped,
    required this.attachedCount,
  });

  /// Cropped assets keyed by asset id.
  final Map<String, StudyAsset> assets;

  /// Asset ids attached to each input item, in the same order as requested.
  final List<List<String>> itemAssetIds;

  /// Number of requested regions that were dropped (bad coordinates, limits
  /// exceeded, decode failure, ...).
  final int skipped;

  /// Number of items that received at least one cropped figure.
  final int attachedCount;
}

/// Outcome of cropping figure regions out of page images for questions.
class StudyImportAssetResult {
  const StudyImportAssetResult({
    required this.drafts,
    required this.assets,
    required this.questionCount,
    required this.skipped,
  });

  /// Drafts with [StudyImportDraftQuestion.assetIds] filled in.
  final List<StudyImportDraftQuestion> drafts;

  /// Cropped assets keyed by asset id, ready for `QuestionBankDocument`.
  final Map<String, StudyAsset> assets;

  /// Number of questions that received at least one cropped figure.
  final int questionCount;

  /// Number of requested regions that were dropped (bad coordinates, limits
  /// exceeded, decode failure, ...).
  final int skipped;
}

/// Outcome of cropping figure regions out of page images for knowledge points.
class StudyKbImportAssetResult {
  const StudyKbImportAssetResult({
    required this.drafts,
    required this.assets,
    required this.pointCount,
    required this.skipped,
  });

  /// Drafts with [StudyKbImportDraft.assetIds] filled in.
  final List<StudyKbImportDraft> drafts;

  /// Cropped assets keyed by asset id, ready for `KnowledgeBaseDocument`.
  final Map<String, StudyAsset> assets;

  /// Number of knowledge points that received at least one cropped figure.
  final int pointCount;

  /// Number of requested regions that were dropped.
  final int skipped;
}

/// Crops the figure regions requested by the model from the compressed page
/// images that were sent to it. Every crop is encoded as JPEG, de-duplicated
/// by content, and kept within the schema asset limits and byte budgets.
///
/// Never throws: unreadable images or bad coordinates simply reduce the
/// number of attached figures.
StudyImportRegionCropResult cropStudyImportRegions({
  required List<List<StudyImportDraftImage>> requests,
  required List<int> itemChunkIndexes,
  required List<StudyImportChunk> chunks,
  int maxAssets = StudyLimits.maxAssets,
  int maxAssetBytes = StudyLimits.maxAssetBytes,
  int maxTotalBytes = 8 * 1024 * 1024,
  int maxEdgePixels = 1280,
  int jpegQuality = 85,
}) {
  final assetLimit = math.min(maxAssets, StudyLimits.maxAssets);
  final assetByteLimit = math.min(maxAssetBytes, StudyLimits.maxAssetBytes);
  final decoded = <int, img.Image?>{};

  img.Image? sourceFor(int index) {
    if (index < 0 || index >= chunks.length) return null;
    if (decoded.containsKey(index)) return decoded[index];
    img.Image? image;
    final bytes = chunks[index].imageBytes;
    if (bytes != null && bytes.isNotEmpty) {
      try {
        image = img.decodeImage(bytes);
      } catch (_) {
        image = null;
      }
    }
    decoded[index] = image;
    return image;
  }

  final assets = <String, StudyAsset>{};
  final idByHash = <String, String>{};
  var totalBytes = 0;
  var skipped = 0;
  var attachedCount = 0;
  final itemAssetIds = <List<String>>[];

  for (var itemIndex = 0; itemIndex < requests.length; itemIndex++) {
    final itemChunkIndex = itemIndex < itemChunkIndexes.length
        ? itemChunkIndexes[itemIndex]
        : -1;
    final ids = <String>[];
    for (final requested in requests[itemIndex]) {
      if (assets.length >= assetLimit) {
        skipped++;
        continue;
      }
      final chunkIndex = requested.chunkIndex >= 0
          ? requested.chunkIndex
          : itemChunkIndex;
      final source = sourceFor(chunkIndex);
      if (source == null) {
        skipped++;
        continue;
      }
      final bytes = _cropToJpeg(
        source,
        requested.bbox,
        maxEdgePixels: maxEdgePixels,
        maxAssetBytes: assetByteLimit,
        jpegQuality: jpegQuality,
      );
      if (bytes == null) {
        skipped++;
        continue;
      }
      final hash = sha256.convert(bytes).toString();
      String? id = idByHash[hash];
      if (id == null) {
        if (totalBytes + bytes.length > maxTotalBytes) {
          skipped++;
          continue;
        }
        id = 'A-${hash.substring(0, 12)}';
        idByHash[hash] = id;
        assets[id] = StudyAsset(id: id, mime: 'image/jpeg', bytes: bytes);
        totalBytes += bytes.length;
      }
      if (!ids.contains(id)) ids.add(id);
    }
    if (ids.isNotEmpty) attachedCount++;
    itemAssetIds.add(ids);
  }

  return StudyImportRegionCropResult(
    assets: assets,
    itemAssetIds: itemAssetIds,
    skipped: skipped,
    attachedCount: attachedCount,
  );
}

/// Crops figure regions requested by question drafts and attaches the
/// resulting asset ids to each draft.
StudyImportAssetResult cropStudyImportAssets({
  required List<StudyImportDraftQuestion> drafts,
  required List<StudyImportChunk> chunks,
  int maxAssets = StudyLimits.maxAssets,
  int maxAssetBytes = StudyLimits.maxAssetBytes,
  int maxTotalBytes = 8 * 1024 * 1024,
  int maxEdgePixels = 1280,
  int jpegQuality = 85,
}) {
  final cropped = cropStudyImportRegions(
    requests: [for (final draft in drafts) draft.images],
    itemChunkIndexes: [for (final draft in drafts) draft.chunkIndex],
    chunks: chunks,
    maxAssets: maxAssets,
    maxAssetBytes: maxAssetBytes,
    maxTotalBytes: maxTotalBytes,
    maxEdgePixels: maxEdgePixels,
    jpegQuality: jpegQuality,
  );
  final output = <StudyImportDraftQuestion>[];
  for (var i = 0; i < drafts.length; i++) {
    final ids = cropped.itemAssetIds[i];
    output.add(ids.isEmpty ? drafts[i] : drafts[i].withAssetIds(ids));
  }
  return StudyImportAssetResult(
    drafts: output,
    assets: cropped.assets,
    questionCount: cropped.attachedCount,
    skipped: cropped.skipped,
  );
}

/// Crops figure regions requested by knowledge-point drafts and attaches the
/// resulting asset ids to each draft.
StudyKbImportAssetResult cropStudyKbImportAssets({
  required List<StudyKbImportDraft> drafts,
  required List<StudyImportChunk> chunks,
  int maxAssets = StudyLimits.maxAssets,
  int maxAssetBytes = StudyLimits.maxAssetBytes,
  int maxTotalBytes = 8 * 1024 * 1024,
  int maxEdgePixels = 1280,
  int jpegQuality = 85,
}) {
  final cropped = cropStudyImportRegions(
    requests: [for (final draft in drafts) draft.images],
    itemChunkIndexes: [for (final draft in drafts) draft.chunkIndex],
    chunks: chunks,
    maxAssets: maxAssets,
    maxAssetBytes: maxAssetBytes,
    maxTotalBytes: maxTotalBytes,
    maxEdgePixels: maxEdgePixels,
    jpegQuality: jpegQuality,
  );
  final output = <StudyKbImportDraft>[];
  for (var i = 0; i < drafts.length; i++) {
    final ids = cropped.itemAssetIds[i];
    output.add(ids.isEmpty ? drafts[i] : drafts[i].withAssetIds(ids));
  }
  return StudyKbImportAssetResult(
    drafts: output,
    assets: cropped.assets,
    pointCount: cropped.attachedCount,
    skipped: cropped.skipped,
  );
}

Uint8List? _cropToJpeg(
  img.Image source,
  StudyImportBBox box, {
  required int maxEdgePixels,
  required int maxAssetBytes,
  required int jpegQuality,
}) {
  if (source.width < 8 || source.height < 8) return null;
  const padding = 0.015;
  final left = _clampInt(
    ((box.left - padding).clamp(0.0, 1.0) * source.width).floor(),
    0,
    source.width - 1,
  );
  final top = _clampInt(
    ((box.top - padding).clamp(0.0, 1.0) * source.height).floor(),
    0,
    source.height - 1,
  );
  final right = _clampInt(
    ((box.right + padding).clamp(0.0, 1.0) * source.width).ceil(),
    1,
    source.width,
  );
  final bottom = _clampInt(
    ((box.bottom + padding).clamp(0.0, 1.0) * source.height).ceil(),
    1,
    source.height,
  );
  final width = right - left;
  final height = bottom - top;
  if (width < 8 || height < 8) return null;

  img.Image crop;
  try {
    crop = img.copyCrop(source, x: left, y: top, width: width, height: height);
  } catch (_) {
    return null;
  }
  crop = _downscale(crop, maxEdgePixels);

  var bytes = img.encodeJpg(crop, quality: jpegQuality);
  if (bytes.length > maxAssetBytes) {
    bytes = img.encodeJpg(crop, quality: 60);
  }
  if (bytes.length > maxAssetBytes) {
    final scale = math.sqrt(maxAssetBytes / bytes.length) * 0.9;
    final resized = _downscale(
      crop,
      math.max(1, (math.max(crop.width, crop.height) * scale).floor()),
    );
    bytes = img.encodeJpg(resized, quality: 70);
  }
  return bytes.length > maxAssetBytes ? null : bytes;
}

img.Image _downscale(img.Image image, int maxEdgePixels) {
  final longSide = math.max(image.width, image.height);
  if (longSide <= maxEdgePixels || longSide <= 0) return image;
  final scale = maxEdgePixels / longSide;
  return img.copyResize(
    image,
    width: math.max(1, (image.width * scale).round()),
    height: math.max(1, (image.height * scale).round()),
    interpolation: img.Interpolation.average,
  );
}

int _clampInt(int value, int lower, int upper) {
  if (value < lower) return lower;
  if (value > upper) return upper;
  return value;
}