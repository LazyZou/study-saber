import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_wizard_page.dart';
import 'package:study_core/study_core.dart';

/// Options in the shared import bottom sheet.
enum StudyImportMenuChoice { json, ai }

/// Shared bottom sheet offering JSON import and AI-assisted organization for
/// the given document type. Returns the picked choice, or null on dismissal.
Future<StudyImportMenuChoice?> showStudyImportMenu(
  BuildContext context, {
  required StudyDocumentType type,
}) {
  final isKnowledgeBase = type == StudyDocumentType.knowledgeBase;
  return showModalBottomSheet<StudyImportMenuChoice>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('study-import-json-option'),
            leading: const Icon(Icons.description_outlined),
            title: Text(isKnowledgeBase ? '导入知识库 JSON' : '导入题库 JSON'),
            subtitle: Text(
              isKnowledgeBase
                  ? '选择已经整理好的知识库 JSON 文件'
                  : '选择已经整理好的题库 JSON 文件',
            ),
            onTap: () =>
                Navigator.of(sheetContext).pop(StudyImportMenuChoice.json),
          ),
          ListTile(
            key: const ValueKey('study-import-ai-option'),
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('从 PDF / 文档 / 图片 AI 整理'),
            subtitle: Text(
              isKnowledgeBase
                  ? '上传教材、讲义或笔记，由 AI 整理成知识点后预览导入'
                  : '上传试卷或资料，由 AI 识别成题目后预览导入',
            ),
            onTap: () => Navigator.of(sheetContext).pop(StudyImportMenuChoice.ai),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// Pushes the AI import wizard for [type] and resolves with the preview
/// result, or null when the user cancels or leaves the preview unconfirmed.
Future<StudyImportResult?> runStudyImportWithAi(
  BuildContext context, {
  required StudyDataLayer dataLayer,
  required StudyFileService files,
  required StudyAiDependencies ai,
  required StudyDocumentType type,
}) {
  return Navigator.of(context).push<StudyImportResult>(
    MaterialPageRoute<StudyImportResult>(
      builder: (_) => StudyImportWizardPage(
        dataLayer: dataLayer,
        files: files,
        ai: ai,
        target: type == StudyDocumentType.knowledgeBase
            ? StudyImportAiTarget.knowledgeBase
            : StudyImportAiTarget.questionBank,
      ),
    ),
  );
}