import 'package:material_ui/material_ui.dart';

/// Confirms a local hard delete. Returns true only when the user explicitly
/// taps the destructive button.
Future<bool> showStudyDeleteConfirmDialog(
  BuildContext context, {
  required String itemLabel,
  required int count,
  String? itemTitle,
}) async {
  final title = count == 1 ? '删除$itemLabel？' : '删除 $count 个$itemLabel？';
  final target = count == 1 && itemTitle != null && itemTitle.trim().isNotEmpty
      ? '“${itemTitle.trim()}”'
      : '选中的 $count 个$itemLabel';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Text(
          '确定要删除$target吗？\n\n'
          '将从本机学习库彻底删除，并清理相关题目/知识点关联、相关 AI 生成记录（题目）'
          '和笔记关联记录；已有笔记正文不会修改。重新导入原 JSON 可重新生成条目，'
          '但重点标记需重新设置。',
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('study-delete-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('study-delete-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
