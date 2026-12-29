import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/knowledge/knowledge_import_point_editors.dart';
import 'package:saber/study/widgets/study_issue_widgets.dart';
import 'package:study_core/study_core.dart';

/// Preview-before-write page for a knowledge-base JSON import.
///
/// Validation and merge planning are performed by [StudyImportPlan] before
/// this page is opened; confirming here executes the single transactional
/// apply call from the data layer.
class KnowledgeImportPreviewPage extends StatefulWidget {
  const KnowledgeImportPreviewPage({
    super.key,
    required this.dataLayer,
    required this.plan,
  });

  final StudyDataLayer dataLayer;
  final StudyImportPlan plan;

  @override
  State<KnowledgeImportPreviewPage> createState() =>
      _KnowledgeImportPreviewPageState();
}

class _KnowledgeImportPreviewPageState
    extends State<KnowledgeImportPreviewPage> {
  bool _working = false;
  List<StudyIssue> _runtimeErrors = const [];
  String? _runtimeFailure;
  String? _editError;
  final List<KnowledgeImportPointEditController> _pointEditors = [];

  @override
  void initState() {
    super.initState();
    final document = widget.plan.document;
    if (widget.plan.preview.valid && document is KnowledgeBaseDocument) {
      for (final point in document.knowledgePoints) {
        _pointEditors.add(KnowledgeImportPointEditController(point));
      }
    }
  }

  @override
  void dispose() {
    for (final editor in _pointEditors) {
      editor.dispose();
    }
    super.dispose();
  }

  StudyImportPreview get _preview => widget.plan.preview;

  bool get _isKnowledgeBase => _preview.type == StudyDocumentType.knowledgeBase;
  bool get _isQuestionBank => _preview.type == StudyDocumentType.questionBank;

  bool get _canApply =>
      _preview.canImport && (_isKnowledgeBase || _isQuestionBank) && !_working;

  List<StudyIssue> get _errors => [..._preview.errors, ..._runtimeErrors];

  Future<void> _apply() async {
    if (!_canApply) return;
    final document = widget.plan.document;
    KnowledgeBaseDocument? edited;
    if (document is KnowledgeBaseDocument && _pointEditors.isNotEmpty) {
      final outcome = KnowledgeImportEdits.build(
        document: document,
        editors: _pointEditors,
      );
      edited = outcome.document;
      if (edited == null) {
        setState(() => _editError = outcome.error);
        return;
      }
    }
    setState(() {
      _working = true;
      _runtimeErrors = const [];
      _runtimeFailure = null;
    });
    try {
      var plan = widget.plan;
      if (edited != null) {
        final bytes = Uint8List.fromList(
          utf8.encode(jsonEncode(edited.toJson())),
        );
        plan = await widget.dataLayer.formats.prepare(
          bytes,
          sourceName: widget.plan.preview.sourceName,
        );
        if (!plan.preview.valid) {
          if (!mounted) return;
          setState(() {
            _working = false;
            _runtimeErrors = plan.preview.errors;
          });
          return;
        }
      }
      final result = await widget.dataLayer.formats.apply(plan);
      if (!mounted) return;
      Navigator.of(context).pop<StudyImportResult>(result);
    } on StudyImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _runtimeErrors = error.preview.errors;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _runtimeFailure = error.toString();
      });
    }
  }

  void _clearEditError() {
    if (_editError != null) setState(() => _editError = null);
  }

  String get _statusLabel {
    if (!_preview.valid) return '校验失败';
    if (_isKnowledgeBase || _isQuestionBank) {
      return _working ? '正在导入…' : '可导入';
    }
    return '未知文件类型';
  }

  Color _statusColor(ThemeData theme) {
    if (!_preview.valid) return theme.colorScheme.error;
    if (_isKnowledgeBase || _isQuestionBank) return theme.colorScheme.primary;
    return theme.colorScheme.tertiary;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('导入预览')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: Column(
              children: [
                if (_working) const LinearProgressIndicator(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    children: [
                      _buildOverview(theme),
                      const SizedBox(height: 16),
                      _buildCounts(theme),
                      if (_pointEditors.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _buildPointEditors(theme),
                      ],
                      if (!_preview.valid)
                        StudyNoticeCard(
                          icon: Icons.error_outline,
                          color: colors.errorContainer,
                          foreground: colors.onErrorContainer,
                          title: '文件未通过校验，不会写入任何数据',
                          message: '请根据下面的错误列表修正 JSON（错误信息包含字段路径），然后重新选择文件。',
                        ),
                      if (_errors.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        StudyIssueSection(
                          title: '错误（${_errors.length}）',
                          icon: Icons.error_outline,
                          color: colors.error,
                          issues: _errors,
                        ),
                      ],
                      if (_preview.warnings.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        StudyIssueSection(
                          title: '警告（${_preview.warnings.length}）',
                          icon: Icons.warning_amber_rounded,
                          color: colors.tertiary,
                          issues: _preview.warnings,
                        ),
                      ],
                      if (_runtimeFailure != null) ...[
                        const SizedBox(height: 14),
                        StudyNoticeCard(
                          icon: Icons.error_outline,
                          color: colors.errorContainer,
                          foreground: colors.onErrorContainer,
                          title: '导入失败',
                          message: _runtimeFailure!,
                        ),
                      ],
                    ],
                  ),
                ),
                _buildFooter(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverview(ThemeData theme) {
    final type = _preview.type;
    final icon = type == StudyDocumentType.questionBank
        ? Icons.quiz_outlined
        : _preview.valid
        ? Icons.menu_book_outlined
        : Icons.description_outlined;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: _statusColor(theme).withValues(alpha: 0.14),
              child: Icon(icon, color: _statusColor(theme), size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        type?.label ?? '无法识别的 JSON',
                        style: theme.textTheme.titleLarge,
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(_statusLabel),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          color: _statusColor(theme),
                          fontWeight: FontWeight.w600,
                        ),
                        side: BorderSide(
                          color: _statusColor(theme).withValues(alpha: 0.4),
                        ),
                        backgroundColor: _statusColor(theme)
                            .withValues(alpha: 0.08),
                      ),
                    ],
                  ),
                  if (_preview.sourceName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _preview.sourceName!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    _isKnowledgeBase
                        ? '确认后将按 ID 新增或更新知识点；缺失的本地记录与个人数据不会被删除或覆盖。'
                        : _isQuestionBank
                        ? '确认后将按 ID 新增或更新试卷、题目与附件；已有题目的本机个人关联与 AI 记录保持不变。'
                        : '无法识别为受支持的学习库 JSON。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCounts(ThemeData theme) {
    final counts = _preview.counts;
    final rows = <(String, int)>[];
    if (_isKnowledgeBase) {
      rows.addAll([
        ('知识点总数', counts.knowledgePoints),
        ('新增知识点', counts.newKnowledgePoints),
        ('更新知识点', counts.updatedKnowledgePoints),
        ('附件总数', counts.assets),
        ('新增附件', counts.newAssets),
        ('更新附件', counts.updatedAssets),
        ('未知引用', counts.unknownReferences),
      ]);
    } else if (_isQuestionBank) {
      rows.addAll([
        ('试卷总数', counts.papers),
        ('新增试卷', counts.newPapers),
        ('更新试卷', counts.updatedPapers),
        ('题目总数', counts.questions),
        ('新增题目', counts.newQuestions),
        ('更新题目', counts.updatedQuestions),
        ('附件总数', counts.assets),
        ('新增附件', counts.newAssets),
        ('更新附件', counts.updatedAssets),
        ('未知引用', counts.unknownReferences),
      ]);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.summarize_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text('变更摘要', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final row in rows)
                  StudyCountTile(label: row.$1, value: row.$2),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPointEditors(ThemeData theme) {
    final document = widget.plan.document;
    if (document is! KnowledgeBaseDocument) return const SizedBox.shrink();
    return Card(
      key: const ValueKey('study-import-editors'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text('调整知识点', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '导入前可以修改每个知识点的标题、年级和学科；这三项不能为空。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_editError != null) ...[
              const SizedBox(height: 10),
              Text(
                _editError!,
                key: const ValueKey('study-import-edit-error'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 6),
            for (var i = 0; i < _pointEditors.length; i++)
              KnowledgePointEditorCard(
                index: i,
                point: document.knowledgePoints[i],
                controller: _pointEditors[i],
                onChanged: _clearEditError,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 3,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                key: const ValueKey('study-import-cancel'),
                onPressed: _working
                    ? null
                    : () => Navigator.of(context).maybePop(),
                child: const Text('取消'),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                key: const ValueKey('study-import-confirm'),
                onPressed: _canApply ? _apply : null,
                icon: _working
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(_working ? '正在导入…' : '确认导入'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
