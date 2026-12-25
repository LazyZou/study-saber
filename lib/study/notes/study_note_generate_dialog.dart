import 'package:material_ui/material_ui.dart';

class StudyNoteGenerateOptions {
  const StudyNoteGenerateOptions({
    required this.title,
    required this.includeAnswers,
  });

  final String title;
  final bool includeAnswers;
}

/// Asks for a note title and whether questions should include their original
/// answer/explanation. Knowledge points always include title, summary, body.
Future<StudyNoteGenerateOptions?> showStudyNoteGenerateDialog(
  BuildContext context, {
  required int itemCount,
  required bool hasQuestions,
  String initialTitle = '',
}) {
  return showDialog<StudyNoteGenerateOptions>(
    context: context,
    builder: (dialogContext) => _StudyNoteGenerateDialog(
      itemCount: itemCount,
      hasQuestions: hasQuestions,
      initialTitle: initialTitle,
    ),
  );
}

class _StudyNoteGenerateDialog extends StatefulWidget {
  const _StudyNoteGenerateDialog({
    required this.itemCount,
    required this.hasQuestions,
    required this.initialTitle,
  });

  final int itemCount;
  final bool hasQuestions;
  final String initialTitle;

  @override
  State<_StudyNoteGenerateDialog> createState() =>
      _StudyNoteGenerateDialogState();
}

class _StudyNoteGenerateDialogState extends State<_StudyNoteGenerateDialog> {
  late final TextEditingController _titleController;
  bool _includeAnswers = true;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('生成学习笔记'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '已选择 ${widget.itemCount} 项。将生成一份标准 Saber 笔记并打开编辑，'
                '保存到笔记根目录；公式会转为图片，其余文字可编辑。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('study-note-generate-title'),
                controller: _titleController,
                maxLength: 72,
                decoration: const InputDecoration(
                  labelText: '笔记标题（可选）',
                  hintText: '留空则自动命名为“学习笔记”',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
              ),
              if (widget.hasQuestions) ...[
                const SizedBox(height: 4),
                CheckboxListTile(
                  key: const ValueKey('study-note-generate-include-answers'),
                  value: _includeAnswers,
                  onChanged: (value) =>
                      setState(() => _includeAnswers = value ?? true),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('题目包含答案与原解析（有则写）'),
                  subtitle: const Text(
                    '不写入 AI 生成的答案/解析；之后仍可在笔记中修改。',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('study-note-generate-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('study-note-generate-confirm'),
          onPressed: () => Navigator.of(context).pop(
            StudyNoteGenerateOptions(
              title: _titleController.text.trim(),
              includeAnswers: _includeAnswers,
            ),
          ),
          child: const Text('生成笔记'),
        ),
      ],
    );
  }
}
