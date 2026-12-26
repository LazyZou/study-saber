import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/organizer/study_organizer_config.dart';
import 'package:saber/study/organizer/study_organizer_file_extractor.dart';
import 'package:saber/study/organizer/study_organizer_settings_page.dart';
import 'package:saber/study/organizer/study_question_organizer.dart';
import 'package:saber/study/questions/question_list_page.dart'
    show studyQuestionTypeLabel;

enum _Phase {
  choosing,
  extracting,
  trialLoading,
  trialFailed,
  trialReady,
  fullLoading,
  fullReady,
  fullError,
  fullCancelled,
}

class StudyQuestionOrganizerPage extends StatefulWidget {
  const StudyQuestionOrganizerPage({
    super.key,
    required this.dataLayer,
    this.files,
    this.configStore,
    this.aiClient,
    this.organizer,
    this.extractor,
    this.pickFile,
  });

  final StudyDataLayer dataLayer;
  final StudyFileService? files;
  final StudyOrganizerConfigStore? configStore;
  final StudyAiClient? aiClient;
  final StudyQuestionOrganizer? organizer;
  final StudyOrganizerFileExtractor? extractor;
  final Future<PickedStudyFile?> Function()? pickFile;

  @override
  State<StudyQuestionOrganizerPage> createState() =>
      _StudyQuestionOrganizerPageState();
}

class _StudyQuestionOrganizerPageState
    extends State<StudyQuestionOrganizerPage> {
  late final StudyOrganizerConfigStore _configStore;
  late final StudyFileService _files;
  late final StudyOrganizerFileExtractor _extractor;
  late final StudyQuestionOrganizer _organizer;
  StudyAiConfig? _config;
  bool _loadingConfig = true;
  _Phase _phase = _Phase.choosing;
  PickedStudyFile? _pickedFile;
  StudySourceDocument? _doc;
  StudyOrganizerTrial? _trial;
  StudyOrganizerResult? _result;
  final Set<int> _selected = {};
  String? _error;
  String? _status;
  int _completed = 0;
  int _total = 0;
  bool _cancelRequested = false;
  bool _cancelling = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _configStore = widget.configStore ?? SecureStudyOrganizerConfigStore();
    _files = widget.files ?? const StudyFileService();
    _extractor = widget.extractor ?? const StudyOrganizerFileExtractor();
    _organizer =
        widget.organizer ??
        StudyQuestionOrganizer(
          validator: widget.dataLayer.formats.validator,
          client: widget.aiClient ?? HttpStudyAiClient(),
        );
    unawaited(_loadConfig());
  }

  Future<void> _loadConfig() async {
    try {
      final config = await _configStore.load();
      if (!mounted) return;
      setState(() {
        _config = config;
        _loadingConfig = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _config = null;
        _loadingConfig = false;
        _error = '读取资料整理模型配置失败：$e';
      });
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudyOrganizerSettingsPage(store: _configStore),
      ),
    );
    if (mounted) await _loadConfig();
  }

  Future<void> _pickAndTrial() async {
    if (_phase == _Phase.extracting ||
        _phase == _Phase.trialLoading ||
        _phase == _Phase.fullLoading) {
      return;
    }
    if (_config == null) {
      setState(() => _error = '请先配置“资料整理模型”。');
      return;
    }
    setState(() {
      _error = null;
      _status = null;
    });
    PickedStudyFile? picked;
    try {
      picked = await (widget.pickFile ?? _files.pickOrganizerFile)();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.choosing;
        _error = '无法读取文件：$e';
      });
      return;
    }
    if (picked == null || !mounted) return;
    setState(() {
      _pickedFile = picked;
      _phase = _Phase.extracting;
      _doc = null;
      _trial = null;
      _result = null;
      _selected.clear();
      _error = null;
    });
    try {
      final doc = await _extractor.extract(
        fileName: picked.name,
        bytes: picked.bytes,
      );
      if (!mounted) return;
      setState(() => _doc = doc);
      await _runTrial();
    } on StudyOrganizerFileException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.choosing;
        _pickedFile = null;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.choosing;
        _pickedFile = null;
        _error = '无法提取文件文字：$e';
      });
    }
  }

  Future<void> _runTrial() async {
    final doc = _doc;
    final config = _config;
    if (doc == null || config == null) return;
    setState(() {
      _phase = _Phase.trialLoading;
      _error = null;
      _status = '正在尝试整理 1 道题…';
      _trial = null;
    });
    try {
      final trial = await _organizer.generateTrial(
        config: config,
        document: doc,
      );
      if (!mounted) return;
      setState(() {
        _trial = trial;
        _phase = _Phase.trialReady;
        _status = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.trialFailed;
        _error = e.toString();
        _status = null;
      });
    }
  }

  Future<void> _runFull() async {
    final trial = _trial;
    final config = _config;
    if (trial == null || config == null) return;
    setState(() {
      _phase = _Phase.fullLoading;
      _error = null;
      _result = null;
      _selected.clear();
      _completed = 0;
      _total = 0;
      _cancelRequested = false;
      _cancelling = false;
      _status = '正在整理全文…';
    });
    try {
      final result = await _organizer.organizeAll(
        config: config,
        trial: trial,
        isCancelled: () => _cancelRequested,
        onProgress: (completed, total, phase) {
          if (!mounted) return;
          setState(() {
            _completed = completed;
            _total = total;
            _status = phase;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _selected
          ..clear()
          ..addAll([for (var i = 0; i < result.questions.length; i++) i]);
        _phase = _Phase.fullReady;
        _cancelling = false;
        _status = null;
      });
    } on StudyOrganizerCancelled {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.fullCancelled;
        _cancelling = false;
        _status = null;
        _error = '已取消整理；未向题库导入任何内容。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.fullError;
        _cancelling = false;
        _status = null;
        _error = e.toString();
      });
    }
  }

  void _cancelFull() {
    if (_phase != _Phase.fullLoading) return;
    setState(() {
      _cancelRequested = true;
      _cancelling = true;
      _status = '正在取消（当前 AI 请求可能需要等待返回）…';
    });
  }

  Future<void> _importSelected() async {
    final result = _result;
    if (result == null || _selected.isEmpty || _importing) return;
    final selected = [
      for (var i = 0; i < result.questions.length; i++)
        if (_selected.contains(i)) result.questions[i],
    ];
    setState(() {
      _importing = true;
      _error = null;
      _status = '正在校验并导入…';
    });
    try {
      final bundle = _organizer.buildImportBundle(
        paper: result.paper,
        selected: selected,
        document: result.document,
      );
      final imported = await widget.dataLayer.formats.importBytes(
        bundle.bytes,
        sourceName: 'ai-organized-question-bank.json',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已导入 ${imported.inserted} 道题目'
              '（更新 ${imported.updated}，未变化 ${imported.unchanged}）',
            ),
          ),
        );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _status = null;
        _error = '导入失败：$e';
      });
    }
  }

  void _resetToChoosing() {
    setState(() {
      _phase = _Phase.choosing;
      _pickedFile = null;
      _doc = null;
      _trial = null;
      _result = null;
      _selected.clear();
      _error = null;
      _status = null;
      _cancelRequested = false;
      _cancelling = false;
      _importing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI 整理题库')),
      body: SafeArea(
        child: _loadingConfig
            ? const Center(child: CircularProgressIndicator())
            : _buildBody(context),
      ),
      bottomNavigationBar: _phase == _Phase.fullReady
          ? _buildImportBar(context)
          : null,
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    if (_phase == _Phase.fullReady && _result != null) {
      return _buildFullPreview(context, _result!);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Text(
          '仅支持文字版 PDF、Word（.docx）、UTF-8 TXT、Markdown；'
          '不支持扫描 PDF、图片/拍照、OCR/视觉、旧 .doc 或 GBK 编码。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.settings_suggest_outlined),
            title: const Text('资料整理模型'),
            subtitle: Text(
              _config == null
                  ? '未配置（仅用于 AI 整理，不影响题目 AI 分析）'
                  : '${_config!.model} · ${_config!.baseUrl}',
            ),
            trailing: TextButton(
              key: const ValueKey('study-organizer-open-settings'),
              onPressed: _openSettings,
              child: Text(_config == null ? '去配置' : '设置'),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_config == null)
          FilledButton.icon(
            key: const ValueKey('study-organizer-configure'),
            onPressed: _openSettings,
            icon: const Icon(Icons.key_outlined),
            label: const Text('先配置资料整理模型'),
          ),
        if (_phase == _Phase.choosing ||
            _phase == _Phase.trialFailed ||
            _phase == _Phase.fullError ||
            _phase == _Phase.fullCancelled) ...[
          if (_phase == _Phase.choosing) ...[
            FilledButton.icon(
              key: const ValueKey('study-organizer-pick-file'),
              onPressed: _config == null ? null : _pickAndTrial,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('上传试卷文件并试整理 1 道题'),
            ),
            const SizedBox(height: 8),
            Text(
              '上传后会先尝试整理 1 道题。若出错、格式不支持或无法提取完整题目，会停止并提示，不会继续整理全文。',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_phase == _Phase.trialFailed && _doc != null) ...[
            FilledButton.icon(
              key: const ValueKey('study-organizer-retry-trial'),
              onPressed: _config == null ? null : _runTrial,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重新试一次'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('study-organizer-choose-another'),
              onPressed: _pickAndTrial,
              child: const Text('重新选择文件'),
            ),
          ],
          if ((_phase == _Phase.fullError || _phase == _Phase.fullCancelled) &&
              _trial != null) ...[
            FilledButton.icon(
              key: const ValueKey('study-organizer-retry-full'),
              onPressed: _config == null ? null : _runFull,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重新整理全文'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const ValueKey('study-organizer-reset'),
              onPressed: _resetToChoosing,
              child: const Text('重新选择文件'),
            ),
          ],
        ],
        if (_phase == _Phase.extracting ||
            _phase == _Phase.trialLoading ||
            _phase == _Phase.fullLoading) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: _phase == _Phase.fullLoading && _total > 0
                        ? _completed / _total
                        : null,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _phase == _Phase.fullLoading && _total > 0
                        ? '全文整理进度：$_completed / $_total 批'
                        : (_status ??
                              (_phase == _Phase.extracting
                                  ? '正在读取文件文字…'
                                  : '正在尝试整理 1 道题…')),
                    key: const ValueKey('study-organizer-progress'),
                  ),
                  if (_phase == _Phase.fullLoading) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(
                      key: const ValueKey('study-organizer-cancel-full'),
                      onPressed: _cancelling ? null : _cancelFull,
                      child: Text(_cancelling ? '正在取消…' : '取消整理'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (_pickedFile != null && _doc != null) ...[
          const SizedBox(height: 10),
          Text(
            '文件：${_pickedFile!.name}（${_doc!.fullText.length} 字符'
            '${_doc!.isPdf ? '，PDF 按页提取' : ''}）',
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (_status != null &&
            _phase != _Phase.extracting &&
            _phase != _Phase.trialLoading &&
            _phase != _Phase.fullLoading &&
            _phase != _Phase.fullReady) ...[
          const SizedBox(height: 10),
          Text(_status!, style: theme.textTheme.bodyMedium),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _error!,
                key: const ValueKey('study-organizer-error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
        ],
        if (_phase == _Phase.trialReady && _trial != null) ...[
          const SizedBox(height: 12),
          Text('试生成预览（确认后才会整理全文）', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _QuestionCard(question: _trial!.question, index: null),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('study-organizer-confirm-trial'),
            onPressed: () => unawaited(_runFull()),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('确认无误，继续整理全文'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('study-organizer-cancel-trial'),
            onPressed: _resetToChoosing,
            child: const Text('取消'),
          ),
          const SizedBox(height: 8),
          Text(
            '原文有答案/解析才会显示原答案/原解析；没有时留空，AI 不会自行解答。题目只读预览，本版不支持逐条修改。',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _buildFullPreview(BuildContext context, StudyOrganizerResult result) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Text(
          '整理结果预览',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '试卷：${result.paper.title ?? '未命名试卷'} · '
          '${result.paper.grade ?? '未指定'} · ${result.paper.subject ?? '未指定'}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        Text(
          '可导入题目 ${result.questions.length} 道，已选 ${_selected.length} 道；'
          '另有 ${result.skipped.length} 项无法整理/被跳过（不会导入）。',
          key: const ValueKey('study-organizer-summary'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < result.questions.length; i++)
          _QuestionCard(
            question: result.questions[i],
            index: i,
            selected: _selected.contains(i),
            onToggle: _importing
                ? null
                : (value) => setState(() {
                    if (value) {
                      _selected.add(i);
                    } else {
                      _selected.remove(i);
                    }
                  }),
          ),
        if (result.skipped.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '无法整理/已跳过（${result.skipped.length}）',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          for (final s in result.skipped)
            Card(
              color: theme.colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('原因：${s.reason}', style: theme.textTheme.bodyMedium),
                    if (s.sourcePage != null) Text('来源：第 ${s.sourcePage} 页'),
                    if (s.sourceQuote != null &&
                        s.sourceQuote!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '原文片段：${s.sourceQuote}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const ValueKey('study-organizer-error'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
      ],
    );
  }

  Widget _buildImportBar(BuildContext context) {
    return SafeArea(
      top: false,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _status ?? '已选 ${_selected.length} 道题目；确认后只导入勾选题目。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('study-organizer-toggle-all'),
                    onPressed: _importing || _result == null
                        ? null
                        : () => setState(() {
                            if (_selected.length == _result!.questions.length) {
                              _selected.clear();
                            } else {
                              _selected
                                ..clear()
                                ..addAll([
                                  for (
                                    var i = 0;
                                    i < _result!.questions.length;
                                    i++
                                  )
                                    i,
                                ]);
                            }
                          }),
                    child: Text(
                      _result != null &&
                              _selected.length == _result!.questions.length
                          ? '全部取消'
                          : '全选',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('study-organizer-cancel-result'),
                      onPressed: _importing ? null : _resetToChoosing,
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('study-organizer-import'),
                      onPressed: _importing || _selected.isEmpty
                          ? null
                          : _importSelected,
                      icon: _importing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_alt_rounded),
                      label: Text('确认导入（${_selected.length}）'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    required this.question,
    required this.index,
    this.selected,
    this.onToggle,
  });
  final StudyOrganizedQuestion question;
  final int? index;
  final bool? selected;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = question.question;
    final options = q.options.map((o) => '${o.label}. ${o.text}').join('\n');
    final details = <String>[
      if (options.isNotEmpty) options,
      if ((q.answer ?? '').trim().isNotEmpty) '原答案：${q.answer}',
      if ((q.explanation ?? '').trim().isNotEmpty) '原解析：${q.explanation}',
      if (question.sourceQuote != null &&
          question.sourceQuote!.trim().isNotEmpty)
        '原文片段：${question.sourceQuote}',
      if (question.warnings.isNotEmpty) '提醒：${question.warnings.join('；')}',
    ];
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${studyQuestionTypeLabel(q.type)}'
          '${q.order == null ? '' : ' · 第 ${q.order} 题'}'
          '${q.score == null ? '' : ' · ${q.score} 分'}',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 4),
        Text(q.stem, style: theme.textTheme.bodyMedium),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            details.join('\n'),
            style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
          ),
        ],
        const SizedBox(height: 4),
        Text(
          '来源：${question.sourceLabel}',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: index == null
          ? Padding(padding: const EdgeInsets.all(14), child: body)
          : CheckboxListTile(
              key: ValueKey('study-organizer-q-$index'),
              value: selected ?? true,
              onChanged: onToggle == null ? null : (v) => onToggle!(v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: body,
            ),
    );
  }
}
