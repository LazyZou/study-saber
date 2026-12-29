import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/ai/study_ai_settings_page.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_wizard_page.dart';
import 'package:saber/study/knowledge/knowledge_actions.dart';
import 'package:saber/study/knowledge/knowledge_list_page.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/notes/study_note_picker_controller.dart';
import 'package:saber/study/notes/study_note_picker_page.dart';
import 'package:saber/study/questions/question_list_page.dart';
import 'package:study_core/study_core.dart'
    show StudyDocumentType, StudyImportResult;

/// Study-library landing page for the knowledge base, question bank and AI
/// settings. Original Saber notes/PDF/sync remain reachable elsewhere.
class StudyHomePage extends StatefulWidget {
  const StudyHomePage({
    super.key,
    this.dataLayer,
    this.files,
    this.ai,
    this.noteGenerator,
  });

  /// Optional injection for widget tests; production opens `study.db` lazily.
  final StudyDataLayer? dataLayer;
  final StudyFileService? files;
  final StudyAiDependencies? ai;
  final StudyNoteGenerator? noteGenerator;

  @override
  State<StudyHomePage> createState() => _StudyHomePageState();
}

class _StudyHomePageState extends State<StudyHomePage> {
  late final StudyFileService _files;
  late final StudyAiDependencies _ai;
  late Future<StudyDataLayer> _layerFuture;
  StudyDataLayer? _openedLayer;
  bool _ownsLayer = false;

  @override
  void initState() {
    super.initState();
    _files = widget.files ?? const StudyFileService();
    _ai = widget.ai ?? StudyAiDependencies.production();
    _prepareLayer();
  }

  void _prepareLayer() {
    final injected = widget.dataLayer;
    if (injected != null) {
      _ownsLayer = false;
      _openedLayer = injected;
      _layerFuture = Future<StudyDataLayer>.value(injected);
    } else {
      _ownsLayer = true;
      _layerFuture = _openDefaultLayer();
    }
  }

  Future<StudyDataLayer> _openDefaultLayer() async {
    final layer = await StudyDataLayer.openDefault();
    if (!mounted) {
      await layer.close();
      return layer;
    }
    _openedLayer = layer;
    return layer;
  }

  void _retryOpening() {
    setState(() {
      _openedLayer = null;
      _prepareLayer();
    });
  }

  @override
  void dispose() {
    if (_ownsLayer && _openedLayer != null) {
      unawaited(_openedLayer!.close());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('学习库')),
      body: SafeArea(
        child: FutureBuilder<StudyDataLayer>(
          future: _layerFuture,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return _HomeLoadError(
                error: snapshot.error!,
                onRetry: _retryOpening,
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return _StudyHomeContent(
              dataLayer: snapshot.data!,
              files: _files,
              ai: _ai,
              noteGenerator: widget.noteGenerator,
            );
          },
        ),
      ),
    );
  }
}

class _StudyHomeContent extends StatefulWidget {
  const _StudyHomeContent({
    required this.dataLayer,
    required this.files,
    required this.ai,
    this.noteGenerator,
  });

  final StudyDataLayer dataLayer;
  final StudyFileService files;
  final StudyAiDependencies ai;
  final StudyNoteGenerator? noteGenerator;

  @override
  State<_StudyHomeContent> createState() => _StudyHomeContentState();
}

class _StudyHomeContentState extends State<_StudyHomeContent> {
  int? _knowledgeCount;
  int? _questionCount;
  Object? _countError;
  bool _loadingCounts = true;
  bool _importing = false;
  bool _exporting = false;

  bool get _busy => _importing || _exporting;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshCounts());
  }

  Future<void> _refreshCounts() async {
    if (mounted) {
      setState(() {
        _loadingCounts = true;
        _countError = null;
      });
    }
    try {
      final results = await Future.wait<int>([
        widget.dataLayer.repository.countKnowledgePoints(),
        widget.dataLayer.repository.countQuestions(),
      ]);
      if (!mounted) return;
      setState(() {
        _knowledgeCount = results[0];
        _questionCount = results[1];
        _loadingCounts = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _countError = error;
        _loadingCounts = false;
      });
    }
  }

  Future<void> _openKnowledgeBase() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KnowledgeListPage(
          dataLayer: widget.dataLayer,
          files: widget.files,
          ai: widget.ai,
        ),
      ),
    );
    if (mounted) await _refreshCounts();
  }

  Future<void> _openQuestionBank() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuestionListPage(
          dataLayer: widget.dataLayer,
          files: widget.files,
          ai: widget.ai,
        ),
      ),
    );
    if (mounted) await _refreshCounts();
  }

  Future<void> _openAiSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudyAiSettingsPage(dependencies: widget.ai),
      ),
    );
  }

  Future<void> _generateNoteFromPicker() async {
    if (_busy) return;
    final selection = await Navigator.of(context)
        .push<StudyNotePickerSelection>(
          MaterialPageRoute(
            builder: (_) => StudyNoteReferencePickerPage(
              repository: widget.dataLayer.repository,
              showTitleField: true,
              confirmLabel: '生成笔记',
            ),
          ),
        );
    if (selection == null || !mounted) return;
    try {
      final generated =
          await (widget.noteGenerator ?? const StudyNoteGenerator())
              .generateNote(
                context: context,
                repository: widget.dataLayer.repository,
                items: selection.items,
                title: selection.title,
                includeAnswers: selection.includeAnswers,
              );
      if (!mounted) return;
      final failed = generated.failedFormulas.length;
      final message = failed == 0
          ? '已生成学习笔记（${generated.itemCount} 项，${generated.pageCount} 页），正在打开编辑…'
          : '已生成学习笔记，但有 $failed 个公式渲染失败，已保留可编辑的 LaTeX 源码。';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      await context.push(RoutePaths.editFilePath(generated.notePath));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('生成学习笔记失败：$error')));
    }
  }

  Future<void> _showImportOptions(StudyDocumentType type) async {
    if (_busy) return;
    final isKnowledgeBase = type == StudyDocumentType.knowledgeBase;
    final choice = await showModalBottomSheet<_HomeImportChoice>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('study-home-import-json-option'),
              leading: const Icon(Icons.description_outlined),
              title: Text(isKnowledgeBase ? '导入知识库 JSON' : '导入题库 JSON'),
              subtitle: Text(
                isKnowledgeBase
                    ? '选择已经整理好的知识库 JSON 文件'
                    : '选择已经整理好的题库 JSON 文件',
              ),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_HomeImportChoice.json),
            ),
            ListTile(
              key: const ValueKey('study-home-import-ai-option'),
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('从 PDF / 文档 / 图片 AI 整理'),
              subtitle: Text(
                isKnowledgeBase
                    ? '上传教材、讲义或笔记，由 AI 整理成知识点后预览导入'
                    : '上传试卷或资料，由 AI 识别成题目后预览导入',
              ),
              onTap: () => Navigator.of(sheetContext).pop(_HomeImportChoice.ai),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _HomeImportChoice.json:
        await _importStudyJson();
      case _HomeImportChoice.ai:
        await _importStudyWithAi(type);
    }
  }

  Future<void> _importStudyJson() async {
    if (_busy) return;
    setState(() => _importing = true);
    try {
      final result = await startStudyImport(
        context,
        dataLayer: widget.dataLayer,
        files: widget.files,
      );
      if (!mounted || result == null) return;
      await _refreshCounts();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(importResultMessage(result))));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importStudyWithAi(StudyDocumentType type) async {
    if (_busy) return;
    setState(() => _importing = true);
    try {
      final result = await Navigator.of(context).push<StudyImportResult>(
        MaterialPageRoute<StudyImportResult>(
          builder: (_) => StudyImportWizardPage(
            dataLayer: widget.dataLayer,
            files: widget.files,
            ai: widget.ai,
            target: type == StudyDocumentType.knowledgeBase
                ? StudyImportAiTarget.knowledgeBase
                : StudyImportAiTarget.questionBank,
          ),
        ),
      );
      if (!mounted || result == null) return;
      await _refreshCounts();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(importResultMessage(result))));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _export(StudyDocumentType type) async {
    if (_busy) return;
    await exportStudyDocument(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
      type: type,
      onBusyChanged: (busy) {
        if (mounted) setState(() => _exporting = busy);
      },
    );
  }

  String get _knowledgeCountText {
    if (_countError != null) return '读取知识点数量失败';
    if (_loadingCounts && _knowledgeCount == null) return '正在读取本地知识点…';
    return '本地已保存 ${_knowledgeCount ?? 0} 个知识点';
  }

  String get _questionCountText {
    if (_countError != null) return '读取题目数量失败';
    if (_loadingCounts && _questionCount == null) return '正在读取本地题目…';
    return '本地已保存 ${_questionCount ?? 0} 道题目';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 25,
                        backgroundColor: colors.primaryContainer,
                        child: Icon(
                          Icons.auto_stories_rounded,
                          color: colors.onPrimaryContainer,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '我的学习库',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '本地优先的教材知识点、试卷题库与 AI 解析助手；'
                              '资料保存在本机，可随时导入或导出 JSON。',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _FeatureCard(
                    key: const ValueKey('study-knowledge-card'),
                    icon: Icons.menu_book_rounded,
                    title: '知识库',
                    subtitle: _knowledgeCountText,
                    subtitleKey: const ValueKey('study-knowledge-count'),
                    description:
                        '按年级、学科和章节浏览知识点，支持标题、关键词、摘要与正文搜索；'
                        '详情页渲染 Markdown 与 LaTeX。支持导入知识库 JSON，或上传 PDF、'
                        'Word 文档、图片让 AI 整理成知识点，预览确认后入库。',
                    onRefresh: _countError != null ? _refreshCounts : null,
                    actions: [
                      FilledButton.icon(
                        key: const ValueKey('study-open-knowledge'),
                        onPressed: _busy ? null : _openKnowledgeBase,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: const Text('进入知识库'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('study-home-import'),
                        onPressed: _busy
                            ? null
                            : () => _showImportOptions(
                                StudyDocumentType.knowledgeBase,
                              ),
                        icon: const Icon(Icons.file_upload_outlined, size: 19),
                        label: const Text('导入知识库'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('study-home-export'),
                        onPressed: _busy
                            ? null
                            : () => _export(StudyDocumentType.knowledgeBase),
                        icon: const Icon(
                          Icons.file_download_outlined,
                          size: 19,
                        ),
                        label: const Text('导出知识库 JSON'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _FeatureCard(
                    key: const ValueKey('study-question-card'),
                    icon: Icons.quiz_rounded,
                    title: '题库',
                    subtitle: _questionCountText,
                    subtitleKey: const ValueKey('study-question-count'),
                    description:
                        '按年级、学科、试卷与题型筛选题目，搜索题干和选项；查看题干、选项与附件图，'
                        '答案可按需显示或隐藏，原答案/原解析与 AI 内容分区展示，并支持手动和 AI 知识点关联。'
                        '支持导入题库 JSON，或上传试卷、资料让 AI 识别成题目后预览导入。',
                    onRefresh: _countError != null ? _refreshCounts : null,
                    actions: [
                      FilledButton.icon(
                        key: const ValueKey('study-open-questions'),
                        onPressed: _busy ? null : _openQuestionBank,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: const Text('进入题库'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('study-import-question-bank'),
                        onPressed: _busy
                            ? null
                            : () =>
                                  _showImportOptions(StudyDocumentType.questionBank),
                        icon: const Icon(Icons.file_upload_outlined, size: 19),
                        label: const Text('导入题库'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('study-export-question-bank'),
                        onPressed: _busy
                            ? null
                            : () => _export(StudyDocumentType.questionBank),
                        icon: const Icon(
                          Icons.file_download_outlined,
                          size: 19,
                        ),
                        label: const Text('导出题库 JSON'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _FeatureCard(
                    key: const ValueKey('study-ai-card'),
                    icon: Icons.auto_awesome_rounded,
                    title: 'AI 设置',
                    subtitle: 'OpenAI 兼容接口 · 本地服务可留空 API Key',
                    description:
                        '配置 Base URL、模型名称和 API Key，并可测试连接。'
                        'API Key 保存在系统安全存储。',
                    actions: [
                      FilledButton.tonalIcon(
                        key: const ValueKey('study-open-ai-settings'),
                        onPressed: _openAiSettings,
                        icon: const Icon(Icons.tune_rounded),
                        label: const Text('配置 AI'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _FeatureCard(
                    key: const ValueKey('study-notes-card'),
                    icon: Icons.edit_note_rounded,
                    title: '学习笔记',
                    subtitle: '把学习库内容变成可编辑的 Saber 笔记',
                    description:
                        '可同时混合选择多个知识点和题目，生成一份可直接编辑的笔记；'
                        '也可在已有笔记的菜单中选择“插入学习库引用”。题目默认包含原答案与原解析，'
                        '公式以图片嵌入，其余文字可编辑；关联关系保存在本地学习库数据库。',
                    actions: [
                      FilledButton.icon(
                        key: const ValueKey('study-generate-note'),
                        onPressed: _busy ? null : _generateNoteFromPicker,
                        icon: const Icon(Icons.note_add_outlined, size: 19),
                        label: const Text('选择内容生成笔记'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            '学习库使用独立的本地 SQLite 数据库，不修改 Saber 的手写笔记格式；'
                            '不会自动上传数据，也不会自动调用 AI。AI 设置与内容不写入手写笔记或题库导出 JSON。',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.actions,
    this.subtitleKey,
    this.onRefresh,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String description;
  final List<Widget> actions;
  final Key? subtitleKey;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: colors.onPrimaryContainer, size: 27),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        key: subtitleKey,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onRefresh != null)
                  IconButton(
                    tooltip: '重试读取数量',
                    onPressed: onRefresh,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeLoadError extends StatelessWidget {
  const _HomeLoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 52,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text('学习库暂时无法打开', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SelectableText(
                '$error',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _HomeImportChoice { json, ai }
