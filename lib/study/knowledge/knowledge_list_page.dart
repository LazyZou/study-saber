import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/knowledge/knowledge_actions.dart';
import 'package:saber/study/knowledge/knowledge_chapter_tree.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/knowledge/knowledge_list_controller.dart';
import 'package:study_core/study_core.dart';

/// Knowledge-base browser: search, grade/subject filters, chapter tree and
/// paged/lazy list rendering. Import and export actions live in the app bar.
class KnowledgeListPage extends StatefulWidget {
  const KnowledgeListPage({
    super.key,
    required this.dataLayer,
    required this.files,
  });

  final StudyDataLayer dataLayer;
  final StudyFileService files;

  @override
  State<KnowledgeListPage> createState() => _KnowledgeListPageState();
}

class _KnowledgeListPageState extends State<KnowledgeListPage> {
  late final KnowledgeListController _controller;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  bool _importing = false;
  bool _exporting = false;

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

  void _openDetail(KnowledgePoint point) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KnowledgeDetailPage(
          dataLayer: widget.dataLayer,
          knowledgePoint: point,
        ),
      ),
    );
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
        title: const Text('知识库'),
        actions: [
          IconButton(
            key: const ValueKey('study-knowledge-import'),
            tooltip: '导入知识库 JSON',
            onPressed: _importing || _exporting ? null : _import,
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
            if (controller.hasActiveFilters)
              TextButton.icon(
                key: const ValueKey('study-clear-filters'),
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
        onImport: _import,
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
          onTap: () => _openDetail(point),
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
  const _KnowledgeTile({super.key, required this.point, required this.onTap});

  final KnowledgePoint point;
  final VoidCallback onTap;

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
                    : '导入 AI 整理好的知识库 JSON，即可在本机浏览、筛选和检索知识点。',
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
                  label: const Text('导入知识库 JSON'),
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
