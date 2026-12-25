import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';

/// Read-only Markdown + LaTeX view used by the study library.
///
/// Knowledge-point content follows the format documented in
/// `docs/study/formats/README.md`: regular text is Markdown and formulas use
/// `$...$` (inline) or `$$...$$` (display).
class StudyMarkdownView extends StatelessWidget {
  const StudyMarkdownView({super.key, required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SelectionArea(
      child: GptMarkdown(
        data,
        useDollarSignsForLatex: true,
        isStreaming: false,
        style: theme.textTheme.bodyLarge?.copyWith(height: 1.65),
        textDirection: Directionality.of(context),
      ),
    );
  }
}
