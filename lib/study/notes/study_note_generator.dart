import 'package:flutter/widgets.dart' show BuildContext;

import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/study/notes/study_note_builder.dart';
import 'package:study_core/study_core.dart';

class GeneratedStudyNote {
  const GeneratedStudyNote({
    required this.notePath,
    required this.title,
    required this.itemCount,
    required this.pageCount,
    required this.formulaCount,
    required this.failedFormulas,
  });

  final String notePath;
  final String title;
  final int itemCount;
  final int pageCount;
  final int formulaCount;
  final List<String> failedFormulas;
}

/// Persistence seam for generated notes. Production uses Saber's FileManager;
/// tests can inject a temporary-directory implementation with the same
/// standard `.sbn2` serialization.
abstract class StudyNoteWriter {
  const StudyNoteWriter();

  Future<String> allocatePath(String title);

  Future<void> writeNote({
    required String basePath,
    required List<EditorPage> pages,
  });

  Future<void> deleteNote(String basePath);
}

class DefaultStudyNoteWriter extends StudyNoteWriter {
  const DefaultStudyNoteWriter();

  @override
  Future<String> allocatePath(String title) {
    return FileManager.suffixFilePathToMakeItUnique('/$title');
  }

  @override
  Future<void> writeNote({
    required String basePath,
    required List<EditorPage> pages,
  }) async {
    final coreInfo = EditorCoreInfo.createEmpty(filePath: basePath);
    try {
      coreInfo.pages.addAll(pages);
      coreInfo.pages.add(createBlankStudyNotePage());
      coreInfo.initialPageIndex = 0;
      final (bson, assets) = coreInfo.saveToBinary(currentPageIndex: 0);
      if (assets.isNotEmpty) {
        throw StateError('生成的笔记不应包含额外画布附件。');
      }
      await FileManager.writeFile(
        basePath + Editor.extension,
        bson,
        awaitWrite: true,
      );
    } finally {
      coreInfo.dispose();
    }
  }

  @override
  Future<void> deleteNote(String basePath) async {
    try {
      await FileManager.deleteFile(
        basePath + Editor.extension,
        alsoUpload: false,
      );
    } catch (_) {
      // Best effort cleanup; the original error is reported by the caller.
    }
  }
}

class StudyNoteGenerator {
  const StudyNoteGenerator({
    this.pageBuilder = const StudyNotePageBuilder(),
    this.writer = const DefaultStudyNoteWriter(),
  });

  final StudyNotePageBuilder pageBuilder;
  final StudyNoteWriter writer;

  Future<StudyNoteBuildOutput> buildPagesForReferences({
    required BuildContext context,
    required StudyRepository repository,
    required List<StudyNoteReference> items,
    required bool includeAnswers,
  }) async {
    final ordered = _dedupe(items);
    if (ordered.isEmpty) {
      throw StateError('请先选择至少一个知识点或题目。');
    }
    final points = await repository.getAllKnowledgePoints();
    final questions = await _loadAllQuestions(repository);
    final papers = await repository.getAllPapers();
    final itemMarkdown = StudyNoteMarkdownBuilder.buildItems(
      items: ordered,
      knowledgePoints: points,
      questions: questions,
      papers: papers,
      includeAnswers: includeAnswers,
    );
    if (itemMarkdown.isEmpty) {
      throw StateError('选中的内容已不存在，无法生成笔记。');
    }
    return pageBuilder.buildPages(context, items: itemMarkdown);
  }

  Future<GeneratedStudyNote> generateNote({
    required BuildContext context,
    required StudyRepository repository,
    required List<StudyNoteReference> items,
    String? title,
    required bool includeAnswers,
  }) async {
    final ordered = _dedupe(items);
    if (ordered.isEmpty) {
      throw StateError('请先选择至少一个知识点或题目。');
    }
    var cleanTitle = StudyNoteMarkdownBuilder.sanitizeTitle(title);
    cleanTitle = cleanTitle.replaceFirst(
      RegExp(r'\.(sbn2?|sbn)$', caseSensitive: false),
      '',
    );
    cleanTitle = StudyNoteMarkdownBuilder.sanitizeTitle(cleanTitle);
    final build = await buildPagesForReferences(
      context: context,
      repository: repository,
      items: ordered,
      includeAnswers: includeAnswers,
    );
    final pendingPages = build.pages;
    final basePath = await writer.allocatePath(cleanTitle);
    await writer.writeNote(basePath: basePath, pages: pendingPages);
    try {
      await repository.addNoteLinks(basePath, ordered);
    } catch (_) {
      await writer.deleteNote(basePath);
      rethrow;
    }
    return GeneratedStudyNote(
      notePath: basePath,
      title: cleanTitle,
      itemCount: ordered.length,
      pageCount: pendingPages.length + 1,
      formulaCount: build.formulaCount,
      failedFormulas: build.failedFormulas,
    );
  }

  List<StudyNoteReference> _dedupe(List<StudyNoteReference> items) {
    final seen = <String>{};
    final result = <StudyNoteReference>[];
    for (final item in items) {
      final key = '${item.itemType.wireName}:${item.itemId}';
      if (seen.add(key)) result.add(item);
    }
    return result;
  }

  Future<List<Question>> _loadAllQuestions(StudyRepository repository) async {
    const pageSize = 500;
    final result = <Question>[];
    for (var offset = 0; ; offset += pageSize) {
      final page = await repository.listQuestions(
        limit: pageSize,
        offset: offset,
      );
      result.addAll(page);
      if (page.length < pageSize) break;
    }
    return result;
  }
}
