import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef StudySupportDirectoryProvider = Future<String> Function();
typedef StudyWritableProbe = Future<void> Function(String rootDirectory);
typedef StudyLegacyDataDetector = bool Function(String rootDirectory);

/// Result of choosing a persistent, writable root for the study database.
class StudyStorageResolution {
  const StudyStorageResolution({
    required this.rootDirectory,
    required this.locationLabel,
    required this.attempts,
  });

  final String rootDirectory;
  final String locationLabel;

  /// Human-readable probe results, including failures recovered from.
  final List<String> attempts;
}

/// Thrown when no candidate study directory can be created and written.
class StudyStorageException implements Exception {
  const StudyStorageException(this.message, {this.attempts = const []});

  final String message;
  final List<String> attempts;

  @override
  String toString() => message;
}

/// Chooses a writable directory for `study.db` and its assets.
///
/// Windows normally resolves application-support data under Roaming AppData,
/// which can be denied when the app process runs with a restricted/low
/// integrity token (observed as `PathAccessException ... com.adilhanney`).
/// Windows' designated Low-integrity-writable location is `AppData\LocalLow`,
/// which is also writable from normal/elevated processes. We therefore prefer
/// a stable `LocalLow\Saber\study` directory and only use the previous
/// application-support directory when it already contains a study database.
class StudyStorageResolver {
  StudyStorageResolver({
    bool? isWindows,
    Map<String, String>? environment,
    StudySupportDirectoryProvider? supportDirectoryProvider,
    StudyWritableProbe? probeDirectory,
    StudyLegacyDataDetector? hasLegacyData,
  }) : _isWindows = isWindows,
       _environment = environment,
       _supportDirectoryProvider =
           supportDirectoryProvider ?? _defaultSupportDirectory,
       _probeDirectory = probeDirectory ?? _probeWritable,
       _hasLegacyData = hasLegacyData ?? _defaultHasLegacyData;

  final bool? _isWindows;
  final Map<String, String>? _environment;
  final StudySupportDirectoryProvider _supportDirectoryProvider;
  final StudyWritableProbe _probeDirectory;
  final StudyLegacyDataDetector _hasLegacyData;

  Future<StudyStorageResolution> resolve() async {
    final windows = _isWindows ?? Platform.isWindows;
    final environment = _environment ?? Platform.environment;
    final attempts = <String>[];
    String? supportDirectory;
    try {
      supportDirectory = await _supportDirectoryProvider();
    } catch (error) {
      attempts.add('应用支持目录不可用：${_friendlyError(error)}');
    }

    if (!windows) {
      if (supportDirectory == null || supportDirectory.trim().isEmpty) {
        throw StudyStorageException(
          '无法确定学习库数据目录。${attempts.isEmpty ? '' : '\n${attempts.join('\n')}'}',
          attempts: List.unmodifiable(attempts),
        );
      }
      final root = p.join(supportDirectory.trim(), 'study');
      try {
        await _probeDirectory(root);
      } catch (error) {
        final message = '无法创建可写的学习库数据目录：$root\n${_friendlyError(error)}';
        attempts.add('应用支持目录不可写：$root（${_friendlyError(error)}）');
        throw StudyStorageException(
          message,
          attempts: List.unmodifiable(attempts),
        );
      }
      return StudyStorageResolution(
        rootDirectory: root,
        locationLabel: '应用支持目录',
        attempts: List.unmodifiable(attempts),
      );
    }

    if (supportDirectory != null && supportDirectory.trim().isNotEmpty) {
      final legacyRoot = p.join(supportDirectory.trim(), 'study');
      var legacyExists = false;
      try {
        legacyExists = _hasLegacyData(legacyRoot);
      } catch (_) {
        legacyExists = false;
      }
      if (legacyExists) {
        try {
          await _probeDirectory(legacyRoot);
          return StudyStorageResolution(
            rootDirectory: legacyRoot,
            locationLabel: '应用支持目录（已有学习库数据）',
            attempts: List.unmodifiable(attempts),
          );
        } catch (error) {
          attempts.add('已有数据目录不可写：$legacyRoot（${_friendlyError(error)}）');
          throw StudyStorageException(
            '检测到已有学习库数据，但当前权限无法写入该目录：\n$legacyRoot\n'
            '为避免打开一个空白的新书库，已停止初始化。请以可写入该目录的账户运行；'
            '或先备份并移走该目录后重试。\n${_friendlyError(error)}',
            attempts: List.unmodifiable(attempts),
          );
        }
      }
    }

    final candidates = _windowsCandidates(environment, supportDirectory);
    for (final candidate in candidates) {
      try {
        await _probeDirectory(candidate.path);
        return StudyStorageResolution(
          rootDirectory: candidate.path,
          locationLabel: candidate.label,
          attempts: List.unmodifiable(attempts),
        );
      } catch (error) {
        attempts.add(
          '${candidate.label}不可写：${candidate.path}（${_friendlyError(error)}）',
        );
      }
    }

    final buffer = StringBuffer(
      '无法创建可写的学习库数据目录。请检查当前用户的 AppData\\LocalLow 或临时目录写入权限。\n已尝试：',
    );
    for (final attempt in attempts) {
      buffer.write('\n• $attempt');
    }
    throw StudyStorageException(
      buffer.toString(),
      attempts: List.unmodifiable(attempts),
    );
  }

  List<_StorageCandidate> _windowsCandidates(
    Map<String, String> environment,
    String? supportDirectory,
  ) {
    final candidates = <_StorageCandidate>[];
    final seen = <String>{};

    void add(String? path, String label) {
      if (path == null || path.trim().isEmpty) return;
      final normalized = p.normalize(path.trim());
      if (seen.add(normalized.toLowerCase())) {
        candidates.add(_StorageCandidate(normalized, label));
      }
    }

    final localAppData = _env(environment, 'LOCALAPPDATA');
    if (localAppData != null) {
      add(
        p.join(p.dirname(localAppData), 'LocalLow', 'Saber', 'study'),
        'LocalLow 用户数据目录',
      );
    }
    final userProfile = _env(environment, 'USERPROFILE');
    if (userProfile != null) {
      add(
        p.join(userProfile, 'AppData', 'LocalLow', 'Saber', 'study'),
        'LocalLow 用户数据目录',
      );
    }
    if (localAppData != null) {
      add(p.join(localAppData, 'Saber', 'study'), '本地应用数据目录');
    }
    if (supportDirectory != null && supportDirectory.trim().isNotEmpty) {
      add(p.join(supportDirectory.trim(), 'study'), '应用支持目录');
    }
    final temp = _env(environment, 'TEMP') ?? _env(environment, 'TMP');
    if (temp != null) {
      add(p.join(temp, 'Saber', 'study'), '临时目录（可能被系统清理）');
    }
    return candidates;
  }

  String? _env(Map<String, String> environment, String key) {
    final value = environment[key] ?? environment[key.toLowerCase()];
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  static Future<void> _probeWritable(String rootDirectory) async {
    final directory = Directory(rootDirectory);
    await directory.create(recursive: true);
    final probe = File(
      p.join(
        rootDirectory,
        '.study-write-probe-$pid-${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      await probe.writeAsString('ok', flush: true);
    } finally {
      try {
        if (await probe.exists()) await probe.delete();
      } on FileSystemException {
        // Best-effort cleanup of the tiny probe file.
      }
    }
  }

  static bool _defaultHasLegacyData(String rootDirectory) =>
      File(p.join(rootDirectory, 'study.db')).existsSync();

  static Future<String> _defaultSupportDirectory() async =>
      (await getApplicationSupportDirectory()).path;

  static String _friendlyError(Object error) {
    final text = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > 320 ? '${text.substring(0, 320)}…' : text;
  }
}

class _StorageCandidate {
  const _StorageCandidate(this.path, this.label);

  final String path;
  final String label;
}
