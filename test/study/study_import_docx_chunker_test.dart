import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_chunker.dart';

Uint8List _buildDocx(String bodyXml, {bool withMedia = false}) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'word/document.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
            '<w:body>$bodyXml</w:body></w:document>',
      ),
    );
  if (withMedia) {
    archive.addFile(
      ArchiveFile.bytes('word/media/image1.png', const [1, 2, 3]),
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('StudyImportChunker DOCX visuals', () {
    test(
      'converts a DOCX with embedded figures into page-image chunks',
      () async {
        var conversions = 0;
        final chunker = StudyImportChunker(
          convertDocxToPdf: (bytes) async {
            conversions++;
            expect(bytes, isNotEmpty);
            return Uint8List.fromList(const [1, 2, 3]);
          },
          renderPdfPages: (file, maxPages) async => [
            Uint8List.fromList(const [1, 2]),
            Uint8List.fromList(const [3, 4]),
          ],
        );
        final file = PickedStudyFile(
          name: 'paper.docx',
          bytes: _buildDocx(
            '<w:p><w:r><w:t>1．如图，求角度。</w:t></w:r>'
            '<w:r><w:drawing/></w:r></w:p>',
            withMedia: true,
          ),
        );

        final result = await chunker.chunk(file: file);

        expect(conversions, 1);
        expect(result.kind, StudyImportSourceKind.docx);
        expect(result.chunks, hasLength(2));
        expect(result.chunks.every((chunk) => chunk.isImage), isTrue);
        expect(result.chunks[0].label, '第 1 页');
        expect(result.chunks[1].label, '第 2 页');
        expect(result.warnings, isEmpty);
      },
    );

    test('detects equations and embedded objects as visual content', () async {
      var conversions = 0;
      final chunker = StudyImportChunker(
        convertDocxToPdf: (bytes) async {
          conversions++;
          return null;
        },
      );
      final file = PickedStudyFile(
        name: 'equations.docx',
        bytes: _buildDocx(
          '<w:p><w:r><w:t>已知 ∠AOB =</w:t></w:r>'
          '<m:oMath/></w:p>',
        ),
      );

      final result = await chunker.chunk(file: file);

      expect(conversions, 1);
      expect(result.chunks.single.isImage, isFalse);
      expect(result.chunks.single.text, contains('已知'));
      expect(result.warnings.single, contains('导出为 PDF'));
    });

    test('falls back to text with an explicit warning when conversion is unavailable', () async {
      final chunker = StudyImportChunker(
        convertDocxToPdf: (bytes) async => null,
      );
      final file = PickedStudyFile(
        name: 'paper.docx',
        bytes: _buildDocx(
          '<w:p><w:r><w:t>1．如图，求角度。</w:t></w:r>'
          '<w:r><w:object/></w:r></w:p>',
        ),
      );

      final result = await chunker.chunk(file: file);

      expect(result.chunks.single.isImage, isFalse);
      expect(result.chunks.single.text, contains('求角度'));
      expect(result.warnings.single, contains('仅导入文字'));
      expect(result.warnings.single, contains('导出为 PDF'));
    });

    test('falls back to text when the converter throws', () async {
      final chunker = StudyImportChunker(
        convertDocxToPdf: (bytes) async => throw StateError('no office'),
      );
      final file = PickedStudyFile(
        name: 'paper.docx',
        bytes: _buildDocx(
          '<w:p><w:r><w:t>1．如图，求角度。</w:t></w:r>'
          '<w:r><w:drawing/></w:r></w:p>',
        ),
      );

      final result = await chunker.chunk(file: file);

      expect(result.chunks.single.isImage, isFalse);
      expect(result.chunks.single.text, contains('求角度'));
      expect(result.warnings.single, contains('仅导入文字'));
    });

    test(
      'keeps pure-text DOCX on the text path without invoking a converter',
      () async {
        var conversions = 0;
        final chunker = StudyImportChunker(
          convertDocxToPdf: (bytes) async {
            conversions++;
            throw StateError('converter should not be called for plain text');
          },
        );
        final file = PickedStudyFile(
          name: 'plain.docx',
          bytes: _buildDocx('<w:p><w:r><w:t>1．计算：1+1=____。</w:t></w:r></w:p>'),
        );

        final result = await chunker.chunk(file: file);

        expect(conversions, 0);
        expect(result.chunks.single.isImage, isFalse);
        expect(result.chunks.single.text, contains('计算'));
        expect(result.warnings, isEmpty);
      },
    );

    test(
      'reports PDF guidance when a visual-only DOCX has no readable text',
      () async {
        final chunker = StudyImportChunker(
          convertDocxToPdf: (bytes) async => null,
        );
        final file = PickedStudyFile(
          name: 'scan.docx',
          bytes: _buildDocx(
            '<w:p><w:r><w:drawing/></w:r></w:p>',
            withMedia: true,
          ),
        );

        await expectLater(
          chunker.chunk(file: file),
          throwsA(
            isA<StudyImportChunkException>().having(
              (error) => error.message,
              'message',
              contains('导出为 PDF'),
            ),
          ),
        );
      },
    );
  });

  test('docxContainsVisualContent recognizes media entries', () {
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('word/media/image1.png', const [1, 2, 3]));
    expect(docxContainsVisualContent('<w:document/>', archive), isTrue);
    expect(docxContainsVisualContent('<w:document/>', Archive()), isFalse);
  });
}
