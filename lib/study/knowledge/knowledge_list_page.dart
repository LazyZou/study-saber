import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_menu.dart';
import 'package:saber/study/knowledge/knowledge_actions.dart';
import 'package:saber/study/knowledge/knowledge_chapter_sheet.dart';
import 'package:saber/study/knowledge/knowledge_chapter_tree.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/knowledge/knowledge_list_controller.dart';
import 'package:saber/study/knowledge/knowledge_tile.dart';
import 'package:saber/study/notes/study_note_generate_dialog.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/widgets/study_delete_dialog.dart';
import 'package:saber/study/widgets/study_filter_dropdown.dart';
import 'package:saber/study/widgets/study_list_states.dart';
import 'package:saber/study/widgets/study_snack.dart';
import 'package:study_core/study_core.dart';

/// Knowledge-base browser: search, grade/subject filters, chapter tree and
/// paged/lazy list rendering. Import and export actions live in the app bar.
class KnowledgeListPage extends StatefulWidget {
  const KnowledgeListPage({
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
  State<KnowledgeListPage> createState() => _KnowledgeListPageState();
}

class _KnowledgeListPageState extends State<KnowledgeListPage> {
  late final KnowledgeListController _controller;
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
    _controller = KnowledgeListController(widget.dataLayer.repository);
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

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _controller.setQuery('');
    setState(() {});
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _controller.clearFilters();
    setState(() {});
  }

  Future<void> _showImportOptions() async {
    if (_importing) return;
    final choice = await showStudyImportMenu(
      context,
      type: StudyDocumentType.knowledgeBase,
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

  Future<void> _import() => _runImport(
    () => startStudyImport(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
    ),
  );

  Future<void> _importWithAi() => _runImport(
    () => runStudyImportWithAi(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
      ai: widget.ai,
      type: StudyDocumentType.knowledgeBase,
    ),
  );

  Future<void> _export() async {
    if (_exporting) return;
    await exportStudyDocument(
      context,
      dataLayer: widget.dataLayer,
      files: widget.files,
      type: StudyDocumentType.knowledgeBase,
      onBusyChanged: (busy) {
        if (mounted) setState(() => _exporting = busy);
      },
    );
  }

  Future<void> _openDetail(KnowledgePoint point) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KnowledgeDetailPage(
          dataLayer: widget.dataLayer,
          knowledgePoint: point,
        ),
      ),
    );
    if (mounted) await _controller.load();
  }

  Future<void> _toggleKey(KnowledgePoint point) async {
    try {
      final marked = await _controller.toggleKey(point.id);
      if (!mounted) return;
      showStudySnack(context, marked ? '已标记为重点' : '已取消重点标记');
    } catch (error) {
      if (!mounted) return;
      showStudySnack(context, '更新重点标记失败：$error');
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty || _deleting) return;
    final count = _selectedIds.length;
    final confirmed = await showStudyDeleteConfirmDialog(
      context,
      itemLabel: '知识点',
      count: count,
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      final deleted = await widget.dataLayer.repository.deleteKnowledgePoints(
        List<String>.of(_selectedIds),
      );
      if (!mounted) return;
      setState(() => _deleting = false);
      _exitSelectionMode();
      await _controller.load();
      if (!mounted) return;
      showStudySnack(context, '已删除 $deleted 个知识点');
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showStudySnack(context, '删除知识点失败：$error');
    }
  }

  Future<void> _openDifficultyDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('按难度筛选'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var level = 1; level <= 5; level++)
                  CheckboxListTile(
                    key: ValueKey('study-difficulty-option-$level'),
                    value: _controller.selectedDifficulties.contains(level),
                    onChanged: (_) => setDialogState(
                      () => _controller.toggleDifficulty(level),
                    ),
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text('$level 级'),
                  ),
                CheckboxListTile(
                  key: const ValueKey('study-difficulty-option-unmarked'),
                  value: _controller.includeUnmarkedDifficulty,
                  onChanged: (value) => setDialogState(
                    () => _controller.setIncludeUnmarkedDifficulty(
                      value ?? false,
                    ),
                  ),
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('未标记难度'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('study-difficulty-clear'),
              onPressed: () =>
                  setDialogState(_controller.clearDifficultyFilter),
              child: const Text('清除难度'),
            ),
            FilledButton(
              key: const ValueKey('study-difficulty-done'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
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

  void _toggleSelected(KnowledgePoint point) {
    setState(() {
      if (!_selectedIds.remove(point.id)) _selectedIds.add(point.id);
    });
  }

  void _selectAllVisible() {
    setState(() {
      for (final point in _controller.visiblePoints) {
        if (!_selectedIds.contains(point.id)) _selectedIds.add(point.id);
      }
    });
  }

  Future<void> _generateNoteFromSelection() async {
    if (_selectedIds.isEmpty) return;
    final refs = [
      for (final id in _selectedIds)
        StudyNoteReference(
          itemType: StudyNoteItemType.knowledgePoint,
          itemId: id,
        ),
    ];
    final options = await showStudyNoteGenerateDialog(
      context,
      itemCount: refs.length,
      hasQuestions: false,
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
                includeAnswers: false,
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

  Future<void> _showChapterSheet() =>
      showKnowledgeChapterSheet(context, controller: _controller);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_selectionMode ? '选择知识点（${_selectedIds.length}）' : '知识库'),
        leading: _selectionMode
            ? IconButton(
                key: const ValueKey('study-knowledge-selection-close'),
                tooltip: '退出选择',
                onPressed: _exitSelectionMode,
                icon: const Icon(Icons.close_rounded),
              )
            : null,
        actions: _selectionMode
            ? [
                TextButton(
                  key: const ValueKey('study-knowledge-select-all'),
                  onPressed: _selectAllVisible,
                  child: const Text('全选当前'),
                ),
                TextButton(
                  key: const ValueKey('study-knowledge-selection-cancel'),
                  onPressed: _exitSelectionMode,
                  child: const Text('取消'),
                ),
              ]
            : [
                IconButton(
                  key: const ValueKey('study-knowledge-select-note'),
                  tooltip: '多选（生成笔记/删除）',
                  onPressed: _enterSelectionMode,
                  icon: const Icon(Icons.note_add_outlined),
                ),
                IconButton(
                  key: const ValueKey('study-knowledge-import'),
                  tooltip: '导入知识库（JSON / AI 整理）',
                  onPressed: _importing || _exporting
                      ? null
                      : _showImportOptions,
                  icon: const Icon(Icons.file_upload_outlined),
                ),
                IconButton(
                  key: const ValueKey('study-knowledge-export'),
                  tooltip: '导出知识库 JSON',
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
                              '已选 ${_selectedIds.length} 个知识点',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          TextButton(
                            key: const ValueKey(
                              'study-knowledge-selection-clear',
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
                                'study-knowledge-selection-delete',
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
                                'study-knowledge-generate-note',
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
    if (controller.loading && controller.allPoints.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.error != null && controller.allPoints.isEmpty) {
      return StudyLoadErrorState(
        error: controller.error!,
        title: '知识库暂时无法打开',
        retryButtonKey: const ValueKey('study-retry-load'),
        onRetry: () => unawaited(controller.load()),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final mainColumn = Column(
          children: [
            _buildFilterBar(context, showChapterButton: !wide),
            _buildCountRow(context),
            Expanded(child: _buildList(context)),
          ],
        );
        if (!wide) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: mainColumn,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 264,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.account_tree_outlined,
                              size: 19,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '章节目录',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: KnowledgeChapterTree(
                          chapters: controller.chapters,
                          totalCount: controller.baseCount,
                          uncategorizedCount: controller.uncategorizedCount,
                          selectedPath: controller.selectedChapterPath,
                          onSelected: controller.setChapterPath,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(child: mainColumn),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterBar(
    BuildContext context, {
    required bool showChapterButton,
  }) {
    final controller = _controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('study-knowledge-search'),
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: '搜索标题、关键词、摘要或正文',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清除搜索',
                    onPressed: _clearSearch,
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
              width: 152,
              child: StudyFilterDropdown<String>(
                key: const ValueKey('study-grade-filter'),
                label: '年级',
                allLabel: '全部年级',
                value: controller.grade,
                options: [for (final grade in controller.grades) (grade, grade)],
                onChanged: controller.setGrade,
              ),
            ),
            SizedBox(
              width: 152,
              child: StudyFilterDropdown<String>(
                key: const ValueKey('study-subject-filter'),
                label: '学科',
                allLabel: '全部学科',
                value: controller.subject,
                options: [
                  for (final subject in controller.subjects) (subject, subject),
                ],
                onChanged: controller.setSubject,
              ),
            ),
            if (showChapterButton)
              OutlinedButton.icon(
                key: const ValueKey('study-chapter-picker'),
                onPressed: _showChapterSheet,
                icon: const Icon(Icons.account_tree_outlined, size: 18),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text(
                    '章节：${controller.chapterLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            OutlinedButton.icon(
              key: const ValueKey('study-difficulty-filter'),
              onPressed: _openDifficultyDialog,
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Text(
                  '难度：${controller.difficultyLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            FilterChip(
              key: const ValueKey('study-key-filter'),
              selected: controller.onlyKey,
              onSelected: controller.hasKeyError ? null : controller.setOnlyKey,
              avatar: Icon(
                controller.onlyKey
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                size: 18,
                color: controller.onlyKey ? Colors.amber.shade700 : null,
              ),
              label: const Text('只看重点'),
            ),
            if (controller.hasActiveFilters)
              TextButton.icon(
                key: const ValueKey('study-clear-filters'),
                onPressed: _clearFilters,
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('清除筛选'),
              ),
          ],
        ),
        if (controller.hasKeyError)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 6),
                const Expanded(child: Text('重点标记读取失败，可重试加载。')),
                TextButton(
                  key: const ValueKey('study-retry-keys'),
                  onPressed: () => unawaited(controller.load()),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildCountRow(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    final text = controller.hasActiveFilters
        ? '找到 ${controller.filteredCount} 个知识点（共 ${controller.totalCount} 个）'
        : '共 ${controller.totalCount} 个知识点';
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              key: const ValueKey('study-result-count'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (controller.loading && controller.allPoints.isNotEmpty)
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
    final points = _controller.visiblePoints;
    if (points.isEmpty) {
      return StudyEmptyState(
        hasAnyItems: _controller.allPoints.isNotEmpty,
        hasActiveFilters: _controller.hasActiveFilters,
        emptyIcon: Icons.auto_stories_outlined,
        emptyTitle: '还没有知识点',
        filteredEmptyTitle: '没有匹配的知识点',
        emptyDescription:
            '导入知识库 JSON，或上传 PDF、Word 文档、图片让 AI 整理成知识点，即可在本机浏览、筛选和检索。',
        importButtonKey: const ValueKey('study-empty-import'),
        importButtonLabel: '导入知识库',
        clearButtonKey: const ValueKey('study-empty-clear'),
        onImport: _showImportOptions,
        onClearFilters: _clearFilters,
      );
    }
    return ListView.builder(
      key: const PageStorageKey('study-knowledge-list'),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: points.length,
      itemBuilder: (context, index) {
        final point = points[index];
        return KnowledgeTile(
          key: ValueKey('study-kp-${point.id}'),
          point: point,
          isKey: _controller.isKey(point.id),
          onToggleKey: _selectionMode || _deleting || _controller.hasKeyError
              ? null
              : () => _toggleKey(point),
          selected: _selectionMode ? _selectedIds.contains(point.id) : null,
          onTap: _selectionMode
              ? () => _toggleSelected(point)
              : () => _openDetail(point),
        );
      },
    );
  }
}
