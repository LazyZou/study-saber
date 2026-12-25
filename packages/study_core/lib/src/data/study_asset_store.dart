import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../formats/study_asset_codec.dart';
import 'study_models.dart';
import 'study_repository.dart';

class PreparedStudyAsset {
  const PreparedStudyAsset({
    required this.id,
    required this.sha256,
    required this.mime,
    required this.relativePath,
    required this.byteSize,
    required this.created,
  });

  final String id;
  final String sha256;
  final String mime;
  final String relativePath;
  final int byteSize;

  /// True only when this invocation created the final content-addressed file.
  final bool created;
}

/// Stores decoded attachment bytes in a content-addressed directory. The
/// database keeps only the relative filename, MIME type and SHA-256.
class StudyAssetStore {
  StudyAssetStore(this.directoryPath);

  final String directoryPath;
  static int _tempCounter = 0;

  File fileFor(String relativePath) {
    if (p.basename(relativePath) != relativePath ||
        relativePath.contains('..')) {
      throw StudyExportException('非法附件相对路径：$relativePath');
    }
    return File(p.join(directoryPath, relativePath));
  }

  /// Writes a complete temp file, then renames it into the content-addressed
  /// path. Call this before opening the SQLite write transaction, so a database
  /// rollback never leaves partially visible rows.
  Future<PreparedStudyAsset> stage(StudyAsset asset) async {
    if (asset.bytes.length > StudyLimits.maxAssetBytes) {
      throw StateError('Attachment exceeds size limit after validation.');
    }
    final sha = sha256Hex(asset.bytes);
    final extension = extensionForAssetMime(asset.mime);
    final relativePath = '$sha$extension';
    final directory = Directory(directoryPath);
    await directory.create(recursive: true);
    final finalFile = fileFor(relativePath);
    var existed = false;
    if (await finalFile.exists()) {
      existed = true;
      try {
        final existing = await finalFile.readAsBytes();
        if (existing.length == asset.bytes.length &&
            sha256Hex(existing) == sha) {
          return PreparedStudyAsset(
            id: asset.id,
            sha256: sha,
            mime: asset.mime,
            relativePath: relativePath,
            byteSize: asset.bytes.length,
            created: false,
          );
        }
      } on FileSystemException {
        // Rewrite the broken blob below.
      }
    }

    final temp = File(
      p.join(
        directoryPath,
        '.stage-$sha-${DateTime.now().microsecondsSinceEpoch}-${_tempCounter++}.tmp',
      ),
    );
    try {
      await temp.writeAsBytes(asset.bytes, flush: true);
      if (await finalFile.exists()) await finalFile.delete();
      await temp.rename(finalFile.path);
    } catch (_) {
      try {
        if (await temp.exists()) await temp.delete();
      } on FileSystemException {
        // Preserve the original failure.
      }
      rethrow;
    }
    return PreparedStudyAsset(
      id: asset.id,
      sha256: sha,
      mime: asset.mime,
      relativePath: relativePath,
      byteSize: asset.bytes.length,
      created: !existed,
    );
  }

  Future<Uint8List> readVerified(StudyAssetRecord record) async {
    final file = fileFor(record.localPath);
    Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException catch (error) {
      throw StudyExportException(
        '附件“${record.id}”的文件缺失或不可读（${record.localPath}）：$error',
      );
    }
    if (bytes.length != record.byteSize || sha256Hex(bytes) != record.sha256) {
      throw StudyExportException(
        '附件“${record.id}”的文件损坏：大小或 SHA-256 与数据库记录不一致。',
      );
    }
    return bytes;
  }

  Future<void> deleteCreatedFile(String relativePath) async {
    try {
      final file = fileFor(relativePath);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Best-effort cleanup after a rolled-back import.
    } on StudyExportException {
      // Best-effort cleanup for an invalid path.
    }
  }
}
