import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:study_core/study_core.dart';

class _FakeAndroidPicker implements StudyAndroidFilePicker {
  _FakeAndroidPicker({this.file, this.error});

  PickedStudyFile? file;
  Object? error;
  int calls = 0;
  int? requestedMaxBytes;

  @override
  Future<PickedStudyFile?> pickJson({required int maxBytes}) async {
    calls++;
    requestedMaxBytes = maxBytes;
    final failure = error;
    if (failure != null) throw failure;
    return file;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StudyFileService Android picker branch', () {
    test('uses injected native picker, forwards the 32 MiB limit and returns bytes', () async {
      final fake = _FakeAndroidPicker(
        file: PickedStudyFile(
          name: 'math-g7-up.json',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
      );
      final service = StudyFileService(
        androidPicker: fake,
        useAndroidPicker: true,
      );
      final picked = await service.pickStudyJson();
      expect(picked?.name, 'math-g7-up.json');
      expect(picked?.bytes, [1, 2, 3]);
      expect(fake.calls, 1);
      expect(fake.requestedMaxBytes, StudyLimits.maxImportBytes);
    });

    test('returns null when the user cancels', () async {
      final fake = _FakeAndroidPicker();
      final service = StudyFileService(
        androidPicker: fake,
        useAndroidPicker: true,
      );
      expect(await service.pickStudyJson(), isNull);
      expect(fake.calls, 1);
    });

    test(
      'rejects bytes over the import limit even from an injected picker',
      () async {
        final fake = _FakeAndroidPicker(
          file: PickedStudyFile(
            name: 'too-big.json',
            bytes: Uint8List(StudyLimits.maxImportBytes + 1),
          ),
        );
        final service = StudyFileService(
          androidPicker: fake,
          useAndroidPicker: true,
        );
        await expectLater(
          service.pickStudyJson(),
          throwsA(
            isA<StudyFileTooLargeException>()
                .having(
                  (error) => error.actualBytes,
                  'actualBytes',
                  StudyLimits.maxImportBytes + 1,
                )
                .having(
                  (error) => error.maxBytes,
                  'maxBytes',
                  StudyLimits.maxImportBytes,
                ),
          ),
        );
      },
    );

    test('propagates the user-facing Android read error', () async {
      final fake = _FakeAndroidPicker(
        error: const StudyAndroidFilePickException(
          '无法读取所选文件。请改用“文件管理/设备存储”找到这个 JSON 文件后重新选择。',
        ),
      );
      final service = StudyFileService(
        androidPicker: fake,
        useAndroidPicker: true,
      );
      await expectLater(
        service.pickStudyJson(),
        throwsA(
          isA<StudyAndroidFilePickException>().having(
            (error) => error.message,
            'message',
            contains('文件管理/设备存储'),
          ),
        ),
      );
    });
  });

  group('MethodChannelStudyAndroidFilePicker', () {
    const picker = MethodChannelStudyAndroidFilePicker();
    const channel = MethodChannelStudyAndroidFilePicker.channel;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('receives display name and bytes from the native side', () async {
      Map<Object?, Object?>? arguments;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'pickJson');
        arguments = call.arguments as Map<Object?, Object?>;
        return <String, Object?>{
          'name': 'math-g7-up-knowledge-base.json',
          'bytes': Uint8List.fromList([123, 125]),
        };
      });
      final picked = await picker.pickJson(
        maxBytes: StudyLimits.maxImportBytes,
      );
      expect(picked?.name, 'math-g7-up-knowledge-base.json');
      expect(picked?.bytes, [123, 125]);
      expect(arguments?['maxBytes'], StudyLimits.maxImportBytes);
    });

    test('null result means the user cancelled', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      expect(
        await picker.pickJson(maxBytes: StudyLimits.maxImportBytes),
        isNull,
      );
    });

    test('maps native too_large error to StudyFileTooLargeException', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'too_large',
          message: '${StudyLimits.maxImportBytes + 9}',
        );
      });
      await expectLater(
        picker.pickJson(maxBytes: StudyLimits.maxImportBytes),
        throwsA(
          isA<StudyFileTooLargeException>().having(
            (error) => error.actualBytes,
            'actualBytes',
            StudyLimits.maxImportBytes + 9,
          ),
        ),
      );
    });

    test(
      'maps permission/native read failures to a friendly Chinese exception',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(
            code: 'permission_denied',
            message: '系统没有授予读取此文件的权限。',
          );
        });
        await expectLater(
          picker.pickJson(maxBytes: StudyLimits.maxImportBytes),
          throwsA(
            isA<StudyAndroidFilePickException>().having(
              (error) => error.message,
              'message',
              contains('系统没有授予读取该文件的权限'),
            ),
          ),
        );

        messenger.setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(
            code: 'read_failed',
            message: '系统文件提供方没有返回可读取的数据流。',
          );
        });
        await expectLater(
          picker.pickJson(maxBytes: StudyLimits.maxImportBytes),
          throwsA(
            isA<StudyAndroidFilePickException>().having(
              (error) => error.message,
              'message',
              allOf(
                contains('无法读取所选文件'),
                contains('文件管理/设备存储'),
                contains('系统文件提供方没有返回可读取的数据流'),
              ),
            ),
          ),
        );
      },
    );

    test(
      'unexpected byte payload is reported as a friendly read failure',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          return <String, Object?>{'name': 'bad.json', 'bytes': 'not-bytes'};
        });
        await expectLater(
          picker.pickJson(maxBytes: StudyLimits.maxImportBytes),
          throwsA(
            isA<StudyAndroidFilePickException>().having(
              (error) => error.message,
              'message',
              contains('没有返回可读取的文件内容'),
            ),
          ),
        );
      },
    );
  });
}
