import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_config.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/ai/study_ai_settings_page.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/notes/study_related_notes_card.dart';
import 'package:saber/study/questions/question_list_page.dart'
    show studyQuestionTypeLabel;
import 'package:saber/study/widgets/study_delete_dialog.dart';
import 'package:saber/study/widgets/study_markdown.dart';
import 'package:study_core/study_core.dart';

int _aiGenerationCounter = 0;

/// Question detail: stem/options/images, hideable original and AI answers,
/// manual/AI knowledge-point links, and the explicit AI analysis trigger.
class QuestionDetailPage extends StatefulWidget {
  const QuestionDetailPage({
    super.key,
    required this.dataLayer,
    required this.questionId,
    required this.files,
    required this.ai,
  });

  final StudyDataLayer dataLayer;
  final String questionId;
  final StudyFileService files;
  final StudyAiDependencies ai;

  @override
  State<QuestionDetailPage> createState() => _QuestionDetailPageState();
}

class _QuestionDetailPageState extends State<QuestionDetailPage> {
  Question? _question;
  QuestionPaper? _paper;
  List<PersonalLink> _links = const [];
  AiGeneration? _adopted;
  Map<String, KnowledgePoint?> _resolvedPoints = const {};
  Map<String, Uint8List> _assetBytes = const {};
  Map<String, String> _assetErrors = const {};
  bool _loading = true;
  bool _notFound = false;
  Object? _error;
  bool _showAnswers = false;
  bool _aiWorking = false;
  bool _deleting = false;
  String? _aiError;
  List<String> _droppedSuggestions = const [];
  int _loadToken = 0;

  StudyRepository get _repository => widget.dataLayer.repository;

  Future<void> _deleteQuestion() async {
    final question = _question;
    if (question == null || _deleting) return;
    final confirmed = await showStudyDeleteConfirmDialog(
      context,
      itemLabel: '题目',
      count: 1,
      itemTitle: question.order == null ? question.id : '第 ${question.order} 题',
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _repository.deleteQuestion(question.id);
      if (!mounted) return;
      _showSnack('已删除题目');
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _showSnack('删除题目失败：$error');
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool showSpinner = true}) async {
    final token = ++_loadToken;
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _notFound = false;
      });
    }
    try {
      final question = await _repository.getQuestion(
        widget.questionId,
        includePersonal: true,
      );
      if (token != _loadToken) return;
      if (question == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _notFound = true;
          _question = null;
        });
        return;
      }
      final paper = await _repository.getPaper(question.paperId);
      final links = await _repository.getEffectiveLinks(question.id);
      final adopted = await _repository.getAdoptedAiGeneration(question.id);
      final resolved = <String, KnowledgePoint?>{};
      for (final id in {for (final link in links) link.knowledgePointId}) {
        resolved[id] = await _repository.getKnowledgePoint(id);
      }
      final assetBytes = <String, Uint8List>{};
      final assetErrors = <String, String>{};
      if (question.assetIds.isNotEmpty) {
        final records = await _repository.getAllAssetRecords();
        final byId = {for (final record in records) record.id: record};
        for (final assetId in question.assetIds) {
          final record = byId[assetId];
          if (record == null) {
            assetErrors[assetId] = '附件“$assetId”未找到。';
            continue;
          }
          try {
            assetBytes[assetId] = await widget.dataLayer.assetStore
                .readVerified(record);
          } catch (error) {
            assetErrors[assetId] = '附件“$assetId”读取失败：$error';
          }
        }
      }
      if (token != _loadToken || !mounted) return;
      setState(() {
        _question = question;
        _paper = paper;
        _links = links;
        _adopted = adopted;
        _resolvedPoints = resolved;
        _assetBytes = assetBytes;
        _assetErrors = assetErrors;
        _loading = false;
        _error = null;
        _notFound = false;
      });
    } catch (error) {
      if (token != _loadToken || !mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setAiLinkStatus(
    PersonalLink link,
    StudyLinkStatus status,
  ) async {
    final question = _question;
    if (question == null) return;
    try {
      final changed = await _repository.updateAiLinkStatus(
        question.id,
        link.knowledgePointId,
        status,
      );
      if (!mounted) return;
      if (changed) {
        await _load(showSpinner: false);
        _showSnack(
          status == StudyLinkStatus.confirmed ? '已采纳 AI 知识点建议。' : '已忽略该 AI 建议。',
        );
      } else {
        _showSnack('该关联已发生变化，请刷新后重试。');
        await _load(showSpinner: false);
      }
    } catch (error) {
      _showSnack('更新关联失败：$error');
    }
  }

  Future<void> _revokeLink(PersonalLink link) async {
    final question = _question;
    if (question == null || link.source == StudyLinkSource.imported) return;
    try {
      final removed = await _repository.removePersonalLink(
        question.id,
        link.knowledgePointId,
      );
      if (!mounted) return;
      if (removed) {
        await _load(showSpinner: false);
        _showSnack('已撤销该知识点关联。');
      } else {
        _showSnack('没有可撤销的本机关联。');
      }
    } catch (error) {
      _showSnack('撤销关联失败：$error');
    }
  }

  Future<void> _showAddLinkSheet() async {
    final question = _question;
    if (question == null) return;
    List<KnowledgePoint> points;
    try {
      points = await _repository.getAllKnowledgePoints();
    } catch (error) {
      _showSnack('读取知识点失败：$error');
      return;
    }
    if (!mounted) return;
    if (points.isEmpty) {
      _showSnack('还没有知识点，请先导入知识库 JSON。');
      return;
    }
    final excluded = {
      for (final link in _links)
        if (link.status == StudyLinkStatus.confirmed) link.knowledgePointId,
    };
    final selected = await showModalBottomSheet<KnowledgePoint>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) =>
          _AddLinkSheet(points: points, excludedIds: excluded),
    );
    if (selected == null || !mounted) return;
    try {
      await _repository.addManualLink(question.id, selected.id);
      if (!mounted) return;
      await _load(showSpinner: false);
      _showSnack('已添加手动关联：${selected.title}');
    } catch (error) {
      _showSnack('添加关联失败：$error');
    }
  }

  Future<void> _runAiAnalysis() async {
    final question = _question;
    if (question == null || _aiWorking) return;
    StudyAiConfig? config;
    try {
      config = await widget.ai.store.load();
    } catch (_) {
      if (mounted) setState(() => _aiError = '读取 AI 配置失败，请重新打开 AI 设置。');
      return;
    }
    if (!mounted) return;
    final validation = config?.validate();
    if (config == null || validation != null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(config == null ? '尚未配置 AI' : 'AI 配置不可用'),
          content: Text(
            config == null
                ? '请先在 AI 设置中填写 Base URL 和模型名称。本地服务可将 API Key 留空；远程服务需要填写真实 Key。'
                : validation!,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('study-ai-go-settings'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('去设置'),
            ),
          ],
        ),
      );
      if (go == true && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => StudyAiSettingsPage(dependencies: widget.ai),
          ),
        );
      }
      return;
    }
    setState(() {
      _aiWorking = true;
      _aiError = null;
      _droppedSuggestions = const [];
    });
    try {
      final allPoints = await _repository.getAllKnowledgePoints();
      final confirmedIds = [
        for (final link in _links)
          if (link.status == StudyLinkStatus.confirmed) link.knowledgePointId,
      ];
      final paper = _paper;
      final result = await widget.ai.service.analyzeQuestion(
        config: config,
        question: question,
        paperTitle: paper?.title ?? '未知试卷',
        paperGrade: paper?.grade ?? '',
        paperSubject: paper?.subject ?? '',
        knowledgePoints: allPoints,
        existingLinkedIds: confirmedIds,
      );
      final generationId =
          'AI-${DateTime.now().toUtc().microsecondsSinceEpoch}-${_aiGenerationCounter++}';
      final generation = result.toGeneration(id: generationId);
      await _repository.saveAdoptedAiGeneration(question.id, generation);
      if (!mounted) return;
      _droppedSuggestions = result.droppedSuggestions;
      await _load(showSpinner: false);
      if (!mounted) return;
      setState(() {
        _aiWorking = false;
        _showAnswers = true;
      });
      _showSnack('AI 分析已完成；原答案和原解析保持不变。');
    } on StudyAiException catch (error) {
      if (!mounted) return;
      setState(() {
        _aiWorking = false;
        _aiError = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _aiWorking = false;
        _aiError = 'AI 分析失败：$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('题目详情'),
        bottom: _deleting
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
        actions: [
          IconButton(
            key: const ValueKey('study-question-detail-delete'),
            tooltip: '删除题目',
            onPressed: _loading || _notFound || _question == null || _deleting
                ? null
                : _deleteQuestion,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _question == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_notFound) {
      return const Center(child: Text('未找到这道题目，可能已不存在。'));
    }
    if (_error != null && _question == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text('题目暂时无法打开', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('$_error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final question = _question;
    if (question == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final paper = _paper;
    final confirmedLinks = _links
        .where((link) => link.status == StudyLinkStatus.confirmed)
        .toList(growable: false);
    final suggestedLinks = _links
        .where(
          (link) =>
              link.source == StudyLinkSource.ai &&
              link.status == StudyLinkStatus.suggested,
        )
        .toList(growable: false);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 940),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (paper != null)
              Row(
                children: [
                  Icon(
                    Icons.description_outlined,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      paper.title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _MetaPill(
                  icon: Icons.quiz_outlined,
                  label: studyQuestionTypeLabel(question.type),
                ),
                if (paper != null)
                  _MetaPill(icon: Icons.school_outlined, label: paper.grade),
                if (paper != null)
                  _MetaPill(
                    icon: Icons.category_outlined,
                    label: paper.subject,
                  ),
                if (question.difficulty != null)
                  _MetaPill(
                    icon: Icons.speed_outlined,
                    label: '难度 ${question.difficulty}/5',
                  ),
                if (question.score != null)
                  _MetaPill(
                    icon: Icons.stars_outlined,
                    label: '${question.score} 分',
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SectionTitle(
                            icon: Icons.edit_note_rounded,
                            title: question.order == null
                                ? '题干'
                                : '题干 · 第 ${question.order} 题',
                            color: colors.primary,
                          ),
                        ),
                        if (question.section != null &&
                            question.section!.isNotEmpty)
                          Text(
                            question.section!,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const Divider(height: 24),
                    StudyMarkdownView(data: question.stem),
                    if (question.options.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      for (final option in question.options)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: colors.secondaryContainer,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  option.label,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colors.onSecondaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                key: ValueKey(
                                  'study-question-option-${option.label}',
                                ),
                                child: StudyMarkdownView(data: option.text),
                              ),
                            ],
                          ),
                        ),
                    ],
                    if (question.assetIds.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _buildAssets(theme),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildAnswerCard(theme, question, suggestedLinks),
            const SizedBox(height: 14),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SectionTitle(
                            icon: Icons.hub_outlined,
                            title: '知识点关联',
                            color: colors.primary,
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('study-question-add-link'),
                          onPressed: _showAddLinkSheet,
                          icon: const Icon(Icons.add_link_rounded, size: 18),
                          label: const Text('添加关联'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (confirmedLinks.isEmpty && suggestedLinks.isEmpty)
                      Text(
                        '暂无知识点关联。可以手动添加，或在配置 AI 后运行“AI 分析”获取建议。',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    if (suggestedLinks.isNotEmpty) ...[
                      Text(
                        'AI 建议（需采纳后才成为已确认关联）',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final link in suggestedLinks)
                        _buildLinkItem(theme, link, suggested: true),
                      if (confirmedLinks.isNotEmpty) const SizedBox(height: 6),
                    ],
                    if (confirmedLinks.isNotEmpty)
                      for (final link in confirmedLinks)
                        _buildLinkItem(theme, link, suggested: false),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            StudyRelatedNotesCard(
              dataLayer: widget.dataLayer,
              itemType: StudyNoteItemType.question,
              itemId: question.id,
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '题目 ID：${question.id}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.outline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAssets(ThemeData theme) {
    final question = _question!;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final assetId in question.assetIds) _buildAsset(theme, assetId),
      ],
    );
  }

  Widget _buildAsset(ThemeData theme, String assetId) {
    final bytes = _assetBytes[assetId];
    final error = _assetErrors[assetId];
    if (bytes == null) {
      return Container(
        key: ValueKey('study-asset-$assetId'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_outlined,
              size: 18,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                error ?? '正在读取附件 $assetId…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      key: ValueKey('study-asset-$assetId'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340, maxWidth: 560),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => Container(
                padding: const EdgeInsets.all(12),
                color: theme.colorScheme.errorContainer,
                child: Text(
                  '图片无法显示：$assetId',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '附件 $assetId',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildAnswerCard(
    ThemeData theme,
    Question question,
    List<PersonalLink> suggestedLinks,
  ) {
    final colors = theme.colorScheme;
    final generation = _adopted;
    final originalAnswer = question.answer?.trim() ?? '';
    final originalExplanation = question.explanation?.trim() ?? '';
    final conflict =
        generation != null &&
        _answersConflict(originalAnswer, generation.answer);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _SectionTitle(
                    icon: _showAnswers
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    title: '答案与解析',
                    color: colors.primary,
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('study-question-toggle-answer'),
                  onPressed: () => setState(() => _showAnswers = !_showAnswers),
                  icon: Icon(
                    _showAnswers
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18,
                  ),
                  label: Text(_showAnswers ? '隐藏答案' : '显示答案'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!_showAnswers)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '答案与解析已隐藏。点击“显示答案”查看原答案、原解析和 AI 生成内容。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              )
            else ...[
              _SubHeading(
                title: '原题答案',
                trailing: const _Tag(label: '原卷内容', tone: _TagTone.neutral),
              ),
              const SizedBox(height: 6),
              if (originalAnswer.isEmpty)
                _MutedText('原题未提供答案。')
              else
                StudyMarkdownView(
                  key: const ValueKey('study-question-original-answer'),
                  data: originalAnswer,
                ),
              const SizedBox(height: 14),
              const _SubHeading(title: '原题解析'),
              const SizedBox(height: 6),
              if (originalExplanation.isEmpty)
                _MutedText('原题未提供解析。')
              else
                StudyMarkdownView(
                  key: const ValueKey('study-question-original-explanation'),
                  data: originalExplanation,
                ),
              const Divider(height: 28),
              _SubHeading(
                title: 'AI 解析',
                trailing: generation == null
                    ? null
                    : _Tag(
                        label: 'AI 生成',
                        tone: _TagTone.ai,
                        icon: Icons.auto_awesome,
                      ),
              ),
              const SizedBox(height: 6),
              if (generation == null)
                _MutedText('尚未生成 AI 解析。点击下方“AI 分析”手动生成。')
              else ...[
                Text(
                  '模型：${generation.model} · 提示词版本：${generation.promptVersion} · '
                  '${_formatTime(generation.generatedAt)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (generation.insufficientBasis) ...[
                  const SizedBox(height: 8),
                  _Banner(
                    key: const ValueKey('study-ai-insufficient'),
                    icon: Icons.warning_amber_rounded,
                    message: '模型提示依据不足，解析可能存在不确定或不完整之处，请谨慎参考。',
                    color: colors.tertiaryContainer,
                    foreground: colors.onTertiaryContainer,
                  ),
                ],
                if (conflict) ...[
                  const SizedBox(height: 8),
                  _Banner(
                    key: const ValueKey('study-ai-conflict'),
                    icon: Icons.compare_arrows_rounded,
                    message: 'AI 答案与原答案不一致：已分别保留显示，未自动覆盖原答案。',
                    color: colors.errorContainer,
                    foreground: colors.onErrorContainer,
                  ),
                ],
                if (_droppedSuggestions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _Banner(
                    key: const ValueKey('study-ai-dropped'),
                    icon: Icons.filter_alt_off_outlined,
                    message:
                        '已忽略 ${_droppedSuggestions.length} 条无效关联建议：'
                        '${_droppedSuggestions.join('；')}',
                    color: colors.tertiaryContainer,
                    foreground: colors.onTertiaryContainer,
                  ),
                ],
                const SizedBox(height: 10),
                _SubHeading(
                  title: 'AI 答案',
                  trailing: const _Tag(label: '仅供参考', tone: _TagTone.neutral),
                ),
                const SizedBox(height: 6),
                if (generation.answer.trim().isEmpty)
                  _MutedText('模型未给出明确答案。')
                else
                  StudyMarkdownView(
                    key: const ValueKey('study-question-ai-answer'),
                    data: generation.answer,
                  ),
                const SizedBox(height: 14),
                const _SubHeading(title: 'AI 解析正文'),
                const SizedBox(height: 6),
                if (generation.explanationMarkdown.trim().isEmpty)
                  _MutedText('模型未返回解析正文。')
                else
                  StudyMarkdownView(
                    key: const ValueKey('study-question-ai-explanation'),
                    data: generation.explanationMarkdown,
                  ),
                if (question.personal != null &&
                    question.personal!.aiGenerations.length > 1) ...[
                  const SizedBox(height: 8),
                  _MutedText(
                    '共保留 ${question.personal!.aiGenerations.length} 条 AI 生成记录，当前显示最新采纳的解析。',
                  ),
                ],
              ],
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('study-question-ai-analyze'),
                  onPressed: _aiWorking ? null : _runAiAnalysis,
                  icon: _aiWorking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome, size: 18),
                  label: Text(
                    _aiWorking
                        ? 'AI 分析中…'
                        : (generation == null ? 'AI 分析' : '重新生成 AI 解析'),
                  ),
                ),
                Text(
                  '仅在点击后发送当前题目、原答案/解析和候选知识点片段',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (_aiError != null) ...[
              const SizedBox(height: 10),
              _Banner(
                key: const ValueKey('study-ai-analysis-error'),
                icon: Icons.error_outline_rounded,
                message: _aiError!,
                color: colors.errorContainer,
                foreground: colors.onErrorContainer,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLinkItem(
    ThemeData theme,
    PersonalLink link, {
    required bool suggested,
  }) {
    final colors = theme.colorScheme;
    final resolved = _resolvedPoints[link.knowledgePointId];
    final missing = resolved == null;
    final sourceLabel = switch (link.source) {
      StudyLinkSource.imported => '导入',
      StudyLinkSource.manual => '手动',
      StudyLinkSource.ai => suggested ? 'AI 建议' : 'AI 已采纳',
    };
    return Container(
      key: ValueKey('study-question-link-${link.knowledgePointId}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
      decoration: BoxDecoration(
        color: suggested
            ? colors.tertiaryContainer.withValues(alpha: 0.38)
            : colors.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: suggested
              ? colors.tertiary.withValues(alpha: 0.32)
              : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                missing ? Icons.help_outline_rounded : Icons.link_rounded,
                size: 19,
                color: missing ? colors.error : colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          resolved?.title ?? '未找到',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: missing ? colors.error : colors.onSurface,
                          ),
                        ),
                        _Tag(
                          label: sourceLabel,
                          tone: suggested ? _TagTone.ai : _TagTone.neutral,
                        ),
                        if (link.confidence != null)
                          _Tag(
                            label: '置信度 ${(link.confidence! * 100).round()}%',
                            tone: _TagTone.neutral,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      missing
                          ? '${link.knowledgePointId} · 尚未导入该知识点'
                          : link.knowledgePointId,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: missing ? colors.error : colors.onSurfaceVariant,
                      ),
                    ),
                    if (link.reason != null && link.reason!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          link.reason!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!missing)
            Padding(
              padding: const EdgeInsets.only(left: 27, top: 2),
              child: Wrap(
                spacing: 4,
                runSpacing: 0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    key: ValueKey('study-link-open-${link.knowledgePointId}'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => KnowledgeDetailPage(
                          dataLayer: widget.dataLayer,
                          knowledgePoint: resolved,
                        ),
                      ),
                    ),
                    child: const Text('查看知识点'),
                  ),
                  if (suggested) ...[
                    FilledButton.tonal(
                      key: ValueKey(
                        'study-link-accept-${link.knowledgePointId}',
                      ),
                      onPressed: () =>
                          _setAiLinkStatus(link, StudyLinkStatus.confirmed),
                      child: const Text('采纳'),
                    ),
                    TextButton(
                      key: ValueKey(
                        'study-link-ignore-${link.knowledgePointId}',
                      ),
                      onPressed: () =>
                          _setAiLinkStatus(link, StudyLinkStatus.ignored),
                      child: const Text('忽略'),
                    ),
                  ] else if (link.source != StudyLinkSource.imported)
                    TextButton.icon(
                      key: ValueKey(
                        'study-link-revoke-${link.knowledgePointId}',
                      ),
                      onPressed: () => _revokeLink(link),
                      icon: const Icon(Icons.link_off_rounded, size: 17),
                      label: const Text('撤销关联'),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '来自题库 JSON 的导入声明',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.outline,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else if (link.source == StudyLinkSource.ai && suggested)
            Padding(
              padding: const EdgeInsets.only(left: 27, top: 2),
              child: TextButton(
                key: ValueKey('study-link-ignore-${link.knowledgePointId}'),
                onPressed: () =>
                    _setAiLinkStatus(link, StudyLinkStatus.ignored),
                child: const Text('忽略'),
              ),
            ),
        ],
      ),
    );
  }
}

bool _answersConflict(String? originalAnswer, String aiAnswer) {
  final original = originalAnswer?.trim() ?? '';
  final ai = aiAnswer.trim();
  if (original.isEmpty || ai.isEmpty) return false;
  String normalize(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  return normalize(original) != normalize(ai);
}

String _formatTime(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final local = parsed.toLocal();
  String two(int digit) => digit.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

class _AddLinkSheet extends StatefulWidget {
  const _AddLinkSheet({required this.points, required this.excludedIds});

  final List<KnowledgePoint> points;
  final Set<String> excludedIds;

  @override
  State<_AddLinkSheet> createState() => _AddLinkSheetState();
}

class _AddLinkSheetState extends State<_AddLinkSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _query.trim().toLowerCase();
    final available = widget.points
        .where((point) {
          if (widget.excludedIds.contains(point.id)) return false;
          if (query.isEmpty) return true;
          final haystack = [
            point.id,
            point.title,
            point.summary ?? '',
            point.keywords.join(' '),
            point.chapterPath.join(' '),
          ].join('\n').toLowerCase();
          return haystack.contains(query);
        })
        .toList(growable: false);
    return FractionallySizedBox(
      heightFactor: 0.78,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text('添加知识点关联', style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const ValueKey('study-add-link-search'),
                controller: _search,
                autofocus: false,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: '搜索知识点标题、关键词、章节或 ID',
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: available.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.points.length == widget.excludedIds.length
                              ? '当前题目已与所有本地知识点建立确认关联。'
                              : '没有匹配的可添加知识点。',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: available.length,
                      itemBuilder: (context, index) {
                        final point = available[index];
                        return ListTile(
                          key: ValueKey('study-add-link-${point.id}'),
                          title: Text(point.title),
                          subtitle: Text(
                            '${point.grade} · ${point.subject}'
                            '${point.chapterPath.isEmpty ? '' : ' · ${point.chapterPath.join(' / ')}'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.add_circle_outline),
                          onTap: () => Navigator.of(context).pop(point),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});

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
        Flexible(
          child: Text(
            title,
            style: theme.textTheme.titleMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _SubHeading extends StatelessWidget {
  const _SubHeading({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class _MutedText extends StatelessWidget {
  const _MutedText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        height: 1.5,
      ),
    );
  }
}

enum _TagTone { neutral, ai }

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.tone, this.icon});

  final String label;
  final _TagTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final background = tone == _TagTone.ai
        ? colors.tertiaryContainer
        : colors.surfaceContainerHighest;
    final foreground = tone == _TagTone.ai
        ? colors.onTertiaryContainer
        : colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.icon,
    required this.message,
    required this.color,
    required this.foreground,
  });

  final IconData icon;
  final String message;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: foreground,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
