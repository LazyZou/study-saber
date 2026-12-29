import 'package:material_ui/material_ui.dart';
import 'package:study_core/study_core.dart';

/// Text controllers backing the inline title/grade/subject editor of one
/// knowledge point in the import preview.
class KnowledgeImportPointEditController {
  KnowledgeImportPointEditController(KnowledgePoint point)
    : title = TextEditingController(text: point.title),
      grade = TextEditingController(text: point.grade),
      subject = TextEditingController(text: point.subject);

  final TextEditingController title;
  final TextEditingController grade;
  final TextEditingController subject;

  void dispose() {
    title.dispose();
    grade.dispose();
    subject.dispose();
  }
}

/// Result of applying inline edits to a parsed knowledge-base document.
class KnowledgeImportEditOutcome {
  const KnowledgeImportEditOutcome.success(KnowledgeBaseDocument this.document)
    : error = null;

  const KnowledgeImportEditOutcome.failure(String this.error) : document = null;

  final KnowledgeBaseDocument? document;
  final String? error;
}

/// Pure logic that applies the preview's inline edits to a document.
///
/// Unchanged points are reused as-is; modified points are rebuilt as a copy
/// with the edited title/grade/subject. Returns a failure when any of the
/// three required fields is blank.
class KnowledgeImportEdits {
  const KnowledgeImportEdits._();

  static KnowledgeImportEditOutcome build({
    required KnowledgeBaseDocument document,
    required List<KnowledgeImportPointEditController> editors,
  }) {
    final points = <KnowledgePoint>[];
    for (var i = 0; i < document.knowledgePoints.length; i++) {
      final point = document.knowledgePoints[i];
      final editor = editors[i];
      final title = editor.title.text.trim();
      final grade = editor.grade.text.trim();
      final subject = editor.subject.text.trim();
      if (title.isEmpty || grade.isEmpty || subject.isEmpty) {
        return KnowledgeImportEditOutcome.failure(
          '第 ${i + 1} 个知识点的标题、年级和学科都不能为空。',
        );
      }
      if (title == point.title &&
          grade == point.grade &&
          subject == point.subject) {
        points.add(point);
        continue;
      }
      points.add(
        KnowledgePoint(
          id: point.id,
          grade: grade,
          subject: subject,
          textbookVersion: point.textbookVersion,
          volume: point.volume,
          chapterPath: point.chapterPath,
          title: title,
          summary: point.summary,
          content: point.content,
          keywords: point.keywords,
          difficulty: point.difficulty,
          prerequisiteIds: point.prerequisiteIds,
          relatedIds: point.relatedIds,
          assetIds: point.assetIds,
          source: point.source,
        ),
      );
    }
    return KnowledgeImportEditOutcome.success(
      KnowledgeBaseDocument(knowledgePoints: points, assets: document.assets),
    );
  }
}

/// Inline card editing title, grade and subject of one knowledge point.
class KnowledgePointEditorCard extends StatelessWidget {
  const KnowledgePointEditorCard({
    super.key,
    required this.index,
    required this.point,
    required this.controller,
    required this.onChanged,
  });

  final int index;
  final KnowledgePoint point;
  final KnowledgeImportPointEditController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chapter = point.chapterPath.join(' / ');
    return Container(
      key: ValueKey('study-import-edit-card-$index'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chapter.isEmpty
                ? '知识点 ${index + 1}'
                : '知识点 ${index + 1} · $chapter',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: ValueKey('study-import-edit-title-$index'),
            controller: controller.title,
            onChanged: (_) => onChanged(),
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '标题',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: ValueKey('study-import-edit-grade-$index'),
                  controller: controller.grade,
                  onChanged: (_) => onChanged(),
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '年级',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: ValueKey('study-import-edit-subject-$index'),
                  controller: controller.subject,
                  onChanged: (_) => onChanged(),
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: '学科',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}