import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/study/notes/study_formula_renderer.dart';
import 'package:saber/study/notes/study_note_builder.dart';
import 'package:saber/study/notes/study_note_generator.dart';

final Uint8List testTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class TestFormulaRenderer extends StudyFormulaRenderer {
  final List<StudyFormulaRequest> requests = [];
  Set<String> failLatex = {};

  @override
  Future<Map<String, StudyRenderedFormula?>> renderAll(
    BuildContext context,
    List<StudyFormulaRequest> requests,
  ) async {
    this.requests.addAll(requests);
    return {
      for (final request in requests)
        request.id: failLatex.contains(request.latex)
            ? null
            : StudyRenderedFormula(
                pngBytes: testTinyPng,
                width: 16,
                height: 16,
              ),
    };
  }
}

class TestTempNoteWriter extends StudyNoteWriter {
  TestTempNoteWriter(this.dir);

  final Directory dir;
  int _counter = 0;
  String? lastTitle;
  String? lastBasePath;
  bool deleted = false;

  @override
  Future<String> allocatePath(String title) async {
    lastTitle = title;
    return '/note_${++_counter}';
  }

  @override
  Future<void> writeNote({
    required String basePath,
    required List<EditorPage> pages,
  }) async {
    lastBasePath = basePath;
    final info = EditorCoreInfo.createEmpty(filePath: basePath);
    try {
      info.pages.addAll(pages);
      info.pages.add(createBlankStudyNotePage());
      info.initialPageIndex = 0;
      final (bson, assets) = info.saveToBinary(currentPageIndex: 0);
      if (assets.isNotEmpty) throw StateError('unexpected canvas assets');
      await File('${dir.path}$basePath.sbn2').writeAsBytes(bson, flush: true);
    } finally {
      info.dispose();
    }
  }

  @override
  Future<void> deleteNote(String basePath) async {
    deleted = true;
    final file = File('${dir.path}$basePath.sbn2');
    if (file.existsSync()) await file.delete();
  }
}

class TestMemoryNoteWriter extends StudyNoteWriter {
  int _counter = 0;
  final Map<String, List<EditorPage>> written = {};
  String? lastTitle;

  @override
  Future<String> allocatePath(String title) async {
    lastTitle = title;
    return '/memory_${++_counter}';
  }

  @override
  Future<void> writeNote({
    required String basePath,
    required List<EditorPage> pages,
  }) async {
    written[basePath] = pages;
  }

  @override
  Future<void> deleteNote(String basePath) async {
    written.remove(basePath);
  }
}
