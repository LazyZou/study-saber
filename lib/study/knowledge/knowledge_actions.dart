import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/knowledge/knowledge_import_preview_page.dart';
import 'package:study_core/study_core.dart';

String importResultMessage(StudyImportResult result) {
  final counts = result.preview.counts;
  if (result.preview.type == StudyDocumentType.knowledgeBase) {
    return '已导入知识库：新增 ${counts.newKnowledgePoints} 个知识点，'
        '更新 ${counts.updatedKnowledgePoints} 个，未变更 ${result.unchanged} 个。';
  }
  if (result.preview.type == StudyDocumentType.questionBank) {
    return '已导入题库：新增 ${counts.newQuestions} 道题目、'
        '${counts.newPapers} 套试卷，更新 ${counts.updatedQuestions} 道题目，'
        '未变更 ${result.unchanged} 条记录。';
  }
  return '已导入：新增 ${result.inserted} 条，更新 ${result.updated} 条。';
}

String exportFileName(StudyDocumentType type, DateTime now) {
  String two(int value) => value.toString().padLeft(2, '0');
  final prefix = type == StudyDocumentType.knowledgeBase
      ? 'saber-knowledge-base'
      : 'saber-question-bank';
  return '$prefix-${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}.json';
}

String _friendlyError(Object error) {
  var message = error.toString();
  if (message.startsWith('Exception: ')) {
    message = message.substring('Exception: '.length);
  }
  return message;
}

void _showErrorDialog(
  BuildContext context, {
  required String title,
  required String message,
}) {
  unawaited(
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    ),
  );
}

/// Picks a study JSON file, prepares a read-only preview, then opens the
/// shared knowledge-base/question-bank import preview page.
///
/// Returns the applied result, or null when the user cancels or the file
/// cannot be read. A failed validation still opens the preview page so the
/// complete error list with JSON paths is visible.
Future<StudyImportResult?> startStudyImport(
  BuildContext context, {
  required StudyDataLayer dataLayer,
  required StudyFileService files,
}) async {
  PickedStudyFile? file;
  try {
    file = await files.pickStudyJson();
  } on StudyFileTooLargeException catch (error) {
    if (context.mounted) {
      _showErrorDialog(context, title: '文件过大', message: _friendlyError(error));
    }
    return null;
  } catch (error) {
    if (context.mounted) {
      _showErrorDialog(
        context,
        title: '无法读取文件',
        message: _friendlyError(error),
      );
    }
    return null;
  }
  if (file == null) return null;

  StudyImportPlan plan;
  try {
    plan = await dataLayer.formats.prepare(file.bytes, sourceName: file.name);
  } catch (error) {
    if (context.mounted) {
      _showErrorDialog(
        context,
        title: '无法解析文件',
        message: _friendlyError(error),
      );
    }
    return null;
  }
  if (!context.mounted) return null;

  // A previous import/export SnackBar sits above the new route's bottom
  // action bar and can intercept confirm-button taps. Dismiss it before
  // showing the preview so the preview owns the feedback area.
  ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  return Navigator.of(context).push<StudyImportResult>(
    MaterialPageRoute<StudyImportResult>(
      builder: (_) =>
          KnowledgeImportPreviewPage(dataLayer: dataLayer, plan: plan),
    ),
  );
}

/// Exports the selected study document and hands the bytes to the platform
/// save dialog. Success, cancellation and failure are shown via SnackBars.
Future<void> exportStudyDocument(
  BuildContext context, {
  required StudyDataLayer dataLayer,
  required StudyFileService files,
  required StudyDocumentType type,
  ValueChanged<bool>? onBusyChanged,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final label = type == StudyDocumentType.knowledgeBase ? '知识库' : '题库';
  onBusyChanged?.call(true);
  try {
    final bytes = type == StudyDocumentType.knowledgeBase
        ? await dataLayer.formats.exportKnowledgeBaseBytes()
        : await dataLayer.formats.exportQuestionBankBytes();
    final outcome = await files.saveStudyJson(
      fileName: exportFileName(type, DateTime.now()),
      bytes: bytes,
    );
    if (!context.mounted) return;
    final location = outcome.location;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            outcome.saved
                ? (location == null || location.isEmpty
                      ? '$label JSON 已导出。'
                      : '$label JSON 已导出：$location')
                : '已取消导出。',
          ),
        ),
      );
  } on StudyExportException catch (error) {
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('导出失败：${error.message}')));
  } catch (error) {
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('导出失败：${_friendlyError(error)}')));
  } finally {
    onBusyChanged?.call(false);
  }
}
