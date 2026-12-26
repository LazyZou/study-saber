import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/organizer/study_organizer_file_extractor.dart';
import 'package:study_core/study_core.dart';

class StudyOrganizerException implements Exception {
  const StudyOrganizerException(this.message);
  final String message;
  @override
  String toString() => message;
}

class StudyOrganizerCancelled implements Exception {
  const StudyOrganizerCancelled();
}

class StudyOrganizerPaper {
  const StudyOrganizerPaper({
    this.title,
    this.grade,
    this.subject,
    this.year,
    this.examType,
    this.totalScore,
    this.durationMinutes,
  });

  final String? title;
  final String? grade;
  final String? subject;
  final int? year;
  final String? examType;
  final num? totalScore;
  final int? durationMinutes;

  StudyOrganizerPaper merge(StudyOrganizerPaper other) => StudyOrganizerPaper(
    title: other.title ?? title,
    grade: other.grade ?? grade,
    subject: other.subject ?? subject,
    year: other.year ?? year,
    examType: other.examType ?? examType,
    totalScore: other.totalScore ?? totalScore,
    durationMinutes: other.durationMinutes ?? durationMinutes,
  );
}

class StudyOrganizedQuestion {
  const StudyOrganizedQuestion({
    required this.question,
    this.sourcePage,
    this.sourceQuote,
    this.warnings = const [],
  });

  final Question question;
  final int? sourcePage;
  final String? sourceQuote;
  final List<String> warnings;

  String get sourceLabel => sourcePage == null ? '原文片段' : '第 $sourcePage 页';
}

class StudyOrganizerSkipped {
  const StudyOrganizerSkipped({
    required this.reason,
    this.sourcePage,
    this.sourceQuote,
  });
  final String reason;
  final int? sourcePage;
  final String? sourceQuote;
}

class StudyOrganizerTrial {
  const StudyOrganizerTrial({
    required this.question,
    required this.paper,
    required this.document,
  });
  final StudyOrganizedQuestion question;
  final StudyOrganizerPaper paper;
  final StudySourceDocument document;
}

class StudyOrganizerResult {
  const StudyOrganizerResult({
    required this.questions,
    required this.skipped,
    required this.paper,
    required this.document,
  });
  final List<StudyOrganizedQuestion> questions;
  final List<StudyOrganizerSkipped> skipped;
  final StudyOrganizerPaper paper;
  final StudySourceDocument document;
}

class StudyOrganizerImportBundle {
  const StudyOrganizerImportBundle(this.bytes, this.questionCount);
  final Uint8List bytes;
  final int questionCount;
}

/// Built-in text-only question-bank organizer. It only extracts/structure-
/// organizes questions; it never asks the model to solve missing answers.
class StudyQuestionOrganizer {
  StudyQuestionOrganizer({
    required this.validator,
    StudyAiClient? client,
    this.timeout = const Duration(seconds: 120),
  }) : client = client ?? HttpStudyAiClient();

  final StudyValidator validator;
  final StudyAiClient client;
  final Duration timeout;
  static const promptVersion = 'organizer-question-v1';

  static const _systemPrompt = r'''
你是 Saber 题库的“试卷题目整理助手”。只做题目整理，不做解题。
必须严格遵守：
1. 只能依据用户提供的当前资料片段提取/整理题目；禁止编造题目、选项或与片段无关的内容。
2. 可以忠实转写、适度整理格式、把公式写成 LaTeX（$...$ 或 $$...$$）；不得改变题意。
3. 原文明确有答案才填 answer，明确有解析才填 explanation；没有就省略字段，绝不能自行解题、推测答案或生成解析。
4. 如果题目依赖图片、图形、扫描页、无法提取的表格/公式，或片段中缺少题干/选项导致不能确认完整题目，不要猜测：试生成时返回 status="unsupported"；全文整理时把该题放入 skipped 并写明 reason，不放入 questions。
5. 不要输出 id、paper_id、personal、ai_generations、knowledge_point_ids；最终字段只用下方允许字段。
6. 只输出一个 JSON 对象，不要 Markdown 代码围栏或解释文字。

JSON 协议：
{
  "status": "ok" 或 "unsupported",
  "reason": "不支持或失败原因（可为空字符串）",
  "paper": {"title":"字符串，可选","grade":"字符串，可选","subject":"字符串，可选","year":整数可选,"exam_type":"字符串，可选","total_score":数字可选,"duration_minutes":整数可选},
  "questions": [
    {
      "type": "single_choice|multiple_choice|true_false|fill_blank|short_answer|calculation|proof|application|other",
      "section": "大题名称，可选",
      "order": 整数，可选,
      "stem": "题干（必填，必须来自原文或忠实转写）",
      "options": [{"label":"A","text":"..."}], // 仅选择题必填，至少两项；其他题型省略
      "answer": "仅原文明确存在时填写",
      "explanation": "仅原文明确存在时填写",
      "score": 数字可选,
      "difficulty": 1到5整数可选,
      "source_page": 整数可选（PDF 页码）,
      "source_quote": "用于核对的最多120字原文片段，可选"
    }
  ],
  "skipped": [{"reason":"原因","source_page":整数可选,"source_quote":"原文片段可选"}]
}
''';

  String _buildUserPrompt({
    required StudySourceDocument document,
    required String sourceText,
    required bool trial,
    StudyOrganizerTrial? existingTrial,
  }) {
    final mode = trial
        ? '【试生成】请从当前片段中找到并只整理恰好 1 道完整可确认的题目；'
              '如果找不到、不完整或依赖图片/扫描/无法提取的内容，返回 status="unsupported"。questions 必须恰好 1 项。'
        : '【全文整理】请整理当前片段中所有完整可确认的题目；无法整理的题放入 skipped 并说明原因，继续整理其余题目。'
              '当前片段可能没有题目（如封面/说明），此时 questions=[] 即可，status="ok"。';
    final trialNote = existingTrial == null
        ? ''
        : '\n已试生成题目（不要重复输出，程序会把它计入最终结果）：\n'
              '${existingTrial.question.question.stem}';
    return '资料文件名：${document.fileName}$trialNote\n'
        '$mode\n'
        '限制：不自行解答；没答案/解析就不填；无图片/OCR能力；表格/图形等无法确认的题跳过。\n'
        '当前片段原文（[第 N 页] 是 PDF 页码标记，不是题目内容）：\n'
        '<<<原文开始>>>\n$sourceText\n<<<原文结束>>>';
  }

  Future<Map<String, dynamic>> _completeJson({
    required StudyAiConfig config,
    required String systemPrompt,
    required String userPrompt,
    required bool trial,
  }) async {
    final validation = config.validate();
    if (validation != null) throw StudyOrganizerException(validation);
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final prompt = attempt == 0
            ? userPrompt
            : '$userPrompt\n\n上一次输出无法解析：${_short(lastError)}。请严格只输出一个合法 JSON 对象，不要编造内容。';
        final raw = await client.complete(
          config: config,
          systemPrompt: systemPrompt,
          userPrompt: prompt,
          timeout: timeout,
        );
        return _decodeResponse(raw, trial: trial);
      } catch (error) {
        lastError = error;
        if (error is StudyOrganizerException && error.message.contains('不支持')) {
          rethrow;
        }
      }
    }
    throw StudyOrganizerException('AI 整理失败：${_short(lastError)}');
  }

  String _short(Object? error) {
    final s = (error?.toString() ?? '未知错误')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return s.length > 180 ? '${s.substring(0, 180)}…' : s;
  }

  Map<String, dynamic> _decodeResponse(String raw, {required bool trial}) {
    var text = raw.trim();
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    if (text.contains('```'))
      text = text.replaceAll('```json', '').replaceAll('```', '').trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const StudyOrganizerException('AI 返回内容不是有效 JSON 对象。');
    }
    final decoded = jsonDecode(text.substring(start, end + 1));
    if (decoded is! Map)
      throw const StudyOrganizerException('AI 返回的 JSON 不是对象。');
    final map = Map<String, dynamic>.from(decoded);
    final status = map['status'];
    if (status == 'unsupported' || status == 'error') {
      final reason = (map['reason'] ?? '').toString().trim();
      throw StudyOrganizerException(
        '不支持整理：${reason.isEmpty ? '当前资料无法可靠整理为完整题目' : reason}',
      );
    }
    if (status != 'ok') {
      throw const StudyOrganizerException('AI 返回缺少 status="ok"。');
    }
    if (map['questions'] is! List) {
      throw const StudyOrganizerException('AI 返回缺少 questions 数组。');
    }
    if (trial && (map['questions'] as List).length != 1) {
      throw const StudyOrganizerException('试生成必须且只能包含 1 道完整题目。');
    }
    return map;
  }

  StudyOrganizerPaper _parsePaper(dynamic raw) {
    if (raw is! Map) return const StudyOrganizerPaper();
    String? str(String key) {
      final v = raw[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      return null;
    }

    int? positiveInt(String key) {
      final v = raw[key];
      if (v is int && v >= 0) return v;
      return null;
    }

    final score = raw['total_score'];
    return StudyOrganizerPaper(
      title: str('title'),
      grade: str('grade'),
      subject: str('subject'),
      year: (raw['year'] is int && (raw['year'] as int) > 0)
          ? raw['year'] as int
          : null,
      examType: str('exam_type'),
      totalScore: score is num && score >= 0 ? score : null,
      durationMinutes: positiveInt('duration_minutes'),
    );
  }

  StudyOrganizerPaper _paperWithFallback(
    StudyOrganizerPaper meta,
    StudySourceDocument document,
  ) {
    var title = meta.title?.trim();
    if (title == null || title.isEmpty) {
      final name = document.fileName;
      final dot = name.lastIndexOf('.');
      title = (dot > 0 ? name.substring(0, dot) : name).trim();
    }
    if (title.isEmpty) title = 'AI 整理试卷';
    return StudyOrganizerPaper(
      title: title,
      grade: (meta.grade?.trim().isNotEmpty ?? false)
          ? meta.grade!.trim()
          : '未指定',
      subject: (meta.subject?.trim().isNotEmpty ?? false)
          ? meta.subject!.trim()
          : '未指定',
      year: meta.year,
      examType: meta.examType,
      totalScore: meta.totalScore,
      durationMinutes: meta.durationMinutes,
    );
  }

  Future<StudyOrganizerTrial> generateTrial({
    required StudyAiConfig config,
    required StudySourceDocument document,
    bool Function()? isCancelled,
  }) async {
    final sourceText = _trialSource(document);
    final map = await _completeJson(
      config: config,
      systemPrompt: _systemPrompt,
      userPrompt: _buildUserPrompt(
        document: document,
        sourceText: sourceText,
        trial: true,
      ),
      trial: true,
    );
    final paperMeta = _parsePaper(map['paper']);
    final rawQuestion = (map['questions'] as List).first;
    late StudyOrganizedQuestion question;
    try {
      question = _validateQuestion(
        rawQuestion,
        index: 0,
        sourceText: sourceText,
        fullText: document.fullText,
        isTrial: true,
      );
    } on StudyOrganizerException {
      rethrow;
    }
    final blocking = question.warnings.where(_isBlockingWarning).toList();
    if (blocking.isNotEmpty) {
      throw StudyOrganizerException('试生成题目未通过检查：${blocking.join('；')}');
    }
    return StudyOrganizerTrial(
      question: question,
      paper: _paperWithFallback(paperMeta, document),
      document: document,
    );
  }

  Future<StudyOrganizerResult> organizeAll({
    required StudyAiConfig config,
    required StudyOrganizerTrial trial,
    void Function(int completed, int total, String phase)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final document = trial.document;
    final batches = _buildBatches(document);
    final seen = <String>{_normalizeForDedup(trial.question.question.stem)};
    final questions = <StudyOrganizedQuestion>[trial.question];
    final skipped = <StudyOrganizerSkipped>[];
    var paperMeta = trial.paper;
    onProgress?.call(0, batches.length, '准备整理全文');
    for (var b = 0; b < batches.length; b++) {
      if (isCancelled?.call() ?? false) throw const StudyOrganizerCancelled();
      final sourceText = batches[b];
      final map = await _completeJson(
        config: config,
        systemPrompt: _systemPrompt,
        userPrompt: _buildUserPrompt(
          document: document,
          sourceText: sourceText,
          trial: false,
          existingTrial: trial,
        ),
        trial: false,
      );
      if (isCancelled?.call() ?? false) throw const StudyOrganizerCancelled();
      final batchPaper = _parsePaper(map['paper']);
      final mergedPaper = paperMeta.merge(batchPaper);
      paperMeta = mergedPaper;
      final rawQuestions = (map['questions'] as List?) ?? const [];
      for (var i = 0; i < rawQuestions.length; i++) {
        final raw = rawQuestions[i];
        try {
          final q = _validateQuestion(
            raw,
            index: questions.length + skipped.length,
            sourceText: sourceText,
            fullText: document.fullText,
            isTrial: false,
          );
          final blocking = q.warnings.where(_isBlockingWarning).toList();
          if (blocking.isNotEmpty) {
            skipped.add(
              StudyOrganizerSkipped(
                reason: blocking.join('；'),
                sourcePage: q.sourcePage,
                sourceQuote: q.sourceQuote,
              ),
            );
            continue;
          }
          final key = _normalizeForDedup(q.question.stem);
          if (!seen.add(key)) {
            continue;
          }
          questions.add(q);
        } catch (error) {
          final page = raw is Map && raw['source_page'] is int
              ? raw['source_page'] as int
              : null;
          final quote = raw is Map && raw['source_quote'] is String
              ? raw['source_quote'] as String
              : null;
          skipped.add(
            StudyOrganizerSkipped(
              reason: '题目格式无法通过校验：${_short(error)}',
              sourcePage: page,
              sourceQuote: quote,
            ),
          );
        }
      }
      final rawSkipped = (map['skipped'] as List?) ?? const [];
      for (final s in rawSkipped) {
        if (s is! Map) continue;
        final reason = (s['reason'] ?? '').toString().trim();
        if (reason.isEmpty) continue;
        skipped.add(
          StudyOrganizerSkipped(
            reason: reason,
            sourcePage: s['source_page'] is int
                ? s['source_page'] as int
                : null,
            sourceQuote: s['source_quote'] is String
                ? s['source_quote'] as String
                : null,
          ),
        );
      }
      onProgress?.call(
        b + 1,
        batches.length,
        '已整理 ${b + 1}/${batches.length} 批',
      );
    }
    if (questions.isEmpty) {
      throw StudyOrganizerException(
        skipped.isEmpty ? '没有整理出完整可用的题目。' : '所有题目都未能整理，请检查文件内容或更换模型。',
      );
    }
    return StudyOrganizerResult(
      questions: List.unmodifiable(questions),
      skipped: List.unmodifiable(skipped),
      paper: _paperWithFallback(paperMeta, document),
      document: document,
    );
  }

  StudyOrganizedQuestion _validateQuestion(
    dynamic raw, {
    required int index,
    required String sourceText,
    required String fullText,
    required bool isTrial,
  }) {
    if (raw is! Map) throw const StudyOrganizerException('题目数据不是对象。');
    final map = Map<String, dynamic>.from(raw);
    if (map.containsKey('personal') ||
        map.containsKey('ai_generations') ||
        map.containsKey('id') ||
        map.containsKey('paper_id')) {
      throw const StudyOrganizerException('AI 返回了不允许的字段（如 id/personal）。');
    }
    map.remove('source_page');
    map.remove('source_quote');
    final rawPage = raw['source_page'];
    final rawQuote = raw['source_quote'];
    final page = rawPage is int ? rawPage : null;
    final quote = rawQuote is String ? rawQuote.trim() : null;
    final validated = Question.fromJson({
      ...map,
      'id': 'Q-TEMP-${index + 1}',
      'paper_id': 'P-TEMP',
    });
    final draft = {
      'schema_version': '1.0',
      'type': 'question_bank',
      'papers': [
        {'id': 'P-TEMP', 'title': 'TEMP', 'grade': '未指定', 'subject': '未指定'},
      ],
      'questions': [
        {
          ...validated.toJson(),
          'id': 'Q-TEMP-${index + 1}',
          'paper_id': 'P-TEMP',
        },
      ],
      'assets': <String, dynamic>{},
    };
    final validation = validator.validateText(
      jsonEncode(draft),
      sourceName: 'ai-trial.json',
    );
    if (!validation.isValid) {
      throw StudyOrganizerException(
        '题目不符合题库格式：${validation.errors.map((e) => e.message).take(2).join('；')}',
      );
    }
    final warnings = <String>[];
    final quality = _qualityBlockingReason(validated, fullText);
    if (quality != null) warnings.add(quality);
    if (quote != null && quote.length >= 8) {
      final nq = _normText(quote);
      final ns = _normText(fullText);
      if (nq.length >= 6 && !ns.contains(nq)) {
        warnings.add('来源片段未能在原文中逐字核对，请人工确认');
      }
    }
    return StudyOrganizedQuestion(
      question: validated,
      sourcePage: page,
      sourceQuote: quote,
      warnings: List.unmodifiable(warnings),
    );
  }

  bool _isBlockingWarning(String warning) =>
      warning.contains('乱码') ||
      warning.contains('空') ||
      warning.contains('占位') ||
      warning.contains('重合度过低') ||
      warning.contains('疑似与原文无关') ||
      warning.contains('重复');

  String? _qualityBlockingReason(Question q, String source) {
    final text = [q.stem, ...q.options.map((o) => o.text)].join('\n');
    final compact = text.replaceAll(RegExp(r'\s+'), '');
    if (compact.isEmpty) return '题目内容为空';
    if (q.stem.trim().length < 4) return '题干过短，可能是空内容或占位';
    if (RegExp(r'[\uFFFD\u0000-\u0008\u000B\u000C\u000E-\u001F]')
        .hasMatch(text)) {
      return '检测到无法显示的乱码/控制字符';
    }
    final visible = compact.replaceAll(RegExp(r'[\uFFFD]'), '');
    if (visible.isNotEmpty) {
      final distinct = visible.runes.toSet().length;
      if (visible.runes.length >= 16 &&
          distinct / visible.runes.length < 0.12) {
        return '检测到疑似乱码或重复字符堆叠';
      }
    }
    if (RegExp(
      r'^(题目|示例|题干|无|暂无|略|N/?A|unknown|placeholder)$',
      caseSensitive: false,
    ).hasMatch(q.stem.trim())) {
      return '题干是占位内容';
    }
    if (RegExp(r'此处省略|略去|待补充|待完善').hasMatch(text)) {
      return '题目含占位/未完成内容';
    }
    final qTerms = _relevanceTerms(text);
    if (qTerms.length >= 4) {
      final sourceNorm = _normText(source);
      final sourceTerms = _relevanceTerms(source).toSet();
      var matched = 0;
      for (final t in qTerms) {
        if (sourceTerms.contains(t) || sourceNorm.contains(t)) matched++;
      }
      final coverage = matched / qTerms.length;
      if (matched == 0 || coverage < 0.12) {
        return '与原文内容重合度过低，疑似与原文无关';
      }
    }
    return null;
  }

  List<String> _relevanceTerms(String text) {
    final norm = _normText(text);
    final terms = <String>[];
    final cjk = RegExp(r'[\u4e00-\u9fff]+').allMatches(norm);
    for (final m in cjk) {
      final s = m.group(0)!;
      for (var i = 0; i + 2 <= s.length; i++) {
        terms.add(s.substring(i, i + 2));
      }
    }
    terms.addAll(
      RegExp(r'[a-z0-9]{2,}').allMatches(norm).map((m) => m.group(0)!),
    );
    return terms;
  }

  String _normText(String s) => s.toLowerCase().replaceAll(
    RegExp(r'''[\s\u3000،。；;：:,.!?！？（）()\[\]【】"“”'‘’]'''),
    '',
  );

  String _normalizeForDedup(String s) => _normText(s);

  String _trialSource(StudySourceDocument doc) {
    final buffer = StringBuffer();
    for (final segment in doc.segments) {
      if (buffer.length >= 7000) break;
      if (segment.pageNumber != null) {
        buffer.writeln('[第 ${segment.pageNumber} 页]');
      }
      buffer.writeln(segment.text);
      buffer.writeln();
    }
    final s = buffer.toString().trim();
    return s.length > 9000
        ? '${s.substring(0, 9000)}\n…（试生成仅使用前半部分；确认后会整理全文）'
        : s;
  }

  List<String> _buildBatches(StudySourceDocument doc) {
    if (doc.fullText.length <= 9000) return [doc.fullText];
    const maxChars = 6500;
    if (doc.isPdf && doc.segments.every((s) => s.pageNumber != null)) {
      final pages = doc.segments;
      final batches = <String>[];
      var i = 0;
      while (i < pages.length) {
        final start = i > 0 ? i - 1 : i; // one-page overlap
        final buffer = StringBuffer();
        var j = start;
        while (j < pages.length) {
          final piece = '[第 ${pages[j].pageNumber} 页]\n${pages[j].text}';
          if (j > start && buffer.length + piece.length > maxChars) break;
          buffer
            ..writeln(piece)
            ..writeln();
          j++;
          if (j > start && buffer.length >= maxChars) break;
        }
        if (j == start) j++;
        if (i > 0 && j <= i) j = i + 1;
        batches.add(buffer.toString().trim());
        i = j;
      }
      return batches.isEmpty ? [doc.fullText] : batches;
    }
    final lines = doc.fullText.split('\n');
    final batches = <String>[];
    final buffer = StringBuffer();
    for (final line in lines) {
      if (buffer.length > 0 && buffer.length + line.length > maxChars) {
        batches.add(buffer.toString().trim());
        buffer.clear();
      }
      buffer.writeln(line);
      if (buffer.length >= maxChars) {
        batches.add(buffer.toString().trim());
        buffer.clear();
      }
    }
    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) batches.add(tail);
    return batches.isEmpty ? [doc.fullText] : batches;
  }

  StudyOrganizerImportBundle buildImportBundle({
    required StudyOrganizerPaper paper,
    required List<StudyOrganizedQuestion> selected,
    required StudySourceDocument document,
  }) {
    if (selected.isEmpty) {
      throw const StudyOrganizerException('请至少选择一道要导入的题目。');
    }
    final fingerprint = sha256
        .convert(utf8.encode('${document.fileName}\n${document.fullText}'))
        .toString()
        .substring(0, 10)
        .toUpperCase();
    final paperId = 'P-AI-$fingerprint';
    final paperMap = <String, dynamic>{
      'id': paperId,
      'title': (paper.title?.trim().isNotEmpty ?? false)
          ? paper.title!.trim()
          : 'AI 整理试卷',
      'grade': (paper.grade?.trim().isNotEmpty ?? false)
          ? paper.grade!.trim()
          : '未指定',
      'subject': (paper.subject?.trim().isNotEmpty ?? false)
          ? paper.subject!.trim()
          : '未指定',
      if (paper.year != null) 'year': paper.year,
      if (paper.examType != null) 'exam_type': paper.examType,
      if (paper.totalScore != null) 'total_score': paper.totalScore,
      if (paper.durationMinutes != null)
        'duration_minutes': paper.durationMinutes,
    };
    final questionMaps = <Map<String, dynamic>>[];
    for (var i = 0; i < selected.length; i++) {
      final data = selected[i].question.toJson();
      data['id'] = 'Q-AI-$fingerprint-${(i + 1).toString().padLeft(3, '0')}';
      data['paper_id'] = paperId;
      data['order'] = i + 1;
      data.remove('personal');
      questionMaps.add(data);
    }
    final root = {
      'schema_version': '1.0',
      'type': 'question_bank',
      'papers': [paperMap],
      'questions': questionMaps,
      'assets': <String, dynamic>{},
    };
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(root)));
    final check = validator.validateBytes(
      bytes,
      sourceName: 'ai-organized-question-bank.json',
    );
    if (!check.isValid) {
      throw StudyOrganizerException(
        '整理结果未通过题库格式校验：${check.errors.map((e) => e.message).take(3).join('；')}',
      );
    }
    return StudyOrganizerImportBundle(bytes, questionMaps.length);
  }
}
