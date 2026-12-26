import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:xml/xml.dart';

class StudyOrganizerFileException implements Exception {
  const StudyOrganizerFileException(this.message);
  final String message;
  @override
  String toString() => message;
}

class StudySourceSegment {
  const StudySourceSegment({required this.text, this.pageNumber});
  final String text;
  final int? pageNumber;
}

class StudySourceDocument {
  const StudySourceDocument({
    required this.fileName,
    required this.extension,
    required this.segments,
    required this.fullText,
  });
  final String fileName;
  final String extension;
  final List<StudySourceSegment> segments;
  final String fullText;

  bool get isPdf => extension == 'pdf';
}

class StudyOrganizerFileExtractor {
  const StudyOrganizerFileExtractor();

  static const supportedExtensions = {'pdf', 'docx', 'txt', 'md', 'markdown'};

  Future<StudySourceDocument> extract({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    if (ext == 'doc') {
      throw const StudyOrganizerFileException(
        '暂不支持旧版 .doc 文件，请另存为 .docx 或 PDF 后再试。',
      );
    }
    if (!supportedExtensions.contains(ext)) {
      throw const StudyOrganizerFileException(
        '仅支持文字版 PDF、Word（.docx）、UTF-8 TXT 和 Markdown 文件；'
        '扫描件、图片及其他格式暂不支持。',
      );
    }
    if (bytes.isEmpty) {
      throw const StudyOrganizerFileException('文件为空，无法整理。');
    }
    final List<StudySourceSegment> segments;
    switch (ext) {
      case 'pdf':
        segments = await _extractPdf(fileName, bytes);
      case 'docx':
        segments = [StudySourceSegment(text: _extractDocx(bytes))];
      case 'txt':
      case 'md':
      case 'markdown':
        final text = _decodeUtf8(bytes);
        if (text.trim().isEmpty) {
          throw const StudyOrganizerFileException('文件没有可整理的文字内容。');
        }
        segments = [StudySourceSegment(text: text)];
      default:
        throw const StudyOrganizerFileException('不支持的文件格式。');
    }
    final full = segments
        .map(
          (s) => s.pageNumber == null
              ? s.text
              : '[第 ${s.pageNumber} 页]\n${s.text}',
        )
        .join('\n\n')
        .trim();
    if (_visibleChars(full) < 20) {
      throw const StudyOrganizerFileException(
        '没有提取到足够的文字。扫描版 PDF/图片需要视觉识别，本功能暂不支持。',
      );
    }
    return StudySourceDocument(
      fileName: fileName,
      extension: ext,
      segments: List.unmodifiable(segments),
      fullText: full,
    );
  }

  String _decodeUtf8(Uint8List bytes) {
    try {
      var text = utf8.decode(bytes);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      return text;
    } on FormatException {
      throw const StudyOrganizerFileException(
        'TXT/Markdown 必须是 UTF-8 编码（不是 GBK/GB18030 等其他编码）。',
      );
    }
  }

  Future<List<StudySourceSegment>> _extractPdf(
    String fileName,
    Uint8List bytes,
  ) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openData(bytes, sourceName: fileName);
      final segments = <StudySourceSegment>[];
      for (var i = 0; i < document.pages.length; i++) {
        final page = document.pages[i];
        final raw = await page.loadText();
        final text = (raw?.fullText ?? '').replaceAll('\r\n', '\n').trim();
        if (text.isEmpty) continue;
        segments.add(StudySourceSegment(text: text, pageNumber: i + 1));
      }
      final nonEmpty = segments.where((s) => _visibleChars(s.text) > 0).length;
      if (nonEmpty == 0) {
        throw const StudyOrganizerFileException(
          'PDF 没有可提取的文字层（可能是扫描件或图片），暂不支持整理。',
        );
      }
      if (document.pages.isNotEmpty &&
          nonEmpty < (document.pages.length * 0.3).ceil()) {
        throw const StudyOrganizerFileException(
          'PDF 大部分页面没有可提取文字，可能是扫描件；本功能只支持文字版 PDF。',
        );
      }
      return segments;
    } on StudyOrganizerFileException {
      rethrow;
    } catch (_) {
      throw const StudyOrganizerFileException('无法读取 PDF（文件损坏、已加密或格式不受支持）。');
    } finally {
      try {
        await document?.dispose();
      } catch (_) {}
    }
  }

  String _extractDocx(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      final entry = archive.files.firstWhere(
        (f) => f.name == 'word/document.xml',
        orElse: () =>
            throw const StudyOrganizerFileException('Word 文件缺少正文内容，无法读取。'),
      );
      final xml = XmlDocument.parse(utf8.decode(entry.content as List<int>));
      final buffer = StringBuffer();
      for (final paragraph in xml.findAllElements('w:p')) {
        final text = StringBuffer();
        for (final node in paragraph.descendants) {
          if (node is XmlElement) {
            if (node.name.local == 't') {
              text.write(node.innerText);
            } else if (node.name.local == 'tab') {
              text.write('\t');
            } else if (node.name.local == 'br') {
              text.write('\n');
            }
          }
        }
        final line = text.toString().trim();
        if (line.isNotEmpty) buffer.writeln(line);
      }
      final result = buffer.toString().trim();
      if (result.isEmpty) {
        throw const StudyOrganizerFileException('Word 文件中没有可提取的文字内容。');
      }
      return result;
    } on StudyOrganizerFileException {
      rethrow;
    } catch (_) {
      throw const StudyOrganizerFileException(
        '无法读取 Word（.docx）文件：文件损坏、受密码保护或不是有效的 .docx。',
      );
    }
  }

  int _visibleChars(String text) => text
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(RegExp(r'[\uFFFD\u0000-\u001F]'), '')
      .length;
}
