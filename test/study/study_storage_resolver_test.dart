import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:saber/study/data/study_storage_resolver.dart';

void main() {
  late Directory temp;
  late String localAppData;
  late String localLowRoot;
  late String localAppRoot;
  late String tempRoot;
  late String supportDir;
  late String supportRoot;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('study_storage_resolver_');
    localAppData = p.join(temp.path, 'AppData', 'Local');
    localLowRoot = p.join(temp.path, 'AppData', 'LocalLow', 'Saber', 'study');
    localAppRoot = p.join(localAppData, 'Saber', 'study');
    tempRoot = p.join(temp.path, 'Temp', 'Saber', 'study');
    supportDir = p.join(
      temp.path,
      'AppData',
      'Roaming',
      'com.adilhanney',
      'Saber',
    );
    supportRoot = p.join(supportDir, 'study');
  });

  tearDown(() async {
    if (await temp.exists()) {
      try {
        await temp.delete(recursive: true);
      } on FileSystemException {
        // Best effort for test temp directories.
      }
    }
  });

  Map<String, String> windowsEnv() => {
    'LOCALAPPDATA': localAppData,
    'TEMP': p.join(temp.path, 'Temp'),
    'APPDATA': p.join(temp.path, 'AppData', 'Roaming'),
  };

  Future<void> probeOk(List<String> probes, String root) async {
    probes.add(root);
    await Directory(root).create(recursive: true);
  }

  Future<void> probeDenied(List<String> probes, String root) async {
    probes.add(root);
    throw FileSystemException(
      'Creation failed',
      root,
      const OSError('拒绝访问', 5),
    );
  }

  test(
    'Windows prefers a stable LocalLow directory when no legacy DB exists',
    () async {
      final probes = <String>[];
      final resolver = StudyStorageResolver(
        isWindows: true,
        environment: windowsEnv(),
        supportDirectoryProvider: () async => supportDir,
        probeDirectory: (root) => probeOk(probes, root),
        hasLegacyData: (_) => false,
      );
      final result = await resolver.resolve();
      expect(result.rootDirectory, localLowRoot);
      expect(result.locationLabel, 'LocalLow 用户数据目录');
      expect(probes, [localLowRoot]);
      expect(await Directory(localLowRoot).exists(), isTrue);
      expect(result.attempts, isEmpty);
    },
  );

  test(
    'recovers from the Windows Roaming PathAccessException reported by users',
    () async {
      final probes = <String>[];
      final resolver = StudyStorageResolver(
        isWindows: true,
        environment: windowsEnv(),
        supportDirectoryProvider: () async {
          throw FileSystemException(
            "Creation failed, path = 'C:\\Users\\zouha\\AppData\\Roaming\\com.adilhanney'",
            'C:\\Users\\zouha\\AppData\\Roaming\\com.adilhanney',
            const OSError('拒绝访问', 5),
          );
        },
        probeDirectory: (root) => probeOk(probes, root),
        hasLegacyData: (_) => false,
      );
      final result = await resolver.resolve();
      expect(result.rootDirectory, localLowRoot);
      expect(result.attempts.single, contains('应用支持目录不可用'));
      expect(result.attempts.single, contains('errno = 5'));
      expect(probes, [localLowRoot]);
      expect(await Directory(localLowRoot).exists(), isTrue);
    },
  );

  test(
    'falls back in order through LocalAppData, support and temp directories',
    () async {
      final probes = <String>[];
      final resolver = StudyStorageResolver(
        isWindows: true,
        environment: windowsEnv(),
        supportDirectoryProvider: () async => supportDir,
        probeDirectory: (root) async {
          if (root == tempRoot) {
            probes.add(root);
            await Directory(root).create(recursive: true);
          } else {
            await probeDenied(probes, root);
          }
        },
        hasLegacyData: (_) => false,
      );
      final result = await resolver.resolve();
      expect(result.rootDirectory, tempRoot);
      expect(result.locationLabel, contains('临时目录'));
      expect(probes, [localLowRoot, localAppRoot, supportRoot, tempRoot]);
      expect(result.attempts, hasLength(3));
      expect(await Directory(tempRoot).exists(), isTrue);
    },
  );

  test('continues using a writable legacy support directory that already contains study.db', () async {
    final probes = <String>[];
    final legacyRoots = <String>[];
    final resolver = StudyStorageResolver(
      isWindows: true,
      environment: windowsEnv(),
      supportDirectoryProvider: () async => supportDir,
      probeDirectory: (root) => probeOk(probes, root),
      hasLegacyData: (root) {
        legacyRoots.add(root);
        return root == supportRoot;
      },
    );
    final result = await resolver.resolve();
    expect(result.rootDirectory, supportRoot);
    expect(result.locationLabel, contains('已有学习库数据'));
    expect(legacyRoots, [supportRoot]);
    expect(probes, [supportRoot]);
    expect(await Directory(localLowRoot).exists(), isFalse);
  });

  test('does not silently open a new empty DB when legacy data exists but is not writable', () async {
    final probes = <String>[];
    final resolver = StudyStorageResolver(
      isWindows: true,
      environment: windowsEnv(),
      supportDirectoryProvider: () async => supportDir,
      probeDirectory: (root) => probeDenied(probes, root),
      hasLegacyData: (root) => root == supportRoot,
    );
    await expectLater(
      resolver.resolve(),
      throwsA(
        isA<StudyStorageException>()
            .having((error) => error.message, 'message', contains('停止初始化'))
            .having((error) => error.message, 'message', contains(supportRoot))
            .having((error) => error.attempts, 'attempts', hasLength(1)),
      ),
    );
    expect(probes, [supportRoot]);
    expect(await Directory(localLowRoot).exists(), isFalse);
  });

  test(
    'reports a readable error listing every attempted location when all fail',
    () async {
      final probes = <String>[];
      final resolver = StudyStorageResolver(
        isWindows: true,
        environment: windowsEnv(),
        supportDirectoryProvider: () async {
          throw FileSystemException('Creation failed', 'com.adilhanney');
        },
        probeDirectory: (root) => probeDenied(probes, root),
        hasLegacyData: (_) => false,
      );
      try {
        await resolver.resolve();
        fail('Expected StudyStorageException');
      } on StudyStorageException catch (error) {
        expect(error.message, contains('无法创建可写的学习库数据目录'));
        expect(error.message, contains('已尝试'));
        expect(error.message, contains('LocalLow 用户数据目录'));
        expect(error.message, contains(localLowRoot));
        expect(error.message, contains(localAppRoot));
        expect(error.message, contains(tempRoot));
        expect(error.attempts.length, greaterThanOrEqualTo(4));
      }
      expect(probes, [localLowRoot, localAppRoot, tempRoot]);
    },
  );

  test(
    'uses USERPROFILE to derive LocalLow when LOCALAPPDATA is absent',
    () async {
      final probes = <String>[];
      final resolver = StudyStorageResolver(
        isWindows: true,
        environment: {'USERPROFILE': temp.path},
        supportDirectoryProvider: () async => supportDir,
        probeDirectory: (root) => probeOk(probes, root),
        hasLegacyData: (_) => false,
      );
      final result = await resolver.resolve();
      expect(
        result.rootDirectory,
        p.join(temp.path, 'AppData', 'LocalLow', 'Saber', 'study'),
      );
    },
  );

  test('non-Windows keeps the application support directory', () async {
    final probes = <String>[];
    final resolver = StudyStorageResolver(
      isWindows: false,
      environment: const {},
      supportDirectoryProvider: () async => supportDir,
      probeDirectory: (root) => probeOk(probes, root),
    );
    final result = await resolver.resolve();
    expect(result.rootDirectory, supportRoot);
    expect(result.locationLabel, '应用支持目录');
    expect(probes, [supportRoot]);
  });

  test(
    'real filesystem probe creates and cleans its probe file in LocalLow',
    () async {
      final resolver = StudyStorageResolver(
        isWindows: true,
        environment: windowsEnv(),
        supportDirectoryProvider: () async {
          throw FileSystemException(
            'Creation failed',
            p.join(temp.path, 'AppData', 'Roaming', 'com.adilhanney'),
            const OSError('拒绝访问', 5),
          );
        },
        hasLegacyData: (_) => false,
      );
      final result = await resolver.resolve();
      expect(result.rootDirectory, localLowRoot);
      expect(result.locationLabel, 'LocalLow 用户数据目录');
      expect(await Directory(localLowRoot).exists(), isTrue);
      expect(await Directory(localLowRoot).list().toList(), isEmpty);
      expect(result.attempts.single, contains('应用支持目录不可用'));
    },
  );
}
