import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_menu.dart';
import 'package:saber/study/knowledge/knowledge_actions.dart';
import 'package:saber/study/notes/study_note_generate_dialog.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/questions/question_detail_page.dart';
import 'package:saber/study/questions/question_label.dart';
import 'package:saber/study/questions/question_list_controller.dart';
import 'package:saber/study/questions/question_tile.dart';
import 'package:saber/study/widgets/study_delete_dialog.dart';
import 'package:saber/study/widgets/study_filter_dropdown.dart';
import 'package:saber/study/widgets/study_list_states.dart';
import 'package:saber/study/widgets/study_snack.dart';
import 'package:study_core/study_core.dart';

export 'package:saber/study/questions/question_label.dart'
    show studyQuestionTypeLabel;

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
    final choice = await showStudyImportMenu(
      context,
      type: StudyDocumentType.questionBank,
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case StudyImportMenuChoice.json:
        await _import();
      case StudyImportMenuChoice.ai:
        await _importWithAi();
    }
  }

  Future<StudyImportResult?> _runImport(
    Future<StudyImportResult?> Function() action,
  ) async {
    if (_importing) return null;
    setState(() => _importing = true);
    try {
      final result = await action();
      if (!mounted || result == null) return null;
      await _controller.load();
      if (!mounted) return result;
      showStudySnack(context, importResultMessage(result));
      return result;
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<StudyImportResult?> _import() => _runImport(
    () => startStudyImport(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
    ),
  );

  Future<StudyImportResult?> _importWithAi() => _runImport(
    () => runStudyImportWithAi(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
      ai: widget.ai,
      type: StudyDocumentType.questionBank,
    ),
  );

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
      showStudySnack(
        context,
        failed == 0
            ? '已生成学习笔记（${generated.itemCount} 项，${generated.pageCount} 页），正在打开编辑…'
            : '已生成学习笔记，但有 $failed 个公式渲染失败，已保留 LaTeX 源码。',
      );
      await context.push(RoutePaths.editFilePath(generated.notePath));
    } catch (error) {
      if (!mounted) return;
      showStudySnack(context, '生成学习笔记失败：$error');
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
      showStudySnack(context, '已删除 $deleted 道题目');
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showStudySnack(context, '删除题目失败：$error');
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
      return StudyLoadErrorState(
        error: controller.error!,
        title: '题库暂时无法打开',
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
              child: StudyFilterDropdown<String>(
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
              child: StudyFilterDropdown<String>(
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
              child: StudyFilterDropdown<String>(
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
              child: StudyFilterDropdown<StudyQuestionType>(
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
      return StudyEmptyState(
        hasAnyItems: _controller.allQuestions.isNotEmpty,
        hasActiveFilters: _controller.hasActiveFilters,
        emptyIcon: Icons.quiz_outlined,
        emptyTitle: '还没有题目',
        filteredEmptyTitle: '没有匹配的题目',
        emptyDescription:
            '可以导入整理好的题库 JSON，也可以上传 PDF、Word 文档或图片，由 AI 识别成题目后预览导入。',
        importButtonKey: const ValueKey('study-question-empty-import'),
        importButtonLabel: '导入题库',
        clearButtonKey: const ValueKey('study-question-empty-clear'),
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
        return QuestionTile(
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
