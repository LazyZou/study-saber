/// Version of the document-import extraction prompt. Bump it whenever the
/// prompt contract changes in a way that alters model output.
const String studyImportPromptVersion = '2';

/// Known paper metadata and continuation context collected from earlier
/// chunks, reused to keep the assembled paper consistent across requests.
class StudyImportPaperHints {
  const StudyImportPaperHints({
    this.paperTitle = '',
    this.grade = '',
    this.subject = '',
    this.pendingQuestion = '',
  });

  final String paperTitle;
  final String grade;
  final String subject;

  /// Short description of the unfinished question at the end of the previous
  /// chunk, so the model can recognize its continuation.
  final String pendingQuestion;

  bool get isEmpty =>
      paperTitle.isEmpty &&
      grade.isEmpty &&
      subject.isEmpty &&
      pendingQuestion.isEmpty;
}

/// System prompt for one chunk of a document. The model only transcribes and
/// structures questions; identifiers, asset wiring, cross-chunk merging and
/// deduplication are done locally so imports stay stable and schema-valid.
const String studyImportSystemPrompt = r'''
你是一名严谨的教研录入助手。用户会提供一份试卷或学习资料中的一页（图片）或一段（文字），请把其中出现的题目整理成 JSON。

必须严格遵守：
1. 只输出一个 JSON 对象。不要输出解释文字、前后缀、Markdown 代码块标记或注释。
2. 根对象只允许以下五个字段：
   - "paper_title"：字符串，资料/试卷标题，取页面或文字中明确给出的标题；无法判断时输出空字符串。
   - "grade"：字符串，年级，例如 "七年级"、"高一"；无法判断时输出空字符串。
   - "subject"：字符串，学科，例如 "数学"；无法判断时输出空字符串。
   - "questions"：数组，本页或本段中出现的题目，按阅读顺序排列；没有题目时输出 []。
   - "notes"：字符串，可选；页面无法识别、题目被截断等需要人工注意的情况简短说明，没有就省略。
3. 每道题只允许以下字段（除必填外，没有的字段请省略）：
   - "type"：必填，只能是 "single_choice"、"multiple_choice"、"true_false"、"fill_blank"、"short_answer"、"calculation"、"proof"、"application"、"other" 之一。
   - "section"：字符串，大题名称，例如 "一、选择题"；没有就省略。
   - "number"：字符串，资料中印出的题号，例如 "12"、"3"；没有就省略。
   - "stem"：必填，题干，使用 Markdown 与 LaTeX（行内公式 $...$，独立公式 $$...$$）。不得把公式写成纯文本或图片。
   - "options"：仅 single_choice 和 multiple_choice 必须提供，至少两项，每项只能是 {"label": "A", "text": "..."}；其他题型省略。
   - "answer"：字符串，资料中给出的原答案（多选可用 "A,C"）；资料没有就省略，绝不编造。
   - "explanation"：字符串，资料中给出的原解析；没有就省略，绝不编造。
   - "difficulty"：1 到 5 的整数，基于题目难度估计；不确定可省略。
   - "score"：数字，题目标注的分值；没有就省略。
   - "group_stem"：字符串，当多道小题共用一段材料或共同题干、且材料完整出现在本页（段）时，请在每个小题里重复输出同一份完整的共享材料/题干；没有就省略。
   - "continues_previous"：布尔值，当本页（段）的第一道题是上一页（段）未结束题目的续写（题干、选项或小问还没完）时输出 true；否则省略。
   - "truncated"：布尔值，当某道题在本页（段）结束时还没写完（下一页或下一段还有续写）时输出 true；否则省略。
   - "images"：数组，仅在本次提供页面图片时可选。当题干依赖图形、图片、示意图或表格，且无法用文字和 LaTeX 表达时，为每道题输出该字段，最多 3 项，每项只能是 {"bbox": [x0, y0, x1, y1], "caption": "简短说明"}；bbox 是归一化到 0–1000 的整数坐标（页面左上角为 [0,0]，右下角为 [1000,1000]），框住该题对应的图形区域。纯文字题目省略。若本次是纯文字资料，不要输出 "images"。
4. 不要输出 id、paper_id、knowledge_point_ids、asset_ids、personal 等字段，它们由程序生成。
5. 只转录资料中确实存在的内容，不要编造题目、选项、答案或解析。
6. 题干依赖图形时：提供了页面图片的，用 "images" 标出图形位置，并可在题干相应位置写“（图：…）”简短描述；纯文字资料的，在题干末尾用“（图：…）”简短描述。不要输出图片数据。
7. 跨页或跨段：
   - 每个页（段）开头如果接着上一页（段）的题目，请在题干中只写本页（段）读到的这部分内容，并设置 "continues_previous": true、尽量沿用原题号。
   - 本页（段）末尾没写完的题目，请先写出已读到的部分并设置 "truncated": true。
   - 程序会按题号和标记自动把这些片段拼成完整题目，请不要凭猜测补全看不到的内容。
8. 同一道题不要重复输出。
''';

/// Builds the user prompt for one chunk. [chunkLabel] is a human-readable
/// location such as `第 3 页`; [isImage] switches between page-image and
/// plain-text framing.
String buildStudyImportUserPrompt({
  required String fileName,
  required String chunkLabel,
  required int index,
  required int total,
  required bool isImage,
  String? text,
  StudyImportPaperHints? hints,
}) {
  final buffer = StringBuffer()
    ..writeln('请把下面这份资料整理成约定的 JSON。')
    ..writeln()
    ..writeln('【文件】$fileName')
    ..writeln('【位置】$chunkLabel（第 ${index + 1} 份，共 $total 份）');
  if (hints != null && !hints.isEmpty) {
    buffer.writeln('【已知资料信息】');
    if (hints.paperTitle.isNotEmpty) buffer.writeln('- 标题：${hints.paperTitle}');
    if (hints.grade.isNotEmpty) buffer.writeln('- 年级：${hints.grade}');
    if (hints.subject.isNotEmpty) buffer.writeln('- 学科：${hints.subject}');
    if (hints.pendingQuestion.isNotEmpty) {
      buffer
        ..writeln('- 上一份末尾未结束的题目：${hints.pendingQuestion}')
        ..writeln(
          '  如果本份开头的题目是它的续写，请设置 "continues_previous": true 并尽量沿用同一题号。',
        );
    }
  }
  buffer.writeln();
  if (isImage) {
    buffer
      ..writeln('【内容】页面图片见本条消息的图片附件。')
      ..writeln('请识别图片中的全部题目，按阅读顺序输出，只返回约定的 JSON。')
      ..writeln('需要裁剪的图形请用 "images" 的 bbox（0–1000 归一化坐标）标出。');
  } else {
    buffer
      ..writeln('【内容开始】')
      ..writeln(text ?? '')
      ..writeln('【内容结束】')
      ..writeln('本段是纯文字资料，不要输出 "images" 字段。请只返回约定的 JSON。');
  }
  return buffer.toString();
}

/// Builds the follow-up prompt used when a chunk response could not be parsed
/// as the agreed JSON. The original prompt (and its images, when present) is
/// sent again so the model can see the source material while correcting.
String buildStudyImportRepairPrompt({
  required String originalPrompt,
  required String previousOutput,
  required String reason,
}) {
  final trimmed = previousOutput.trim();
  final excerpt = trimmed.length > 6000
      ? '${trimmed.substring(0, 6000)}…'
      : trimmed;
  return '''
$originalPrompt

【上一次的输出】
$excerpt

【上一次输出的问题】
$reason

请重新只输出一个符合约定的完整 JSON 对象，不要包含任何解释文字或 Markdown 代码块。
''';
}
