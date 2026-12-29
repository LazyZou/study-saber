/// Version of the knowledge-base import extraction prompt. Bump it whenever
/// the prompt contract changes in a way that alters model output.
const String studyKbImportPromptVersion = '1';

/// Known document metadata and continuation context collected from earlier
/// chunks, reused to keep the assembled knowledge base consistent across
/// requests.
class StudyKbImportHints {
  const StudyKbImportHints({
    this.documentTitle = '',
    this.grade = '',
    this.subject = '',
    this.textbookVersion = '',
    this.volume = '',
    this.pendingPoint = '',
  });

  final String documentTitle;
  final String grade;
  final String subject;
  final String textbookVersion;
  final String volume;

  /// Short description of the unfinished knowledge point at the end of the
  /// previous chunk, so the model can recognize its continuation.
  final String pendingPoint;

  bool get isEmpty =>
      documentTitle.isEmpty &&
      grade.isEmpty &&
      subject.isEmpty &&
      textbookVersion.isEmpty &&
      volume.isEmpty &&
      pendingPoint.isEmpty;
}

/// System prompt for one chunk of a knowledge-base source document. The model
/// only transcribes and structures knowledge points; identifiers, asset
/// wiring, cross-chunk merging and de-duplication are done locally so imports
/// stay stable and schema-valid.
const String studyKbImportSystemPrompt = r'''
你是一名严谨的学科教研助手。用户会提供一份教材、讲义或学习资料中的一页（图片）或一段（文字），请把其中讲解的知识点整理成 JSON。

必须严格遵守：
1. 只输出一个 JSON 对象。不要输出解释文字、前后缀、Markdown 代码块标记或注释。
2. 根对象只允许以下七个字段：
   - "document_title"：字符串，资料标题，取页面或文字中明确给出的标题；无法判断时输出空字符串。
   - "grade"：字符串，年级，例如 "七年级"、"高一"；无法判断时输出空字符串。
   - "subject"：字符串，学科，例如 "数学"；无法判断时输出空字符串。
   - "textbook_version"：字符串，教材版本，例如 "人教版"；无法判断时输出空字符串。
   - "volume"：字符串，册次，例如 "上册"；无法判断时输出空字符串。
   - "knowledge_points"：数组，本页或本段中讲解的知识点，按阅读顺序排列；没有知识点时输出 []。
   - "notes"：字符串，可选；页面无法识别、知识点被截断等需要人工注意的情况简短说明，没有就省略。
3. 每个知识点只允许以下字段（除必填外，没有的字段请省略）：
   - "title"：必填，知识点名称，简短明确，例如 "有理数的加法"；当 "continues_previous" 为 true 时请沿用上一条的标题。
   - "content"：必填，知识点正文，使用 Markdown（可用 ### 小标题、列表、**强调**），数学公式用 LaTeX：行内公式 $...$，独立公式 $$...$$。不得把公式写成纯文本或图片。
   - "chapter_path"：字符串数组，从大到小的章节路径，例如 ["第一章 有理数", "1.3 有理数的加减法"]；资料中看不出章节时省略。
   - "summary"：字符串，一两句话概括该知识点的核心内容；有依据时填写。
   - "keywords"：字符串数组，3 到 8 个关键词，不重复。
   - "difficulty"：1 到 5 的整数，基于知识点难度估计；不确定可省略。
   - "continues_previous"：布尔值，当本页（段）的第一条是上一页（段）未写完知识点的续写（正文还没结束）时输出 true；否则省略。
   - "truncated"：布尔值，当某个知识点在本页（段）结束时还没写完（下一页或下一段还有续写）时输出 true；否则省略。
   - "images"：数组，仅在本次提供页面图片时可选。当某个知识点依赖图形、图片、示意图或表格，且无法用文字和 LaTeX 表达时，为它输出该字段，最多 2 项，每项只能是 {"bbox": [x0, y0, x1, y1], "caption": "简短说明"}；bbox 是归一化到 0–1000 的整数坐标（页面左上角为 [0,0]，右下角为 [1000,1000]），框住该知识点对应的图形区域。纯文字知识点省略。若本次是纯文字资料，不要输出 "images"。
4. 不要输出 id、asset_ids、prerequisite_ids、related_ids、source、schema_version、type 等字段，它们由程序生成。
5. 只整理资料中确实讲解的内容，不要编造知识点、例题、结论或资料里没有的公式。
6. 一个知识点要尽量独立成条：把同一主题的定义、性质、公式、使用条件和易错点写进同一条 "content"；资料按章节依次讲解多个主题时，每个主题拆成一条知识点。正文依赖图形时：提供了页面图片的，用 "images" 标出图形位置，并可在正文相应位置写“（图：…）”简短描述；纯文字资料的，在正文末尾用“（图：…）”简短描述。不要输出图片数据。
7. 跨页或跨段：
   - 每个页（段）开头如果接着上一页（段）的知识点，请在 "content" 中只写本页（段）读到的这部分内容，沿用同一 "title"，并设置 "continues_previous": true。
   - 本页（段）末尾没写完的知识点，请先写出已读到的部分并设置 "truncated": true。
   - 程序会按标题和标记自动把这些片段拼成完整知识点，请不要凭猜测补全看不到的内容。
8. 同一知识点不要重复输出。
''';

/// Builds the user prompt for one knowledge-base chunk. [chunkLabel] is a
/// human-readable location such as `第 3 页`; [isImage] switches between
/// page-image and plain-text framing.
String buildStudyKbImportUserPrompt({
  required String fileName,
  required String chunkLabel,
  required int index,
  required int total,
  required bool isImage,
  String? text,
  StudyKbImportHints? hints,
}) {
  final buffer = StringBuffer()
    ..writeln('请把下面这份资料整理成约定的知识点 JSON。')
    ..writeln()
    ..writeln('【文件】$fileName')
    ..writeln('【位置】$chunkLabel（第 ${index + 1} 份，共 $total 份）');
  if (hints != null && !hints.isEmpty) {
    buffer.writeln('【已知资料信息】');
    if (hints.documentTitle.isNotEmpty) {
      buffer.writeln('- 标题：${hints.documentTitle}');
    }
    if (hints.grade.isNotEmpty) buffer.writeln('- 年级：${hints.grade}');
    if (hints.subject.isNotEmpty) buffer.writeln('- 学科：${hints.subject}');
    if (hints.textbookVersion.isNotEmpty) {
      buffer.writeln('- 教材版本：${hints.textbookVersion}');
    }
    if (hints.volume.isNotEmpty) buffer.writeln('- 册次：${hints.volume}');
    if (hints.pendingPoint.isNotEmpty) {
      buffer
        ..writeln('- 上一份末尾未写完的知识点：${hints.pendingPoint}')
        ..writeln(
          '  如果本份开头的内容是它的续写，请沿用同一标题，设置 "continues_previous": true，并在 "content" 中只写本份读到的续写内容。',
        );
    }
  }
  buffer.writeln();
  if (isImage) {
    buffer
      ..writeln('【内容】页面图片见本条消息的图片附件。')
      ..writeln('请整理图片中讲解的全部知识点，按阅读顺序输出，只返回约定的 JSON。')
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