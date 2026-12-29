import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_wizard_page.dart';
import 'package:saber/study/knowledge/knowledge_actions.dart';
import 'package:saber/study/notes/study_note_generate_dialog.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/questions/question_detail_page.dart';
import 'package:saber/study/questions/question_list_controller.dart';
import 'package:saber/study/widgets/study_delete_dialog.dart';
import 'package:study_core/study_core.dart';

String studyQuestionTypeLabel(StudyQuestionType type) {
  return switch (type) {
    StudyQuestionType.singleChoice => '单选题',
    StudyQuestionType.multipleChoice => '多选题',
    StudyQuestionType.trueFalse => '判断题',
    StudyQuestionType.fillBlank => '填空题',
    StudyQuestionType.shortAnswer => '简答题',
    StudyQuestionType.calculation => '计算题',
    StudyQuestionType.proof => '证明题',
    StudyQuestionType.application => '应用题',
    StudyQuestionType.other => '其他',
  };
}

/// Question-bank browser with grade/subject/paper/type filters and search.
class QuestionListPage extends StatefulWidget {
  const QuestionListPage({
    super.key,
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
  State<QuestionListPage> createState() => _QuestionListPageState();
}

class _QuestionListPageState extends State<QuestionListPage> {
  late final QuestionListController _controller;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  bool _importing = false;
  bool _exporting = false;
  bool _selectionMode = false;
  bool _deleting = false;
  final List<String> _selectedIds = [];

  @override
  void initState() {
    super.initState();
    _controller = QuestionListController(widget.dataLayer.repository);
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _controller.setQuery(value);
    });
  }

  void _clearSearchSilently() {
    _searchDebounce?.cancel();
    _searchController.clear();
  }

  void _clearFilters() {
    _clearSearchSilently();
    _controller.clearFilters();
    setState(() {});
  }

  Future<void> _showImportOptions() async {
    if (_importing) return;
    final choice = await showModalBottomSheet<_ImportChoice>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('study-import-json-option'),
              leading: const Icon(Icons.description_outlined),
              title: const Text('导入题库 JSON'),
              subtitle: const Text('选择已经整理好的题库 JSON 文件'),
              onTap: () => Navigator.of(sheetContext).pop(_ImportChoice.json),
            ),
            ListTile(
              key: const ValueKey('study-import-ai-option'),
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('从 PDF / 文档 / 图片 AI 整理'),
              subtitle: const Text('上传试卷或资料，由 AI 识别成题目后预览导入'),
              onTap: () => Navigator.of(sheetContext).pop(_ImportChoice.ai),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _ImportChoice.json:
        await _import();
      case _ImportChoice.ai:
        await _importWithAi();
    }
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final result = await startStudyImport(
        context,
        dataLayer: widget.dataLayer,
        files: widget.files,
      );
      if (!mounted || result == null) return;
      await _controller.load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(importResultMessage(result))));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importWithAi() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final result = await Navigator.of(context).push<StudyImportResult>(
        MaterialPageRoute<StudyImportResult>(
          builder: (_) => StudyImportWizardPage(
            dataLayer: widget.dataLayer,
            files: widget.files,
            ai: widget.ai,
          ),
        ),
      );
      if (!mounted || result == null) return;
      await _controller.load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(importResultMessage(result))));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    await exportStudyDocument(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
      type: StudyDocumentType.questionBank,
      onBusyChanged: (busy) {
        if (mounted) setState(() => _exporting = busy);
      },
    );
  }

  Future<void> _openDetail(Question question) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuestionDetailPage(
          dataLayer: widget.dataLayer,
          questionId: question.id,
          files: widget.files,
          ai: widget.ai,
        ),
      ),
    );
    if (mounted) await _controller.load();
  }

  void _enterSelectionMode() {
    setState(() {
      _selectionMode = true;
      _selectedIds.clear();
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelected(Question question) {
    setState(() {
      if (!_selectedIds.remove(question.id)) _selectedIds.add(question.id);
    });
  }

  void _selectAllVisible() {
    setState(() {
      for (final question in _controller.visibleQuestions) {
        if (!_selectedIds.contains(question.id)) _selectedIds.add(question.id);
      }
    });
  }

  Future<void> _generateNoteFromSelection() async {
    if (_selectedIds.isEmpty) return;
    final refs = [
      for (final id in _selectedIds)
        StudyNoteReference(itemType: StudyNoteItemType.question, itemId: id),
    ];
    final options = await showStudyNoteGenerateDialog(
      context,
      itemCount: refs.length,
      hasQuestions: true,
    );
    if (options == null || !mounted) return;
    try {
      final generated =
          await (widget.noteGenerator ?? const StudyNoteGenerator())
              .generateNote(
                context: context,
                repository: widget.dataLayer.repository,
                items: refs,
                title: options.title,
                includeAnswers: options.includeAnswers,
              );
      if (!mounted) return;
      _exitSelectionMode();
      final failed = generated.failedFormulas.length;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              failed == 0
                  ? '已生成学习笔记（${generated.itemCount} 项，${generated.pageCount} 页），正在打开编辑…'
                  : '已生成学习笔记，但有 $failed 个公式渲染失败，已保留 LaTeX 源码。',
            ),
          ),
        );
      await context.push(RoutePaths.editFilePath(generated.notePath));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('生成学习笔记失败：$error')));
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty || _deleting) return;
    final count = _selectedIds.length;
    final confirmed = await showStudyDeleteConfirmDialog(
      context,
      itemLabel: '题目',
      count: count,
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      final deleted = await widget.dataLayer.repository.deleteQuestions(
        List<String>.of(_selectedIds),
      );
      if (!mounted) return;
      setState(() => _deleting = false);
      _exitSelectionMode();
      await _controller.load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已删除 $deleted 道题目')));
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('删除题目失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_selectionMode ? '选择题（${_selectedIds.length}）' : '题库'),
        leading: _selectionMode
            ? IconButton(
                key: const ValueKey('study-question-selection-close'),
                tooltip: '退出选择',
                onPressed: _exitSelectionMode,
                icon: const Icon(Icons.close_rounded),
              )
            : null,
        actions: _selectionMode
            ? [
                TextButton(
                  key: const ValueKey('study-question-select-all'),
                  onPressed: _selectAllVisible,
                  child: const Text('全选当前'),
                ),
                TextButton(
                  key: const ValueKey('study-question-selection-cancel'),
                  onPressed: _exitSelectionMode,
                  child: const Text('取消'),
                ),
              ]
            : [
                IconButton(
                  key: const ValueKey('study-question-select-note'),
                  tooltip: '多选（生成笔记/删除）',
                  onPressed: _enterSelectionMode,
                  icon: const Icon(Icons.note_add_outlined),
                ),
                IconButton(
                  key: const ValueKey('study-question-import'),
                  tooltip: '导入题库',
                  onPressed: _importing || _exporting
                      ? null
                      : _showImportOptions,
                  icon: const Icon(Icons.file_upload_outlined),
                ),
                IconButton(
                  key: const ValueKey('study-question-export'),
                  tooltip: '导出题库 JSON',
                  onPressed: _importing || _exporting ? null : _export,
                  icon: const Icon(Icons.file_download_outlined),
                ),
              ],
      ),
      bottomNavigationBar: _selectionMode
          ? SafeArea(
              top: false,
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '已选 ${_selectedIds.length} 道题目',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            key: const ValueKey(
                              'study-question-selection-clear',
                            ),
                            onPressed: _selectedIds.isEmpty || _deleting
                                ? null
                                : () => setState(_selectedIds.clear),
                            child: const Text('清空'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const ValueKey(
                                'study-question-selection-delete',
                              ),
                              onPressed: _selectedIds.isEmpty || _deleting
                                  ? null
                                  : _deleteSelected,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Theme.of(context)
                                    .colorScheme
                                    .error,
                              ),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                              ),
                              label: const Text('删除选中'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              key: const ValueKey(
                                'study-question-generate-note',
                              ),
                              onPressed: _selectedIds.isEmpty || _deleting
                                  ? null
                                  : _generateNoteFromSelection,
                              icon: const Icon(
                                Icons.note_add_outlined,
                                size: 19,
                              ),
                              label: const Text('生成笔记'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: Column(
          children: [
            if (_importing || _exporting) const LinearProgressIndicator(),
            Expanded(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => _buildBody(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final controller = _controller;
    if (controller.loading && controller.allQuestions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.error != null && controller.allQuestions.isEmpty) {
      return _QuestionLoadError(
        error: controller.error!,
        onRetry: () => unawaited(controller.load()),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Column(
            children: [
              _buildFilterBar(context),
              _buildCountRow(context),
              Expanded(child: _buildList(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final controller = _controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('study-question-search'),
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: '搜索题干、选项、解析、题型或题目 ID',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清除搜索',
                    onPressed: () {
                      _clearSearchSilently();
                      controller.setQuery('');
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 13,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 144,
              child: _ChoiceDropdown<String>(
                key: const ValueKey('study-question-grade-filter'),
                label: '年级',
                allLabel: '全部年级',
                value: controller.grade,
                options: [
                  for (final grade in controller.grades) (grade, grade),
                ],
                onChanged: controller.setGrade,
              ),
            ),
            SizedBox(
              width: 144,
              child: _ChoiceDropdown<String>(
                key: const ValueKey('study-question-subject-filter'),
                label: '学科',
                allLabel: '全部学科',
                value: controller.subject,
                options: [
                  for (final subject in controller.subjects) (subject, subject),
                ],
                onChanged: controller.setSubject,
              ),
            ),
            SizedBox(
              width: 216,
              child: _ChoiceDropdown<String>(
                key: const ValueKey('study-question-paper-filter'),
                label: '试卷',
                allLabel: '全部试卷',
                value: controller.paperId,
                options: [
                  for (final paper in controller.papers)
                    (paper.id, paper.title),
                ],
                onChanged: controller.setPaperId,
              ),
            ),
            SizedBox(
              width: 152,
              child: _ChoiceDropdown<StudyQuestionType>(
                key: const ValueKey('study-question-type-filter'),
                label: '题型',
                allLabel: '全部题型',
                value: controller.questionType,
                options: [
                  for (final type in controller.questionTypes)
                    (type, studyQuestionTypeLabel(type)),
                ],
                onChanged: controller.setQuestionType,
              ),
            ),
            if (controller.hasActiveFilters)
              TextButton.icon(
                key: const ValueKey('study-question-clear-filters'),
                onPressed: _clearFilters,
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('清除筛选'),
              ),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildCountRow(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    final text = controller.hasActiveFilters
        ? '找到 ${controller.filteredCount} 道题目（共 ${controller.totalCount} 道）'
        : '共 ${controller.totalCount} 道题目';
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              key: const ValueKey('study-question-result-count'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (controller.loading && controller.allQuestions.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final questions = _controller.visibleQuestions;
    if (questions.isEmpty) {
      return _QuestionEmptyState(
        hasAnyQuestions: _controller.allQuestions.isNotEmpty,
        hasActiveFilters: _controller.hasActiveFilters,
        onImport: _showImportOptions,
        onClearFilters: _clearFilters,
      );
    }
    return ListView.builder(
      key: const PageStorageKey('study-question-list'),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: questions.length,
      itemBuilder: (context, index) {
        final question = questions[index];
        return _QuestionTile(
          key: ValueKey('study-question-${question.id}'),
          question: question,
          paper: _controller.paperForQuestion(question),
          hasAiExplanation: _controller.hasAiExplanation(question),
          selected: _selectionMode ? _selectedIds.contains(question.id) : null,
          onTap: _selectionMode
              ? () => _toggleSelected(question)
              : () => _openDetail(question),
        );
      },
    );
  }
}

class _ChoiceDropdown<T> extends StatelessWidget {
  const _ChoiceDropdown({
    super.key,
    required this.label,
    required this.allLabel,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  static final Object _all = Object();

  final String label;
  final String allLabel;
  final T? value;
  final List<(T, String)> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        isDense: true,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<Object>(
          value: value ?? _all,
          isExpanded: true,
          isDense: true,
          items: [
            DropdownMenuItem<Object>(value: _all, child: Text(allLabel)),
            for (final option in options)
              DropdownMenuItem<Object>(
                value: option.$1 as Object,
                child: Text(option.$2, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (selected) {
            onChanged(selected == _all ? null : selected as T?);
          },
        ),
      ),
    );
  }
}

class _QuestionTile extends StatelessWidget {
  const _QuestionTile({
    super.key,
    required this.question,
    required this.paper,
    required this.hasAiExplanation,
    required this.onTap,
    this.selected,
  });

  final Question question;
  final QuestionPaper? paper;
  final bool hasAiExplanation;
  final VoidCallback onTap;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final orderLabel = question.order == null ? '' : '第 ${question.order} 题 · ';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (selected != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: Checkbox(
                          value: selected,
                          onChanged: (_) => onTap(),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      '$orderLabel${studyQuestionTypeLabel(question.type)}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (hasAiExplanation) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.tertiaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 13,
                            color: colors.onTertiaryContainer,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '已有 AI 解析',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onTertiaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                question.stem,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    Icons.description_outlined,
                    size: 15,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      paper == null
                          ? '未知试卷'
                          : '${paper!.title} · ${paper!.grade} · ${paper!.subject}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '#${question.id}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionEmptyState extends StatelessWidget {
  const _QuestionEmptyState({
    required this.hasAnyQuestions,
    required this.hasActiveFilters,
    required this.onImport,
    required this.onClearFilters,
  });

  final bool hasAnyQuestions;
  final bool hasActiveFilters;
  final VoidCallback onImport;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredEmpty = hasAnyQuestions && hasActiveFilters;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                filteredEmpty ? Icons.search_off_rounded : Icons.quiz_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 14),
              Text(
                filteredEmpty ? '没有匹配的题目' : '还没有题目',
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                filteredEmpty
                    ? '试试更换关键词，或清除当前筛选条件。'
                    : '可以导入整理好的题库 JSON，也可以上传 PDF、Word 文档或图片，由 AI 识别成题目后预览导入。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              if (filteredEmpty)
                OutlinedButton.icon(
                  key: const ValueKey('study-question-empty-clear'),
                  onPressed: onClearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: const Text('清除筛选'),
                )
              else
                FilledButton.icon(
                  key: const ValueKey('study-question-empty-import'),
                  onPressed: onImport,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: const Text('导入题库'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionLoadError extends StatelessWidget {
  const _QuestionLoadError({required this.error, required this.onRetry});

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
            Text('题库暂时无法打开', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Text(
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

enum _ImportChoice { json, ai }
