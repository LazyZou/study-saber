import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:study_core/study_core.dart';

/// A JSON file chosen by the user for import.
class PickedStudyFile {
  const PickedStudyFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Raised before reading a file that already exceeds the data-layer limit.
class StudyFileTooLargeException implements Exception {
  const StudyFileTooLargeException({
    required this.actualBytes,
    required this.maxBytes,
  });

  final int actualBytes;
  final int maxBytes;

  @override
  String toString() {
    String format(int bytes) {
      final mib = bytes / (1024 * 1024);
      return '${mib.toStringAsFixed(mib < 10 ? 1 : 0)} MiB';
    }

    return '文件大小（${format(actualBytes)}）超过导入上限 '
        '${format(maxBytes)}，请精简文件后重试。';
  }
}

/// A readable, user-facing failure from the Android document picker.
class StudyAndroidFilePickException implements Exception {
  const StudyAndroidFilePickException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Result of showing the platform save dialog for an export.
class StudySaveResult {
  const StudySaveResult._({required this.saved, this.location});

  const StudySaveResult.saved(String location)
    : this._(saved: true, location: location);

  const StudySaveResult.cancelled() : this._(saved: false);

  final bool saved;

  /// Platform-provided destination (usually a `file://` URI), when available.
  final String? location;
}

/// Injectable Android picker abstraction so tests never invoke the channel.
abstract class StudyAndroidFilePicker {
  const StudyAndroidFilePicker();

  Future<PickedStudyFile?> pickJson({required int maxBytes});
}

/// Reads the selected document bytes directly through Android's
/// `ContentResolver`, without asking file_picker to resolve a cache path.
///
/// file_picker 13.x can throw `unknown_path / Failed to retrieve path` for
/// documents from Downloads/cloud/third-party providers even though the app
/// can open their content URI. The native side of this channel (MainActivity)
/// returns the bytes and display name directly while the URI grant is active.
class MethodChannelStudyAndroidFilePicker implements StudyAndroidFilePicker {
  const MethodChannelStudyAndroidFilePicker();

  static const MethodChannel channel = MethodChannel('saber/study/file_picker');

  @override
  Future<PickedStudyFile?> pickJson({required int maxBytes}) =>
      _pick('pickJson', maxBytes: maxBytes);

  Future<PickedStudyFile?> pickDocument({required int maxBytes}) =>
      _pick('pickDocument', maxBytes: maxBytes);

  Future<PickedStudyFile?> _pick(String method, {required int maxBytes}) async {
    try {
      final result = await channel.invokeMapMethod<String, Object?>(method, {
        'maxBytes': maxBytes,
      });
      if (result == null) return null;
      final rawName = result['name'];
      final name = rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : 'study-import.json';
      final rawBytes = result['bytes'];
      final Uint8List bytes;
      if (rawBytes is Uint8List) {
        bytes = rawBytes;
      } else if (rawBytes is List<int>) {
        bytes = Uint8List.fromList(rawBytes);
      } else if (rawBytes is List) {
        bytes = Uint8List.fromList(rawBytes.cast<int>());
      } else {
        throw const StudyAndroidFilePickException('系统文件选择器没有返回可读取的文件内容，请重新选择。');
      }
      if (bytes.length > maxBytes) {
        throw StudyFileTooLargeException(
          actualBytes: bytes.length,
          maxBytes: maxBytes,
        );
      }
      return PickedStudyFile(name: name, bytes: bytes);
    } on PlatformException catch (error) {
      if (error.code == 'too_large') {
        final reported = int.tryParse(error.message ?? '');
        throw StudyFileTooLargeException(
          actualBytes: reported ?? (maxBytes + 1),
          maxBytes: maxBytes,
        );
      }
      throw StudyAndroidFilePickException(_messageFor(error));
    }
  }

  String _messageFor(PlatformException error) {
    switch (error.code) {
      case 'permission_denied':
        return '系统没有授予读取该文件的权限。请改用“文件管理/设备存储”找到这个 JSON 文件后重新选择。';
      case 'already_active':
        return '文件选择器正在使用中，请先完成或关闭当前选择窗口，再重新选择。';
      case 'explorer_not_found':
        return '没有找到可用的系统文件选择器。请确认系统“文件管理”可用，或从文件管理中将该 JSON 文件分享到 Saber。';
      case 'no_uri':
      case 'read_failed':
      case 'picker_failed':
        final detail = error.message?.trim();
        final suffix = (detail == null || detail.isEmpty) ? '' : '：$detail';
        return '无法读取所选文件$suffix。请改用“文件管理/设备存储”找到这个 JSON 文件后重新选择，'
            '不要从“最近/下载/微信”等快捷入口选择。';
      default:
        return '系统未能读取所选文件（${error.code}）。请改用“文件管理/设备存储”找到这个 JSON 文件后重新选择。';
    }
  }
}

/// Thin, injectable wrapper around platform file I/O.
///
/// Windows/other platforms use file_picker: the picker is asked for the file
/// length first (when available) and bytes are read only after the size guard.
/// Android uses a small native channel in MainActivity that reads the SAF
/// document via ContentResolver directly; this avoids file_picker's cache-path
/// failures (`unknown_path`) for Downloads/cloud/third-party document
/// providers while keeping the same 32 MiB guard.
class StudyFileService {
  const StudyFileService({
    StudyAndroidFilePicker? androidPicker,
    bool? useAndroidPicker,
  }) : _androidPicker = androidPicker,
       _useAndroidPicker = useAndroidPicker;

  final StudyAndroidFilePicker? _androidPicker;
  final bool? _useAndroidPicker;

  Future<PickedStudyFile?> pickStudyJson() async {
    if (_useAndroidPicker ?? Platform.isAndroid) {
      final picker =
          _androidPicker ?? const MethodChannelStudyAndroidFilePicker();
      final picked = await picker.pickJson(
        maxBytes: StudyLimits.maxImportBytes,
      );
      if (picked == null) return null;
      if (picked.bytes.length > StudyLimits.maxImportBytes) {
        throw StudyFileTooLargeException(
          actualBytes: picked.bytes.length,
          maxBytes: StudyLimits.maxImportBytes,
        );
      }
      return picked;
    }

    final file = await FilePicker.pickFile(
      dialogTitle: '选择学习库 JSON',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > StudyLimits.maxImportBytes) {
      throw StudyFileTooLargeException(
        actualBytes: length,
        maxBytes: StudyLimits.maxImportBytes,
      );
    }
    return PickedStudyFile(name: file.name, bytes: await file.readAsBytes());
  }

  Future<StudySaveResult> saveStudyJson({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final uri = await FilePicker.saveFile(
      dialogTitle: '保存学习库 JSON',
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
    );
    if (uri == null) return const StudySaveResult.cancelled();
    return StudySaveResult.saved(uri.toString());
  }

  /// Picks a text-based source document for the built-in AI organizer.
  /// Android uses the same native ContentResolver channel as JSON import;
  /// other platforms use file_picker with extension filtering.
  Future<PickedStudyFile?> pickOrganizerFile() async {
    const maxBytes = StudyLimits.maxImportBytes;
    if (_useAndroidPicker ?? Platform.isAndroid) {
      final picker =
          _androidPicker ?? const MethodChannelStudyAndroidFilePicker();
      if (picker is MethodChannelStudyAndroidFilePicker) {
        return picker.pickDocument(maxBytes: maxBytes);
      }
      return picker.pickJson(maxBytes: maxBytes);
    }
    final file = await FilePicker.pickFile(
      dialogTitle: '选择题库整理文件（PDF / DOCX / TXT / Markdown）',
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'docx', 'txt', 'md', 'markdown'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > maxBytes) {
      throw StudyFileTooLargeException(actualBytes: length, maxBytes: maxBytes);
    }
    return PickedStudyFile(name: file.name, bytes: await file.readAsBytes());
  }
}
