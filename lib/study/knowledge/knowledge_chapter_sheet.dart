import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/knowledge/knowledge_chapter_tree.dart';
import 'package:saber/study/knowledge/knowledge_list_controller.dart';

/// Opens the chapter-tree bottom sheet for browsing knowledge points by
/// chapter. Selecting a node updates the controller and closes the sheet.
Future<void> showKnowledgeChapterSheet(
  BuildContext context, {
  required KnowledgeListController controller,
}) async {
  final sheetHeight = math.min(
    MediaQuery.sizeOf(context).height * 0.72,
    560.0,
  );
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: SizedBox(
          height: sheetHeight,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '按章节浏览',
                        style: Theme.of(sheetContext).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) => KnowledgeChapterTree(
                    chapters: controller.chapters,
                    totalCount: controller.baseCount,
                    uncategorizedCount: controller.uncategorizedCount,
                    selectedPath: controller.selectedChapterPath,
                    onSelected: (path) {
                      controller.setChapterPath(path);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}