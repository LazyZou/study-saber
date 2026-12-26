import 'package:material_ui/material_ui.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/notes/study_related_notes_card.dart';
import 'package:saber/study/widgets/study_delete_dialog.dart';
import 'package:saber/study/widgets/study_markdown.dart';
import 'package:study_core/study_core.dart';

/// Read-only knowledge-point detail: metadata, Markdown/LaTeX content,
/// prerequisite/related knowledge points and confirmed linked questions.
class KnowledgeDetailPage extends StatefulWidget {
  const KnowledgeDetailPage({
    super.key,
    required this.dataLayer,
    required this.knowledgePoint,
  });

  final StudyDataLayer dataLayer;
  final KnowledgePoint knowledgePoint;

  @override
  State<KnowledgeDetailPage> createState() => _KnowledgeDetailPageState();
}

class _KnowledgeDetailPageState extends State<KnowledgeDetailPage> {
  bool _loadingRelations = true;
  bool _loadingQuestions = true;
  Object? _relationsError;
  Object? _questionsError;
  final Map<String, KnowledgePoint?> _resolved = <String, KnowledgePoint?>{};
  List<Question> _questions = const [];
  bool _isKey = false;
  bool _loadingKey = true;
  bool _savingKey = false;
  bool _deleting = false;
  Object? _keyError;

  KnowledgePoint get _point => widget.knowledgePoint;

  @override
  void initState() {
    super.initState();
    _loadRelations();
    _loadQuestions();
    _loadKey();
  }

  Future<void> _loadKey() async {
    if (mounted) {
      setState(() {
        _loadingKey = true;
        _keyError = null;
      });
    }
    try {
      final isKey = await widget.dataLayer.repository.isKnowledgePointKey(
        _point.id,
      );
      if (!mounted) return;
      setState(() {
        _isKey = isKey;
        _loadingKey = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _keyError = error;
        _loadingKey = false;
      });
    }
  }

  Future<void> _toggleKey() async {
    if (_loadingKey || _savingKey || _deleting || _keyError != null) return;
    final previous = _isKey;
    final next = !previous;
    setState(() {
      _isKey = next;
      _savingKey = true;
    });
    try {
      await widget.dataLayer.repository.setKnowledgePointKey(_point.id, next);
      if (!mounted) return;
      setState(() => _savingKey = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(next ? '已标记为重点' : '已取消重点标记')));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isKey = previous;
        _savingKey = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('更新重点标记失败：$error')));
    }
  }

  Future<void> _deletePoint() async {
    if (_deleting) return;
    final confirmed = await showStudyDeleteConfirmDialog(
      context,
      itemLabel: '知识点',
      count: 1,
      itemTitle: _point.title,
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.dataLayer.repository.deleteKnowledgePoint(_point.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('已删除知识点')));
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('删除知识点失败：$error')));
    }
  }

  Future<void> _loadRelations() async {
    if (mounted) {
      setState(() {
        _loadingRelations = true;
        _relationsError = null;
      });
    }
    try {
      final ids = <String>{
        ..._point.prerequisiteIds,
        ..._point.relatedIds,
      }.toList(growable: false);
      final points = await Future.wait(
        ids.map((id) => widget.dataLayer.repository.getKnowledgePoint(id)),
      );
      if (!mounted) return;
      setState(() {
        _resolved.clear();
        for (var i = 0; i < ids.length; i++) {
          _resolved[ids[i]] = points[i];
        }
        _loadingRelations = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingRelations = false;
        _relationsError = error;
      });
    }
  }

  Future<void> _loadQuestions() async {
    if (mounted) {
      setState(() {
        _loadingQuestions = true;
        _questionsError = null;
      });
    }
    try {
      final questions = await widget.dataLayer.repository
          .listQuestionsForKnowledgePoint(_point.id, limit: 20);
      if (!mounted) return;
      setState(() {
        _questions = questions;
        _loadingQuestions = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingQuestions = false;
        _questionsError = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final point = _point;
    final chapterText = point.chapterPath.isEmpty
        ? '未分章节'
        : point.chapterPath.join(' / ');
    final edition = [
      if (point.textbookVersion != null) point.textbookVersion!,
      if (point.volume != null) point.volume!,
    ].join(' · ');

    return Scaffold(
      appBar: AppBar(
        title: const Text('知识点详情'),
        bottom: _deleting
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
        actions: [
          if (_keyError != null)
            IconButton(
              key: const ValueKey('study-kp-detail-key-retry'),
              tooltip: '重试读取重点状态',
              onPressed: _deleting ? null : _loadKey,
              icon: const Icon(Icons.refresh_rounded),
            )
          else
            IconButton(
              key: const ValueKey('study-kp-detail-key-toggle'),
              tooltip: _isKey ? '取消重点' : '标记为重点',
              onPressed: _loadingKey || _savingKey || _deleting
                  ? null
                  : _toggleKey,
              icon: Icon(
                _isKey ? Icons.star_rounded : Icons.star_border_rounded,
                color: _isKey ? Colors.amber.shade700 : null,
              ),
            ),
          IconButton(
            key: const ValueKey('study-kp-detail-delete'),
            tooltip: '删除知识点',
            onPressed: _deleting ? null : _deletePoint,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.account_tree_outlined,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        chapterText,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  point.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                if (_keyError != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: colors.error,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(child: Text('重点标记状态读取失败，可点击重试。')),
                      TextButton(
                        onPressed: _deleting ? null : _loadKey,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MetaBadge(icon: Icons.school_outlined, label: point.grade),
                    _MetaBadge(
                      icon: Icons.category_outlined,
                      label: point.subject,
                    ),
                    if (edition.isNotEmpty)
                      _MetaBadge(
                        icon: Icons.menu_book_outlined,
                        label: edition,
                      ),
                    _DifficultyBadge(difficulty: point.difficulty),
                  ],
                ),
                if (point.keywords.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final keyword in point.keywords)
                        _KeywordChip(keyword: keyword),
                    ],
                  ),
                ],
                if (point.summary != null &&
                    point.summary!.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.lightbulb_outline_rounded,
                          color: colors.onSecondaryContainer,
                          size: 21,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            point.summary!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSecondaryContainer,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle(
                          icon: Icons.article_outlined,
                          title: '知识点内容',
                          color: colors.primary,
                        ),
                        const Divider(height: 24),
                        StudyMarkdownView(
                          key: ValueKey('study-markdown-${point.id}'),
                          data: point.content,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                StudyRelatedNotesCard(
                  dataLayer: widget.dataLayer,
                  itemType: StudyNoteItemType.knowledgePoint,
                  itemId: point.id,
                ),
                const SizedBox(height: 14),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle(
                          icon: Icons.account_tree_outlined,
                          title: '先修与相关知识',
                          color: colors.primary,
                        ),
                        const SizedBox(height: 8),
                        _buildRelations(theme),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle(
                          icon: Icons.quiz_outlined,
                          title: _loadingQuestions
                              ? '关联题目'
                              : '关联题目（${_questions.length}）',
                          color: colors.primary,
                        ),
                        const SizedBox(height: 8),
                        _buildQuestions(theme),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _InfoRow(label: '知识点编号', value: point.id),
                        if (point.source != null && point.source!.isNotEmpty)
                          _InfoRow(label: '来源', value: point.source!),
                        if (point.assetIds.isNotEmpty)
                          _InfoRow(
                            label: '附件',
                            value: '${point.assetIds.length} 个资源 ID',
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRelations(ThemeData theme) {
    if (_loadingRelations) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    }
    if (_relationsError != null) {
      return _InlineError(
        message: '读取关联知识点失败：${_relationsError!}',
        onRetry: _loadRelations,
      );
    }
    if (_point.prerequisiteIds.isEmpty && _point.relatedIds.isEmpty) {
      return Text(
        '暂无前置或相关知识。',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_point.prerequisiteIds.isNotEmpty)
          _buildRelationGroup('先修知识点', _point.prerequisiteIds, theme),
        if (_point.relatedIds.isNotEmpty)
          _buildRelationGroup('相关知识', _point.relatedIds, theme),
      ],
    );
  }

  Widget _buildRelationGroup(String title, List<String> ids, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final id in ids) _buildRelationTile(id, theme),
        ],
      ),
    );
  }

  Widget _buildRelationTile(String id, ThemeData theme) {
    final resolved = _resolved[id];
    final missing = resolved == null;
    return ListTile(
      key: ValueKey('study-related-$id'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(
        missing ? Icons.help_outline_rounded : Icons.link_rounded,
        color: missing ? theme.colorScheme.error : theme.colorScheme.primary,
      ),
      title: Text(
        resolved?.title ?? '未找到',
        style: TextStyle(
          color: missing
              ? theme.colorScheme.error
              : theme.colorScheme.onSurface,
          fontWeight: missing ? FontWeight.w400 : FontWeight.w500,
        ),
      ),
      subtitle: Text(
        missing ? '$id · 尚未导入该知识点' : id,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: missing ? null : const Icon(Icons.chevron_right_rounded),
      onTap: missing
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => KnowledgeDetailPage(
                  dataLayer: widget.dataLayer,
                  knowledgePoint: resolved,
                ),
              ),
            ),
    );
  }

  Widget _buildQuestions(ThemeData theme) {
    if (_loadingQuestions) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    }
    if (_questionsError != null) {
      return _InlineError(
        message: '读取关联题目失败：${_questionsError!}',
        onRetry: _loadQuestions,
      );
    }
    if (_questions.isEmpty) {
      return Text(
        '暂无已确认的题目关联。导入题库 JSON 后，与本题知识点关联的题目会显示在这里。',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final question in _questions)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              key: ValueKey('study-question-${question.id}'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.45,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_questionTypeLabel(question.type)} · ${question.id}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    question.stem,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ],
              ),
            ),
          ),
        Text(
          '可导入题库 JSON，并在“题库”中查看这些题目的详情与解析。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

String _questionTypeLabel(StudyQuestionType type) {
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

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.65,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(label, style: theme.textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _DifficultyBadge extends StatelessWidget {
  const _DifficultyBadge({required this.difficulty});

  final int? difficulty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = difficulty;
    if (value == null) {
      return _MetaBadge(icon: Icons.speed_outlined, label: '难度未标注');
    }
    return Tooltip(
      message: '难度 $value / 5',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.65,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('难度', style: theme.textTheme.labelMedium),
            const SizedBox(width: 6),
            for (var i = 1; i <= 5; i++)
              Icon(
                i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 17,
                color: i <= value
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outline,
              ),
          ],
        ),
      ),
    );
  }
}

class _KeywordChip extends StatelessWidget {
  const _KeywordChip({required this.keyword});

  final String keyword;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        '#$keyword',
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
    required this.color,
  });

  final IconData icon;
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Text(title, style: theme.textTheme.titleMedium),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.error_outline_rounded,
          size: 20,
          color: theme.colorScheme.error,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('重试')),
      ],
    );
  }
}
