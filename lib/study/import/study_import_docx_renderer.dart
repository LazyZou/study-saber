import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Converts a `.docx` payload into a PDF byte stream so the existing PDF page
/// renderer can feed complete page images (including figures and equations)
/// to the vision model.
typedef StudyDocxToPdfConverter = Future<Uint8List?> Function(
  Uint8List docxBytes,
);

const MethodChannel _androidDocxChannel = MethodChannel(
  'saber/study/docx_converter',
);

/// Converts a `.docx` payload to PDF using the bundled offline renderer.
///
/// Android uses the bundled LibreOfficeKit runtime in-process. Windows uses a
/// bundled LibreOffice runtime next to the executable, so both platforms work
/// without requiring Microsoft Word, Office, or a system LibreOffice install.
/// macOS and Linux fall back to a local LibreOffice executable.
///
/// Returns `null` when the current platform has no supported renderer or all
/// renderers fail. Callers should then fall back to text extraction with a
/// user-facing warning instead of failing the whole import.
Future<Uint8List?> convertStudyDocxToPdf(Uint8List docxBytes) async {
  if (Platform.isAndroid) {
    return _convertWithAndroidLibreOffice(docxBytes);
  }
  if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
    return null;
  }

  Directory? tempDir;
  try {
    tempDir = await Directory.systemTemp.createTemp('saber_docx_');
    final input = File('${tempDir.path}${Platform.pathSeparator}input.docx');
    await input.writeAsBytes(docxBytes, flush: true);

    final libreOffice = await _findLibreOffice();
    if (libreOffice == null) return null;
    return await _convertWithLibreOffice(tempDir, input.path, libreOffice);
  } catch (_) {
    return null;
  } finally {
    if (tempDir != null) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup; a lingering temp directory must not fail import.
      }
    }
  }
}

Future<Uint8List?> _convertWithAndroidLibreOffice(Uint8List docxBytes) async {
  try {
    final pdf = await _androidDocxChannel.invokeMethod<Uint8List>(
      'convertToPdf',
      {'bytes': docxBytes},
    );
    if (pdf == null || pdf.isEmpty) return null;
    return pdf;
  } catch (_) {
    return null;
  }
}

/// Converts a `.docx` file on disk into a temporary PDF file for note import.
///
/// The returned PDF file is intentionally left in the system temp directory
/// until the editor embeds it into the note's assets on save.
Future<String?> convertStudyDocxFileToTempPdf(String docxPath) async {
  try {
    final docxBytes = await File(docxPath).readAsBytes();
    final pdfBytes = await convertStudyDocxToPdf(docxBytes);
    if (pdfBytes == null || pdfBytes.isEmpty) return null;
    final pdfDir = await Directory.systemTemp.createTemp('saber_note_docx_');
    final pdfFile = File(
      '${pdfDir.path}${Platform.pathSeparator}converted.pdf',
    );
    await pdfFile.writeAsBytes(pdfBytes, flush: true);
    return pdfFile.path;
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> _convertWithLibreOffice(
  Directory tempDir,
  String inputPath,
  String executable,
) async {
  final profileDir = Directory(
    '${tempDir.path}${Platform.pathSeparator}lo-profile',
  );
  await profileDir.create(recursive: true);
  final result = await _runProcess(executable, [
    // Keep each import isolated from any LibreOffice window or user profile.
    '-env:UserInstallation=${Uri.directory(profileDir.path).toString().replaceFirst(RegExp(r'/$'), '')}',
    '--headless',
    '--norestore',
    '--nolockcheck',
    '--convert-to',
    'pdf',
    '--outdir',
    tempDir.path,
    inputPath,
  ], timeout: const Duration(seconds: 180));
  if (!result.succeeded) return null;
  final outputPath = '${tempDir.path}${Platform.pathSeparator}input.pdf';
  return _readNonEmptyFile(outputPath);
}

Future<String?> _findLibreOffice() async {
  if (Platform.isWindows) {
    // Windows must use only the runtime shipped with the app; never look for
    // Microsoft Word or a system-level LibreOffice installation.
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$executableDir\\libreoffice\\program\\soffice.com',
      '$executableDir\\libreoffice\\program\\soffice.exe',
    ];
    for (final candidate in candidates) {
      try {
        if (await File(candidate).exists()) return candidate;
      } catch (_) {
        // Ignore inaccessible candidate paths.
      }
    }
    return null;
  }

  final candidates = <String>[
    if (Platform.isMacOS) ...[
      '/Applications/LibreOffice.app/Contents/MacOS/soffice',
    ],
    if (Platform.isLinux) ...['/usr/bin/libreoffice', '/usr/bin/soffice'],
  ];
  for (final candidate in candidates) {
    try {
      if (await File(candidate).exists()) return candidate;
    } catch (_) {
      // Ignore inaccessible candidate paths.
    }
  }
  return null;
}

Future<Uint8List?> _readNonEmptyFile(String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

class _ProcessOutcome {
  const _ProcessOutcome({required this.exitCode, required this.timedOut});

  final int exitCode;
  final bool timedOut;

  bool get succeeded => !timedOut && exitCode == 0;
}

Future<_ProcessOutcome> _runProcess(
  String executable,
  List<String> arguments, {
  required Duration timeout,
}) async {
  final process = await Process.start(executable, arguments);
  final stdoutFuture = process.stdout.drain<void>();
  final stderrFuture = process.stderr.drain<void>();
  try {
    final exitCode = await process.exitCode.timeout(timeout);
    await Future.wait([stdoutFuture, stderrFuture]);
    return _ProcessOutcome(exitCode: exitCode, timedOut: false);
  } on TimeoutException {
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', [
          '/PID',
          '${process.pid}',
          '/T',
          '/F',
        ]).timeout(const Duration(seconds: 5));
      } catch (_) {
        // Fall through to killing the launcher process below.
      }
    }
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } catch (_) {
      // The process is detached from our wait; temp cleanup is best-effort.
    }
    return const _ProcessOutcome(exitCode: -1, timedOut: true);
  } finally {
    stdoutFuture.ignore();
    stderrFuture.ignore();
  }
}
