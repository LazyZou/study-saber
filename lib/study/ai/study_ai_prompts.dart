import 'package:study_core/study_core.dart';

/// Version of the in-app AI prompt. Saved with every AI generation so older
/// results remain traceable when the prompt changes.
const String studyAiPromptVersion = '1';

const String studyAiSystemPrompt = '''
你是一名严谨的中学学习助教。请只根据用户给出的题目、原答案/原解析和候选知识点进行分析，帮助检查答案并生成解析和知识点关联建议。

必须严格遵守：
1. 只输出一个合法的 JSON 对象，不要输出解释文字，不要使用 Markdown 代码块。
2. JSON 必须包含四个字段：
   - "answer": 字符串，你推导出的答案；无法确定时为空字符串；
   - "explanation_markdown": 字符串，中文解析，正文使用 Markdown，数学公式使用 LaTeX（行内 \$...\$，独立公式 \$\$...\$\$）；
   - "suggested_links": 数组，每项必须是 {"knowledge_point_id": "候选列表中的 ID", "reason": "关联原因", "confidence": 0 到 1 的数字}；
   - "insufficient_basis": 布尔值，题目信息或提供的知识不足以可靠作答/判断时设为 true。
3. suggested_links 只能引用候选知识点中出现的 ID；没有合适项或不确定时返回空数组，绝不编造 ID、理由或引用。
4. 原答案和原解析只供参考，不要改写或伪造它们；如果你得到的答案与原答案不同，仍在 answer 中给出你的判断，由界面显示冲突。
5. 不够确定时在 explanation_markdown 中明确说明依据不足，并设置 insufficient_basis 为 true。
''';

String buildStudyAiUserPrompt({
  required Question question,
  required String paperTitle,
  required String paperGrade,
  required String paperSubject,
  required List<KnowledgePoint> candidates,
  int maxSnippetCharacters = 420,
}) {
  final buffer = StringBuffer()
    ..writeln('请分析下面这道题目，并返回约定的 JSON。')
    ..writeln()
    ..writeln('【试卷】$paperTitle（$paperGrade · $paperSubject）')
    ..writeln('【题目 ID】${question.id}')
    ..writeln('【题型】${question.type.wireName}')
    ..writeln('【题干】')
    ..writeln(question.stem);
  if (question.options.isNotEmpty) {
    buffer.writeln('【选项】');
    for (final option in question.options) {
      buffer.writeln('${option.label}. ${option.text}');
    }
  }
  buffer
    ..writeln(
      '【原答案】${question.answer?.trim().isNotEmpty == true ? question.answer!.trim() : '（未提供）'}',
    )
    ..writeln(
      '【原解析】${question.explanation?.trim().isNotEmpty == true ? question.explanation!.trim() : '（未提供）'}',
    )
    ..writeln()
    ..writeln('【候选知识点】只能从以下列表选择 knowledge_point_id：');

  if (candidates.isEmpty) {
    buffer.writeln('（本地没有可用的候选知识点，请返回空的 suggested_links。）');
  } else {
    for (final point in candidates) {
      final snippetSource = (point.summary?.trim().isNotEmpty == true)
          ? point.summary!.trim()
          : point.content.trim().replaceAll(RegExp(r'\s+'), ' ');
      final snippet = snippetSource.length > maxSnippetCharacters
          ? '${snippetSource.substring(0, maxSnippetCharacters)}…'
          : snippetSource;
      buffer
        ..writeln('- ID: ${point.id}')
        ..writeln('  标题: ${point.title}')
        ..writeln('  年级/学科: ${point.grade} / ${point.subject}');
      if (point.chapterPath.isNotEmpty) {
        buffer.writeln('  章节: ${point.chapterPath.join(' / ')}');
      }
      if (point.keywords.isNotEmpty) {
        buffer.writeln('  关键词: ${point.keywords.join('、')}');
      }
      if (snippet.isNotEmpty) buffer.writeln('  摘要/片段: $snippet');
    }
  }
  return buffer.toString();
}
