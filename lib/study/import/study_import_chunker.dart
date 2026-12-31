import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_docx_renderer.dart';

/// Kind of user-supplied document that can be turned into study questions.
enum StudyImportSourceKind {
  pdf('PDF 文档'),
  docx('Word 文档'),
  plainText('文本文件'),
  image('图片');

  const StudyImportSourceKind(this.label);

  final String label;
}

/// A readable, user-facing failure while reading a source document.
class StudyImportChunkException implements Exception {
  const StudyImportChunkException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One unit of source content sent to the model in a single request.
class StudyImportChunk {
  const StudyImportChunk({
    required this.label,
    this.text,
    this.imageBytes,
    this.imageMime,
  });

  /// Human-readable location, e.g. `第 3 页` or `段 2`.
  final String label;

  /// Extracted text for text-based chunks.
  final String? text;

  /// Compressed image bytes for vision chunks.
  final Uint8List? imageBytes;
  final String? imageMime;

  bool get isImage => imageBytes != null;
}

/// The chunked representation of one source document.
class StudyImportChunkSet {
  const StudyImportChunkSet({
    required this.kind,
    required this.chunks,
    this.warnings = const [],
  });

  final StudyImportSourceKind kind;
  final List<StudyImportChunk> chunks;
  final List<String> warnings;
}

/// Turns a picked PDF, Word document, text file or image into model-sized
/// chunks: PDF pages and images become compressed JPEG pictures for a
/// vision model; text sources become paragraph-aligned text chunks.
class StudyImportChunker {
  const StudyImportChunker({
    this.maxPdfPages = 60,
    this.maxTextChunkCharacters = 3600,
    this.maxImageEdgePixels = 1600,
    this.jpegQuality = 80,
    this.renderPdfPages,
    this.convertDocxToPdf,
  });

  /// Upper bound of PDF pages processed in one import.
  final int maxPdfPages;

  /// Soft upper bound of characters per text chunk.
  final int maxTextChunkCharacters;

  /// Longest edge (in pixels) of a rendered PDF page or resized image.
  final int maxImageEdgePixels;
  final int jpegQuality;

  /// Test hook that replaces PDFium rendering. Each entry is the JPEG bytes
  /// of one page.
  final Future<List<Uint8List>> Function(PickedStudyFile file, int maxPages)?
  renderPdfPages;

  /// Optional `.docx` to PDF conversion hook. When omitted, desktop imports
  /// use local Word/LibreOffice tooling and mobile imports fall back to text.
  final StudyDocxToPdfConverter? convertDocxToPdf;

  static const Set<String> _textExtensions = {'txt', 'md', 'markdown', 'text'};
  static const Set<String> _imageExtensions = {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'bmp',
    'gif',
  };

  /// Resolves the source kind from the file name, or throws a
  /// [StudyImportChunkException] with a user-facing hint.
  StudyImportSourceKind kindFor(String fileName) {
    final lower = fileName.toLowerCase();
    final dot = lower.lastIndexOf('.');
    final ext = dot < 0 ? '' : lower.substring(dot + 1);
    if (ext == 'pdf') return StudyImportSourceKind.pdf;
    if (ext == 'docx') return StudyImportSourceKind.docx;
    if (ext == 'doc') {
      throw const StudyImportChunkException(
        '暂不支持旧版 .doc 文件。请先在 Word/WPS 里“另存为 .docx”，再重新选择。',
      );
    }
    if (_textExtensions.contains(ext)) return StudyImportSourceKind.plainText;
    if (_imageExtensions.contains(ext)) return StudyImportSourceKind.image;
    throw StudyImportChunkException(
      '不支持的文件类型${ext.isEmpty ? '' : '（.$ext）'}。'
      '请选择 PDF、.docx、.txt/.md 或图片（png/jpg/webp/bmp/gif）。',
    );
  }

  Future<StudyImportChunkSet> chunk({
    required PickedStudyFile file,
    void Function(int done, int total, String label)? onExtractProgress,
  }) async {
    switch (kindFor(file.name)) {
      case StudyImportSourceKind.pdf:
        return _chunkPdf(file, onExtractProgress);
      case StudyImportSourceKind.docx:
        return _chunkDocx(file, onExtractProgress);
      case StudyImportSourceKind.plainText:
        return _chunkText(_decodeText(file));
      case StudyImportSourceKind.image:
        return _chunkImage(file);
    }
  }

  Future<StudyImportChunkSet> _chunkPdf(
    PickedStudyFile file,
    void Function(int done, int total, String label)? onExtractProgress,
  ) async {
    final List<Uint8List> rendered;
    final warnings = <String>[];
    final override = renderPdfPages;
    if (override != null) {
      rendered = await override(file, maxPdfPages);
    } else {
      final result = await _renderPdfPages(file, onExtractProgress);
      rendered = result.images;
      warnings.addAll(result.warnings);
    }
    final chunks = <StudyImportChunk>[
      for (var i = 0; i < rendered.length; i++)
        StudyImportChunk(
          label: '第 ${i + 1} 页',
          imageBytes: rendered[i],
          imageMime: 'image/jpeg',
        ),
    ];
    return StudyImportChunkSet(
      kind: StudyImportSourceKind.pdf,
      chunks: chunks,
      warnings: warnings,
    );
  }

  Future<_PdfRenderResult> _renderPdfPages(
    PickedStudyFile file,
    void Function(int done, int total, String label)? onExtractProgress,
  ) async {
    await pdfrxFlutterInitialize();
    final PdfDocument document;
    try {
      document = await PdfDocument.openData(file.bytes, sourceName: file.name);
    } catch (error) {
      throw StudyImportChunkException('无法打开这个 PDF（$error）。请确认文件没有损坏或加密。');
    }
    try {
      final pages = document.pages;
      if (pages.isEmpty) {
        throw const StudyImportChunkException('这个 PDF 没有可读取的页面。');
      }
      final total = math.min(pages.length, maxPdfPages);
      final warnings = <String>[];
      if (pages.length > maxPdfPages) {
        warnings.add('PDF 共 ${pages.length} 页，本次只处理前 $maxPdfPages 页。');
      }
      final images = <Uint8List>[];
      for (var i = 0; i < total; i++) {
        onExtractProgress?.call(i, total, '第 ${i + 1}/$total 页');
        final page = pages[i];
        final longSide = math.max(page.width, page.height);
        final scale = longSide <= 0 ? 1.0 : maxImageEdgePixels / longSide;
        final pixelWidth = math.max(1, (page.width * scale).round());
        final pixelHeight = math.max(1, (page.height * scale).round());
        PdfImage? rendered;
        try {
          rendered = await page.render(
            fullWidth: pixelWidth.toDouble(),
            fullHeight: pixelHeight.toDouble(),
            backgroundColor: 0xffffffff,
          );
        } catch (_) {
          rendered = null;
        }
        if (rendered == null) {
          throw StudyImportChunkException(
            '第 ${i + 1} 页渲染失败。可以尝试换一个 PDF，或把该页截图后作为图片导入。',
          );
        }
        try {
          final pixels = rendered.pixels;
          final rgba = img.Image.fromBytes(
            width: rendered.width,
            height: rendered.height,
            bytes: pixels.buffer,
            bytesOffset: pixels.offsetInBytes,
            numChannels: 4,
            order: img.ChannelOrder.bgra,
          );
          images.add(img.encodeJpg(rgba, quality: jpegQuality));
        } finally {
          rendered.dispose();
        }
      }
      return _PdfRenderResult(images: images, warnings: warnings);
    } finally {
      await document.dispose();
    }
  }

  Future<StudyImportChunkSet> _chunkDocx(
    PickedStudyFile file,
    void Function(int done, int total, String label)? onExtractProgress,
  ) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(file.bytes);
    } catch (_) {
      throw const StudyImportChunkException(
        '无法读取这个 .docx 文件（它可能已损坏，或并不是 Word 文档）。',
      );
    }
    ArchiveFile? documentEntry;
    for (final entry in archive.files) {
      if (entry.isFile && entry.name == 'word/document.xml') {
        documentEntry = entry;
        break;
      }
    }
    if (documentEntry == null) {
      throw const StudyImportChunkException(
        '这个 .docx 里找不到正文（word/document.xml），可能不是有效的 Word 文档。',
      );
    }
    final xml = utf8.decode(
      documentEntry.readBytes() ?? const <int>[],
      allowMalformed: true,
    );
    final hasVisualContent = docxContainsVisualContent(xml, archive);
    if (hasVisualContent) {
      try {
        onExtractProgress?.call(0, 1, '正在将 Word 转为页面');
        final converter = convertDocxToPdf ?? convertStudyDocxToPdf;
        final converted = await converter(file.bytes);
        if (converted != null && converted.isNotEmpty) {
          final convertedFile = PickedStudyFile(
            name: file.name,
            bytes: converted,
          );
          final List<Uint8List> pageImages;
          final warnings = <String>[];
          final override = renderPdfPages;
          if (override != null) {
            pageImages = await override(convertedFile, maxPdfPages);
          } else {
            final rendered = await _renderPdfPages(
              convertedFile,
              onExtractProgress,
            );
            pageImages = rendered.images;
            warnings.addAll(rendered.warnings);
          }
          final chunks = <StudyImportChunk>[
            for (var i = 0; i < pageImages.length; i++)
              StudyImportChunk(
                label: '第 ${i + 1} 页',
                imageBytes: pageImages[i],
                imageMime: 'image/jpeg',
              ),
          ];
          if (chunks.isNotEmpty) {
            return StudyImportChunkSet(
              kind: StudyImportSourceKind.docx,
              chunks: chunks,
              warnings: warnings,
            );
          }
        }
      } catch (_) {
        // Fall through to text extraction with an explicit warning below.
      }
    }
    final text = extractDocxPlainText(xml);
    if (text.trim().isEmpty) {
      throw StudyImportChunkException(
        hasVisualContent
            ? '这个 Word 文档里没有可读取的文字；当前环境无法把页面转为图片。'
                  '请先用 WPS/Word 将该文档导出为 PDF，再重新导入。'
            : '这个 Word 文档里没有可读取的文字。如果是截图拼成的文档，请把页面截图后选择图片导入。',
      );
    }
    final set = _chunkText(text);
    return StudyImportChunkSet(
      kind: StudyImportSourceKind.docx,
      chunks: set.chunks,
      warnings: [
        if (hasVisualContent)
          '检测到 Word 文档包含图片或公式，但当前环境无法把页面转为图片，本次仅导入文字，配图或公式可能缺失。'
              '请先用 WPS/Word 将该文档导出为 PDF，再重新导入。',
      ],
    );
  }

  StudyImportChunkSet _chunkText(String rawText) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final paragraphs = normalized
        .split(RegExp(r'\n+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (paragraphs.isEmpty) {
      throw const StudyImportChunkException('文件里没有可读取的文字。');
    }
    final chunks = <StudyImportChunk>[];
    final buffer = StringBuffer();
    var length = 0;

    void flush() {
      final content = buffer.toString().trim();
      buffer.clear();
      length = 0;
      if (content.isEmpty) return;
      chunks.add(
        StudyImportChunk(label: '第 ${chunks.length + 1} 段', text: content),
      );
    }

    for (final paragraph in paragraphs) {
      if (paragraph.length > maxTextChunkCharacters) {
        flush();
        for (
          var start = 0;
          start < paragraph.length;
          start += maxTextChunkCharacters
        ) {
          final end = math.min(
            start + maxTextChunkCharacters,
            paragraph.length,
          );
          chunks.add(
            StudyImportChunk(
              label: '第 ${chunks.length + 1} 段',
              text: paragraph.substring(start, end),
            ),
          );
        }
        continue;
      }
      if (length > 0 && length + paragraph.length > maxTextChunkCharacters) {
        flush();
      }
      buffer.writeln(paragraph);
      length += paragraph.length + 1;
    }
    flush();
    return StudyImportChunkSet(
      kind: StudyImportSourceKind.plainText,
      chunks: chunks,
    );
  }

  StudyImportChunkSet _chunkImage(PickedStudyFile file) {
    final lower = file.name.toLowerCase();
    final dot = lower.lastIndexOf('.');
    final ext = dot < 0 ? '' : lower.substring(dot + 1);
    final fallbackMime = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'bmp' => 'image/bmp',
      _ => 'image/jpeg',
    };
    final decoded = _tryDecodeImage(file.bytes);
    if (decoded == null) {
      // Let the model's provider decide whether it accepts this encoding.
      return StudyImportChunkSet(
        kind: StudyImportSourceKind.image,
        chunks: [
          StudyImportChunk(
            label: '图片',
            imageBytes: file.bytes,
            imageMime: fallbackMime,
          ),
        ],
      );
    }
    img.Image output = decoded;
    final longSide = math.max(decoded.width, decoded.height);
    if (longSide > maxImageEdgePixels) {
      final scale = maxImageEdgePixels / longSide;
      output = img.copyResize(
        decoded,
        width: math.max(1, (decoded.width * scale).round()),
        height: math.max(1, (decoded.height * scale).round()),
        interpolation: img.Interpolation.average,
      );
    }
    final jpeg = img.encodeJpg(output, quality: jpegQuality);
    return StudyImportChunkSet(
      kind: StudyImportSourceKind.image,
      chunks: [
        StudyImportChunk(
          label: '图片',
          imageBytes: jpeg,
          imageMime: 'image/jpeg',
        ),
      ],
    );
  }

  img.Image? _tryDecodeImage(Uint8List bytes) {
    try {
      return img.decodeImage(bytes);
    } catch (_) {
      return null;
    }
  }

  String _decodeText(PickedStudyFile file) {
    final bytes = file.bytes;
    var offset = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      offset = 3;
    } else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      // UTF-16 little endian (common for Windows "Unicode" text files).
      return _decodeUtf16(bytes, littleEndian: true);
    } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes, littleEndian: false);
    }
    try {
      return utf8.decode(bytes.sublist(offset));
    } on FormatException {
      // Fall back to a lenient decode so stray invalid bytes do not block
      // an otherwise readable text file.
      return utf8.decode(bytes.sublist(offset), allowMalformed: true);
    }
  }

  String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
    final codes = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      final unit = littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1];
      codes.add(unit);
    }
    return String.fromCharCodes(codes);
  }
}

class _PdfRenderResult {
  const _PdfRenderResult({required this.images, required this.warnings});

  final List<Uint8List> images;
  final List<String> warnings;
}

/// Whether a `.docx` contains figures, embedded objects or equations that the
/// plain-text extractor cannot preserve. Such documents should be rendered to
/// page images before being sent to the vision model.
bool docxContainsVisualContent(String documentXml, Archive archive) {
  if (RegExp(r'<w:(?:drawing|object|pict)(?:\s|>|/)').hasMatch(documentXml)) {
    return true;
  }
  if (RegExp(r'<m:oMath(?:\s|>|/)').hasMatch(documentXml)) return true;
  for (final entry in archive.files) {
    if (entry.isFile &&
        entry.name.startsWith('word/media/') &&
        entry.name.length > 'word/media/'.length) {
      return true;
    }
  }
  return false;
}

/// Extracts readable paragraph text from a `word/document.xml` payload
/// without a full XML parser. Runs of `<w:t>` inside each paragraph are
/// concatenated; tabs and line breaks are preserved; tables keep one line per
/// cell paragraph.
String extractDocxPlainText(String documentXml) {
  final buffer = StringBuffer();
  final paragraphPattern = RegExp(r'<w:p(?:\s[^>]*)?>([\s\S]*?)</w:p>');
  final tokenPattern = RegExp(
    r'<w:t(?:\s[^>]*)?>([\s\S]*?)</w:t>|<w:tab\s*/>|<w:br\s*/>',
  );
  for (final paragraph in paragraphPattern.allMatches(documentXml)) {
    final inner = paragraph.group(1) ?? '';
    final text = StringBuffer();
    for (final token in tokenPattern.allMatches(inner)) {
      final whole = token.group(0) ?? '';
      if (whole.startsWith('<w:tab')) {
        text.write('\t');
      } else if (whole.startsWith('<w:br')) {
        text.write('\n');
      } else {
        text.write(_decodeXmlEntities(token.group(1) ?? ''));
      }
    }
    final line = text.toString().trimRight();
    if (line.trim().isNotEmpty) buffer.writeln(line);
  }
  return buffer.toString();
}

String _decodeXmlEntities(String value) {
  if (!value.contains('&')) return value;
  return value.replaceAllMapped(
    RegExp(r'&(#x[0-9a-fA-F]+|#\d+|lt|gt|amp|quot|apos);'),
    (match) {
      final entity = match.group(1)!;
      switch (entity) {
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'amp':
          return '&';
        case 'quot':
          return '"';
        case 'apos':
          return "'";
      }
      if (entity.startsWith('#x')) {
        final code = int.tryParse(entity.substring(2), radix: 16);
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      if (entity.startsWith('#')) {
        final code = int.tryParse(entity.substring(1));
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      return match.group(0)!;
    },
  );
}
