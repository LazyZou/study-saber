import 'dart:async';
import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/import/study_import_wizard_page.dart';
import 'package:saber/study/knowledge/knowledge_actions.dart';
import 'package:saber/study/knowledge/knowledge_chapter_tree.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/knowledge/knowledge_list_controller.dart';
import 'package:saber/study/notes/study_note_generate_dialog.dart';
import 'package:saber/study/notes/study_note_generator.dart';
import 'package:saber/study/widgets/study_delete_dialog.dart';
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
    final choice = await showModalBottomSheet<_ImportChoice>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('study-knowledge-import-json-option'),
              leading: const Icon(Icons.description_outlined),
              title: const Text('导入知识库 JSON'),
              subtitle: const Text('选择已经整理好的知识库 JSON 文件'),
              onTap: () => Navigator.of(sheetContext).pop(_ImportChoice.json),
            ),
            ListTile(
              key: const ValueKey('study-knowledge-import-ai-option'),
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('从 PDF / 文档 / 图片 AI 整理'),
              subtitle: const Text('上传教材、讲义或笔记，由 AI 整理成知识点后预览导入'),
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
            target: StudyImportAiTarget.knowledgeBase,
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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(marked ? '已标记为重点' : '已取消重点标记')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('更新重点标记失败：$error')));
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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已删除 $deleted 个知识点')));
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('删除知识点失败：$error')));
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

  Future<void> _showChapterSheet() async {
    final sheetHeight = math.min(
      MediaQuery.sizeOf(context).height * 0.72,
      560.0,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SizedBox(
            height: sheetHeight,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 8, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '按章节浏览',
                          style: Theme.of(sheetContext).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) => KnowledgeChapterTree(
                      chapters: _controller.chapters,
                      totalCount: _controller.baseCount,
                      uncategorizedCount: _controller.uncategorizedCount,
                      selectedPath: _controller.selectedChapterPath,
                      onSelected: (path) {
                        _controller.setChapterPath(path);
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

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
      return _LoadErrorState(
        error: controller.error!,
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
              child: _FilterDropdown(
                key: const ValueKey('study-grade-filter'),
                label: '年级',
                allLabel: '全部年级',
                value: controller.grade,
                options: controller.grades,
                onChanged: controller.setGrade,
              ),
            ),
            SizedBox(
              width: 152,
              child: _FilterDropdown(
                key: const ValueKey('study-subject-filter'),
                label: '学科',
                allLabel: '全部学科',
                value: controller.subject,
                options: controller.subjects,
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
      return _EmptyState(
        hasAnyPoints: _controller.allPoints.isNotEmpty,
        hasActiveFilters: _controller.hasActiveFilters,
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
        return _KnowledgeTile(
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

class _FilterDropdown extends StatelessWidget {
  const _FilterDropdown({
    super.key,
    required this.label,
    required this.allLabel,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  static const String _allValue = '__all__';

  final String label;
  final String allLabel;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onChanged;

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
        child: DropdownButton<String>(
          value: value ?? _allValue,
          isExpanded: true,
          isDense: true,
          items: [
            DropdownMenuItem(value: _allValue, child: Text(allLabel)),
            for (final option in options)
              DropdownMenuItem(value: option, child: Text(option)),
          ],
          onChanged: (selected) {
            onChanged(selected == _allValue ? null : selected);
          },
        ),
      ),
    );
  }
}

class _KnowledgeTile extends StatelessWidget {
  const _KnowledgeTile({
    super.key,
    required this.point,
    required this.onTap,
    this.selected,
    this.isKey = false,
    this.onToggleKey,
  });

  final KnowledgePoint point;
  final VoidCallback onTap;
  final bool? selected;
  final bool isKey;
  final VoidCallback? onToggleKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
                      point.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (onToggleKey != null)
                    IconButton(
                      key: ValueKey('study-kp-key-toggle-${point.id}'),
                      tooltip: isKey ? '取消重点' : '标记为重点',
                      onPressed: onToggleKey,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        isKey ? Icons.star_rounded : Icons.star_border_rounded,
                        color: isKey
                            ? Colors.amber.shade700
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  if (point.difficulty != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '难度 ${point.difficulty}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  _TileTag(label: point.grade),
                  _TileTag(label: point.subject),
                  if (point.textbookVersion != null)
                    _TileTag(label: point.textbookVersion!),
                  if (point.volume != null) _TileTag(label: point.volume!),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 15,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      point.chapterPath.isEmpty
                          ? '未分章节'
                          : point.chapterPath.join(' / '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              if (point.summary != null &&
                  point.summary!.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  point.summary!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
              if (point.keywords.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  point.keywords.map((keyword) => '#$keyword').join('  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TileTag extends StatelessWidget {
  const _TileTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.hasAnyPoints,
    required this.hasActiveFilters,
    required this.onImport,
    required this.onClearFilters,
  });

  final bool hasAnyPoints;
  final bool hasActiveFilters;
  final VoidCallback onImport;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredEmpty = hasAnyPoints && hasActiveFilters;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                filteredEmpty
                    ? Icons.search_off_rounded
                    : Icons.auto_stories_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 14),
              Text(
                filteredEmpty ? '没有匹配的知识点' : '还没有知识点',
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                filteredEmpty
                    ? '试试更换关键词，或清除当前筛选条件。'
                    : '导入知识库 JSON，或上传 PDF、Word 文档、图片让 AI 整理成知识点，即可在本机浏览、筛选和检索。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              if (filteredEmpty)
                OutlinedButton.icon(
                  key: const ValueKey('study-empty-clear'),
                  onPressed: onClearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: const Text('清除筛选'),
                )
              else
                FilledButton.icon(
                  key: const ValueKey('study-empty-import'),
                  onPressed: onImport,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: const Text('导入知识库'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadErrorState extends StatelessWidget {
  const _LoadErrorState({required this.error, required this.onRetry});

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
            Text('知识库暂时无法打开', style: theme.textTheme.titleLarge),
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
              key: const ValueKey('study-retry-load'),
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
