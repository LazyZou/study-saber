import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill_delta_from_html/flutter_quill_delta_from_html.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/study/notes/study_formula_renderer.dart';
import 'package:study_core/study_core.dart';

class StudyNoteItemMarkdown {
  const StudyNoteItemMarkdown({
    required this.reference,
    required this.title,
    required this.pages,
  });

  final StudyNoteReference reference;
  final String title;
  final List<String> pages;
}

class StudyNoteBuildOutput {
  const StudyNoteBuildOutput({
    required this.pages,
    required this.formulaCount,
    required this.failedFormulas,
  });

  final List<EditorPage> pages;
  final int formulaCount;
  final List<String> failedFormulas;
}

/// Pure Markdown construction, title sanitizing and pagination for study notes.
class StudyNoteMarkdownBuilder {
  const StudyNoteMarkdownBuilder._();

  static String sanitizeTitle(String? input, {String fallback = '学习笔记'}) {
    var title = (input ?? '').trim();
    title = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ');
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    title = title.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (title.length > 72) title = title.substring(0, 72).trim();
    return title.isEmpty ? fallback : title;
  }

  static List<StudyNoteItemMarkdown> buildItems({
    required List<StudyNoteReference> items,
    required Iterable<KnowledgePoint> knowledgePoints,
    required Iterable<Question> questions,
    required Iterable<QuestionPaper> papers,
    required bool includeAnswers,
    int maxLines = 20,
    int maxChars = 1200,
  }) {
    final kpById = {for (final point in knowledgePoints) point.id: point};
    final questionById = {
      for (final question in questions) question.id: question,
    };
    final paperById = {for (final paper in papers) paper.id: paper};
    final result = <StudyNoteItemMarkdown>[];
    for (final item in items) {
      if (item.itemId.trim().isEmpty) continue;
      switch (item.itemType) {
        case StudyNoteItemType.knowledgePoint:
          final point = kpById[item.itemId];
          if (point == null) {
            throw StateError('选中的知识点已不存在：${item.itemId}');
          }
          final markdown = _knowledgePointMarkdown(point);
          result.add(
            StudyNoteItemMarkdown(
              reference: item,
              title: point.title,
              pages: _withContinuationLabels(
                paginate(markdown, maxLines: maxLines, maxChars: maxChars),
              ),
            ),
          );
        case StudyNoteItemType.question:
          final question = questionById[item.itemId];
          if (question == null) {
            throw StateError('选中的题目已不存在：${item.itemId}');
          }
          final markdown = _questionMarkdown(
            question,
            paperById[question.paperId],
            includeAnswers: includeAnswers,
          );
          result.add(
            StudyNoteItemMarkdown(
              reference: item,
              title: _questionTitle(question, paperById[question.paperId]),
              pages: _withContinuationLabels(
                paginate(markdown, maxLines: maxLines, maxChars: maxChars),
              ),
            ),
          );
      }
    }
    return result;
  }

  static String _knowledgePointMarkdown(KnowledgePoint point) {
    final buffer = StringBuffer()
      ..writeln('# 知识点：${point.title}')
      ..writeln();
    final summary = point.summary?.trim() ?? '';
    if (summary.isNotEmpty) {
      buffer
        ..writeln('**摘要：** $summary')
        ..writeln();
    }
    buffer.writeln(point.content.trim());
    return buffer.toString().trim();
  }

  static String _questionTitle(Question question, QuestionPaper? paper) {
    final paperTitle = paper?.title.trim();
    final order = question.order == null ? '' : ' · 第 ${question.order} 题';
    if (paperTitle == null || paperTitle.isEmpty) {
      return '${question.id}$order';
    }
    return '$paperTitle$order';
  }

  static String _questionMarkdown(
    Question question,
    QuestionPaper? paper, {
    required bool includeAnswers,
  }) {
    final buffer = StringBuffer()
      ..writeln('# 题目：${_questionTitle(question, paper)}')
      ..writeln()
      ..writeln(question.stem.trim());
    if (question.options.isNotEmpty) {
      buffer.writeln();
      for (final option in question.options) {
        buffer.writeln('- **${option.label}.** ${option.text.trim()}');
      }
    }
    if (includeAnswers) {
      final answer = question.answer?.trim() ?? '';
      final explanation = question.explanation?.trim() ?? '';
      if (answer.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln('**原答案：** $answer');
      }
      if (explanation.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln('**原解析：**')
          ..writeln()
          ..writeln(explanation);
      }
    }
    return buffer.toString().trim();
  }

  static List<String> _withContinuationLabels(List<String> pages) {
    return [
      for (var i = 0; i < pages.length; i++)
        i == 0 ? pages[i] : '> （续）\n\n${pages[i]}',
    ];
  }

  /// Splits Markdown into page-sized chunks without breaking blank-line
  /// separated blocks unless a single block is itself over the limits.
  static List<String> paginate(
    String markdown, {
    int maxLines = 20,
    int maxChars = 1200,
  }) {
    final normalized = markdown.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const [];
    final blocks = normalized
        .split(RegExp(r'\n\s*\n+'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty)
        .toList(growable: false);
    final pages = <String>[];
    final current = StringBuffer();
    var currentLines = 0;
    var currentChars = 0;

    void flush() {
      final text = current.toString().trim();
      if (text.isNotEmpty) pages.add(text);
      current.clear();
      currentLines = 0;
      currentChars = 0;
    }

    void addChunk(String chunk, int lines) {
      if (current.isNotEmpty &&
          (currentLines + lines > maxLines ||
              currentChars + chunk.length > maxChars)) {
        flush();
      }
      current
        ..writeln(chunk)
        ..writeln();
      currentLines += lines + 1;
      currentChars += chunk.length + 2;
      if (currentLines >= maxLines || currentChars >= maxChars) flush();
    }

    for (final block in blocks) {
      final lines = _estimateLines(block);
      if (lines <= maxLines && block.length <= maxChars) {
        addChunk(block, lines);
        continue;
      }
      for (final chunk in _splitOversizedBlock(
        block,
        maxLines: maxLines,
        maxChars: maxChars,
      )) {
        addChunk(chunk, _estimateLines(chunk));
      }
    }
    flush();
    return pages;
  }

  static int _estimateLines(String block) {
    // Display formulas rendered as images need roughly three text lines.
    final displayFormulas = RegExp(r'\$\$[\s\S]*?\$\$|\\\[[\s\S]*?\\\]')
        .allMatches(block)
        .length;
    final visualText = block.replaceAll(
      RegExp(r'\$\$[\s\S]*?\$\$|\\\[[\s\S]*?\\\]'),
      '',
    );
    var lines = 0;
    for (final line in visualText.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      lines += math.max(1, (trimmed.length / 38).ceil());
    }
    return math.max(1, lines + displayFormulas * 3);
  }

  static List<String> _splitOversizedBlock(
    String block, {
    required int maxLines,
    required int maxChars,
  }) {
    // Never split inside a display formula; if the block itself is one huge
    // formula/paragraph, keep it on a single page so it is rendered intact.
    if (RegExp(r'^\$\$[\s\S]*\$\$$').hasMatch(block) ||
        RegExp(r'^\\\[[\s\S]*\\\]$').hasMatch(block)) {
      return [block];
    }
    final chunks = <String>[];
    final lines = block.split('\n');
    var current = <String>[];
    var currentChars = 0;
    void flush() {
      if (current.isEmpty) return;
      chunks.add(current.join('\n').trim());
      current = [];
      currentChars = 0;
    }

    for (final line in lines) {
      if (line.length > maxChars) {
        flush();
        for (var start = 0; start < line.length; start += maxChars) {
          final end = math.min(line.length, start + maxChars);
          final piece = line.substring(start, end).trim();
          if (piece.isNotEmpty) chunks.add(piece);
        }
        continue;
      }
      if (current.isNotEmpty &&
          (current.length >= maxLines ||
              currentChars + line.length > maxChars)) {
        flush();
      }
      current.add(line);
      currentChars += line.length + 1;
    }
    flush();
    return chunks;
  }
}

class _MathToken {
  const _MathToken(this.token, this.request, this.fallbackMarkup);

  final String token;
  final StudyFormulaRequest request;
  final String fallbackMarkup;
}

class _ExtractedMarkdown {
  const _ExtractedMarkdown(this.markdown, this.tokens);

  final String markdown;
  final List<_MathToken> tokens;
}

class StudyNotePageBuilder {
  const StudyNotePageBuilder({
    this.formulaRenderer = const WidgetStudyFormulaRenderer(),
  });

  final StudyFormulaRenderer formulaRenderer;

  Future<StudyNoteBuildOutput> buildPages(
    BuildContext context, {
    required List<StudyNoteItemMarkdown> items,
  }) async {
    final pageSources = <String>[for (final item in items) ...item.pages];
    final requests = <StudyFormulaRequest>[];
    final pagesTokens = <List<_MathToken>>[];
    var prefix = 'STUDYMATHFORMULA';
    while (pageSources.any((source) => source.contains(prefix))) {
      prefix = 'X$prefix';
    }
    for (final source in pageSources) {
      final extracted = _extractFormulas(source, prefix);
      pagesTokens.add(extracted.tokens);
      for (final token in extracted.tokens) {
        requests.add(token.request);
      }
    }
    Map<String, StudyRenderedFormula?> rendered = const {};
    if (requests.isNotEmpty) {
      rendered = await formulaRenderer.renderAll(context, requests);
    }
    final failed = <String>[];
    final pages = <EditorPage>[];
    final escapedFallback = const HtmlEscape(HtmlEscapeMode.element);
    for (var pageIndex = 0; pageIndex < pageSources.length; pageIndex++) {
      final extracted = _extractFormulas(pageSources[pageIndex], prefix);
      var html = md.markdownToHtml(
        extracted.markdown.replaceAll('\r\n', '\n'),
        extensionSet: md.ExtensionSet.gitHubWeb,
      );
      for (final token in extracted.tokens) {
        final formula = rendered[token.request.id];
        if (formula != null && formula.pngBytes.isNotEmpty) {
          html = html.replaceAll(
            token.token,
            '<img src="${formula.dataUri}" alt="formula" />',
          );
        } else {
          failed.add(token.request.latex);
          html = html.replaceAll(
            token.token,
            '<code>${escapedFallback.convert(token.fallbackMarkup)}</code>',
          );
        }
      }
      final delta = HtmlToDelta().convert(html);
      var ops = delta.toJson();
      if (ops.isEmpty) {
        ops = [
          {'insert': '\n'},
        ];
      }
      final document = Document.fromJson(ops);
      pages.add(_editorPageForDocument(document));
    }
    return StudyNoteBuildOutput(
      pages: pages,
      formulaCount: requests.length,
      failedFormulas: List.unmodifiable(failed),
    );
  }

  EditorPage _editorPageForDocument(Document document) {
    return EditorPage(
      quill: QuillStruct(
        controller: QuillController(
          document: document,
          selection: const TextSelection.collapsed(offset: 0),
        ),
        focusNode: FocusNode(debugLabel: 'Study note page'),
      ),
    );
  }

  _ExtractedMarkdown _extractFormulas(String source, String prefix) {
    final tokens = <_MathToken>[];
    var result = source;
    var nextId = 0;

    String replacePattern(RegExp pattern, bool display, int group) {
      return result.replaceAllMapped(pattern, (match) {
        final tex = match.group(group)?.trim() ?? '';
        if (tex.isEmpty) return match.group(0)!;
        final id = 'f${nextId++}';
        final token = '${prefix}${tokens.length}END';
        tokens.add(
          _MathToken(
            token,
            StudyFormulaRequest(
              id: '${prefix}_$id',
              latex: tex,
              display: display,
            ),
            match.group(0)!,
          ),
        );
        return token;
      });
    }

    result = replacePattern(RegExp(r'\$\$([\s\S]+?)\$\$'), true, 1);
    result = replacePattern(RegExp(r'\\\[([\s\S]+?)\\\]'), true, 1);
    result = replacePattern(RegExp(r'\\\(([\s\S]+?)\\\)'), false, 1);
    result = replacePattern(RegExp(r'(?<!\\)\$([^$\n]+?)\$'), false, 1);
    return _ExtractedMarkdown(result, tokens);
  }
}

/// Creates a minimal blank trailing editable page.
EditorPage createBlankStudyNotePage() {
  return EditorPage(
    quill: QuillStruct(
      controller: QuillController(
        document: Document.fromJson([
          {'insert': '\n'},
        ]),
        selection: const TextSelection.collapsed(offset: 0),
      ),
      focusNode: FocusNode(debugLabel: 'Study note blank page'),
    ),
  );
}
