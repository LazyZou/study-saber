import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/ai/study_ai_settings_page.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_ai_service.dart';
import 'package:saber/study/import/study_import_messages.dart';
import 'package:saber/study/import/study_kb_import_ai_service.dart';
import 'package:saber/study/knowledge/knowledge_import_preview_page.dart';
import 'package:study_core/study_core.dart';

/// Which study document an AI-assisted import produces.
enum StudyImportAiTarget {
  questionBank,
  knowledgeBase;
}

/// Wizard that turns a user-supplied PDF, Word document, text file or image
/// into question-bank or knowledge-base JSON through the configured AI model,
/// then hands the result to the shared import preview page (nothing is written
/// before the user confirms there).
///
/// Pops with the [StudyImportResult] of a confirmed import, or null when the
/// user cancels or closes the preview without importing.
class StudyImportWizardPage extends StatefulWidget {
  const StudyImportWizardPage({
    super.key,
    required this.dataLayer,
    required this.files,
    required this.ai,
    this.target = StudyImportAiTarget.questionBank,
  });

  final StudyDataLayer dataLayer;
  final StudyFileService files;
  final StudyAiDependencies ai;

  /// Document type to organize the chosen file into.
  final StudyImportAiTarget target;

  @override
  State<StudyImportWizardPage> createState() => _StudyImportWizardPageState();
}

/// User-facing copy that differs between the two AI import targets.
class _WizardCopy {
  const _WizardCopy({
    required this.introTitle,
    required this.introDescription,
    required this.progressHint,
  });

  final String introTitle;
  final String introDescription;
  final String progressHint;

  static _WizardCopy of(bool isKnowledgeBase) {
    if (isKnowledgeBase) {
      return const _WizardCopy(
        introTitle: '上传教材、讲义或笔记，由 AI 整理成知识点',
        introDescription:
            '文件会按页（段）发送到你在“AI 设置”里配置的模型服务，模型需要支持读取图片；'
            '跨页知识点的续写会自动合并，依赖图形的知识点会尽量裁剪出配图；'
            '整理结果会先在“导入预览”里显示，确认后才会写入知识库。',
        progressHint: 'AI 正在逐页整理知识点，页数较多时需要几分钟，请保持应用在前台。',
      );
    }
    return const _WizardCopy(
      introTitle: '上传试卷或资料，由 AI 识别成题目',
      introDescription:
          '文件会按页（段）发送到你在“AI 设置”里配置的模型服务，模型需要读取图片；'
          '跨页题目的续写会自动合并，依赖图形的题目会尽量裁剪出题图；'
          '识别结果会先在“导入预览”里显示，确认后才会写入题库。',
      progressHint: 'AI 正在逐页识别题目，页数较多时需要几分钟，请保持应用在前台。',
    );
  }
}

class _StudyImportWizardPageState extends State<StudyImportWizardPage> {
  bool _working = false;
  bool _cancelled = false;
  bool _needsSettings = false;
  StudyImportAiProgress? _progress;
  String? _error;
  String? _fileName;

  bool get _isKnowledgeBase =>
      widget.target == StudyImportAiTarget.knowledgeBase;

  _WizardCopy get _copy => _WizardCopy.of(_isKnowledgeBase);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_pickAndRun());
    });
  }

  Future<void> _pickAndRun() async {
    if (_working) return;
    PickedStudyFile? file;
    try {
      file = await widget.files.pickStudyDocument();
    } on StudyFileTooLargeException catch (error) {
      _fail(error.toString());
      return;
    } catch (error) {
      _fail('无法读取文件：${_friendlyMessage(error)}');
      return;
    }
    if (!mounted) return;
    if (file == null) {
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      return;
    }
    await _runFile(file);
  }

  Future<void> _runFile(PickedStudyFile file) async {
    StudyAiConfig? config;
    try {
      config = await widget.ai.store.load();
    } catch (_) {
      config = null;
    }
    if (!mounted) return;
    final configError = config == null
        ? studyImportMissingAiConfigMessage
        : config.validate();
    if (configError != null) {
      setState(() {
        _fileName = file.name;
        _working = false;
        _progress = null;
        _error = configError;
        _needsSettings = true;
      });
      return;
    }
    final client = widget.ai.service.client;
    if (client is! StudyAiVisionClient) {
      _fail('当前 AI 客户端不支持图片与文档整理。');
      return;
    }
    final visionClient = client as StudyAiVisionClient;
    setState(() {
      _working = true;
      _cancelled = false;
      _needsSettings = false;
      _error = null;
      _fileName = file.name;
      _progress = const StudyImportAiProgress(
        stage: StudyImportAiStage.extracting,
        current: 0,
        total: 1,
        label: '正在读取文件…',
      );
    });
    try {
      final result = await _analyze(file, visionClient);
      if (!mounted || _cancelled) return;
      setState(
        () => _progress = const StudyImportAiProgress(
          stage: StudyImportAiStage.assembling,
          current: 1,
          total: 1,
          label: '正在校验整理结果…',
        ),
      );
      final plan = await widget.dataLayer.formats.prepare(
        result.bytes,
        sourceName: result.sourceName,
      );
      if (!mounted || _cancelled) return;
      if (result.warnings.isNotEmpty) {
        await _showWarnings(result.warnings);
        if (!mounted || _cancelled) return;
      }
      final imported = await Navigator.of(context).push<StudyImportResult>(
        MaterialPageRoute<StudyImportResult>(
          builder: (_) => KnowledgeImportPreviewPage(
            dataLayer: widget.dataLayer,
            plan: plan,
          ),
        ),
      );
      if (!mounted) return;
      if (imported != null) {
        Navigator.of(context).pop(imported);
        return;
      }
      setState(() {
        _working = false;
        _progress = null;
      });
    } on StudyImportAiException catch (error) {
      if (mounted && !_cancelled) _fail(error.message);
    } catch (error) {
      if (mounted && !_cancelled) {
        _fail('AI 整理失败：${_friendlyMessage(error)}');
      }
    }
  }

  Future<StudyImportAiOutput> _analyze(
    PickedStudyFile file,
    StudyAiVisionClient client,
  ) {
    void onProgress(StudyImportAiProgress progress) {
      if (mounted && !_cancelled) setState(() => _progress = progress);
    }

    bool isCancelled() => _cancelled || !mounted;

    switch (widget.target) {
      case StudyImportAiTarget.questionBank:
        return StudyImportAiService(
          configStore: widget.ai.store,
          client: client,
        ).analyzeFile(file, onProgress: onProgress, isCancelled: isCancelled);
      case StudyImportAiTarget.knowledgeBase:
        return StudyKbImportAiService(
          configStore: widget.ai.store,
          client: client,
        ).analyzeFile(file, onProgress: onProgress, isCancelled: isCancelled);
    }
  }

  void _cancel() {
    _cancelled = true;
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _working = false;
      _progress = null;
      _error = message;
      _needsSettings = false;
    });
  }

  void _openSettings() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StudyAiSettingsPage(dependencies: widget.ai),
        ),
      ),
    );
  }

  Future<void> _showWarnings(List<String> warnings) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('整理完成，有几点提示'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final warning in warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '• $warning',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.45,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('查看导入预览'),
            ),
          ],
        );
      },
    );
  }

  String _friendlyMessage(Object error) => studyFriendlyErrorMessage(error);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('AI 整理导入')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                _buildIntro(theme),
                if (_fileName != null) ...[
                  const SizedBox(height: 12),
                  _buildFileCard(theme),
                ],
                const SizedBox(height: 16),
                if (_working)
                  _buildProgress(theme)
                else if (_error != null)
                  _buildError(theme)
                else
                  _buildActions(theme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIntro(ThemeData theme) {
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.55,
    );
    final copy = _copy;
    final title = copy.introTitle;
    final description = copy.introDescription;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  size: 22,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '支持 PDF、Word 文档（.docx）、文本（.txt/.md）和图片（png/jpg/webp/bmp/gif）。',
              style: muted,
            ),
            const SizedBox(height: 6),
            Text(description, style: muted),
            const SizedBox(height: 6),
            Text('旧版 .doc 请先在 Word/WPS 里另存为 .docx。', style: muted),
          ],
        ),
      ),
    );
  }

  Widget _buildFileCard(ThemeData theme) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.attach_file_rounded),
        title: Text(_fileName ?? ''),
        subtitle: Text(_working ? '正在处理，请稍候' : '已选择的文件'),
      ),
    );
  }

  Widget _buildProgress(ThemeData theme) {
    final progress = _progress;
    final double? value = progress == null || progress.total <= 0
        ? null
        : progress.stage == StudyImportAiStage.extracting
        ? null
        : (progress.current / progress.total).clamp(0.0, 1.0).toDouble();
    final hint = _copy.progressHint;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    progress?.label ?? '正在处理…',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: value),
            const SizedBox(height: 12),
            Text(
              hint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                key: const ValueKey('study-ai-import-cancel'),
                onPressed: _cancel,
                child: const Text('取消'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActions(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('选择资料文件', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '选择后会立即开始识别；分析完成后先显示导入预览，不会直接写入。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('study-ai-import-pick'),
                onPressed: _pickAndRun,
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('选择文件并开始整理'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(ThemeData theme) {
    final colors = theme.colorScheme;
    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, color: colors.onErrorContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '无法完成 AI 整理',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              _error ?? '',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onErrorContainer,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (_needsSettings)
                  FilledButton.icon(
                    key: const ValueKey('study-ai-import-settings'),
                    onPressed: _openSettings,
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('打开 AI 设置'),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('study-ai-import-retry'),
                  onPressed: _pickAndRun,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重新选择文件'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}