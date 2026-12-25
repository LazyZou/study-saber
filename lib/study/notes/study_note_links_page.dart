import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/ai/study_ai_service.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:saber/study/files/study_file_service.dart';
import 'package:saber/study/knowledge/knowledge_detail_page.dart';
import 'package:saber/study/questions/question_detail_page.dart';
import 'package:study_core/study_core.dart';

/// Lists the knowledge points and questions recorded as sources for a note.
/// This is the note-side half of the bidirectional association UI.
class StudyNoteLinksPage extends StatefulWidget {
  const StudyNoteLinksPage({
    super.key,
    required this.notePath,
    this.dataLayer,
    this.files,
    this.ai,
  });

  final String notePath;
  final StudyDataLayer? dataLayer;
  final StudyFileService? files;
  final StudyAiDependencies? ai;

  @override
  State<StudyNoteLinksPage> createState() => _StudyNoteLinksPageState();
}

class _StudyNoteLinksPageState extends State<StudyNoteLinksPage> {
  late final Future<StudyDataLayer> _layerFuture;
  StudyDataLayer? _ownedLayer;
  bool _loading = true;
  Object? _error;
  List<StudyNoteLink> _links = const [];
  final Map<String, KnowledgePoint?> _points = {};
  final Map<String, Question?> _questions = {};
  final Set<String> _missing = <String>{};

  @override
  void initState() {
    super.initState();
    _layerFuture = _openLayer();
    unawaited(_load());
  }

  Future<StudyDataLayer> _openLayer() async {
    final injected = widget.dataLayer;
    if (injected != null) return injected;
    final layer = await StudyDataLayer.openDefault();
    if (!mounted) {
      await layer.close();
      return layer;
    }
    _ownedLayer = layer;
    return layer;
  }

  @override
  void dispose() {
    final owned = _ownedLayer;
    if (owned != null) unawaited(owned.close());
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final layer = await _layerFuture;
      final repository = layer.repository;
      final links = await repository.getNoteLinks(widget.notePath);
      final points = <String, KnowledgePoint?>{};
      final questions = <String, Question?>{};
      final missing = <String>{};
      for (final link in links) {
        if (link.itemType == StudyNoteItemType.knowledgePoint) {
          final point = await repository.getKnowledgePoint(link.itemId);
          points[link.itemId] = point;
          if (point == null) missing.add('kp:${link.itemId}');
        } else {
          final question = await repository.getQuestion(
            link.itemId,
            includePersonal: false,
          );
          questions[link.itemId] = question;
          if (question == null) missing.add('q:${link.itemId}');
        }
      }
      if (!mounted) return;
      setState(() {
        _links = links;
        _points
          ..clear()
          ..addAll(points);
        _questions
          ..clear()
          ..addAll(questions);
        _missing
          ..clear()
          ..addAll(missing);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _openLink(StudyNoteLink link) async {
    final layer = await _layerFuture;
    if (!mounted) return;
    if (link.itemType == StudyNoteItemType.knowledgePoint) {
      final point = _points[link.itemId];
      if (point == null) {
        _showMissing();
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              KnowledgeDetailPage(dataLayer: layer, knowledgePoint: point),
        ),
      );
    } else {
      final question = _questions[link.itemId];
      if (question == null) {
        _showMissing();
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => QuestionDetailPage(
            dataLayer: layer,
            questionId: link.itemId,
            files: widget.files ?? const StudyFileService(),
            ai: widget.ai ?? StudyAiDependencies.production(),
          ),
        ),
      );
    }
    if (mounted) await _load();
  }

  void _showMissing() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('这个知识点或题目已不存在。')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('学习库关联'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: _buildBody(theme),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading && _links.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('读取学习库关联失败：$_error', textAlign: TextAlign.center),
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
    if (_links.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.link_off_rounded,
                size: 46,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text('这份笔记还没有学习库关联。', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                '可以在笔记的“更多”菜单中点击“插入学习库引用”；'
                '之后这里会列出相关的知识点和题目。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Text(
          '笔记：${widget.notePath}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        for (final link in _links)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: _buildLinkTile(theme, link),
          ),
      ],
    );
  }

  Widget _buildLinkTile(ThemeData theme, StudyNoteLink link) {
    final isPoint = link.itemType == StudyNoteItemType.knowledgePoint;
    final missingKey = '${isPoint ? 'kp' : 'q'}:${link.itemId}';
    final missing = _missing.contains(missingKey);
    final String title;
    final String subtitle;
    if (isPoint) {
      final point = _points[link.itemId];
      title = point?.title ?? '知识点已不存在';
      subtitle = [
        '知识点',
        if (point != null) '${point.grade} · ${point.subject}',
        link.itemId,
      ].join(' · ');
    } else {
      final question = _questions[link.itemId];
      title = question == null
          ? '题目已不存在'
          : question.stem.replaceAll(RegExp(r'\s+'), ' ').trim();
      subtitle = '题目 · ${link.itemId}';
    }
    return ListTile(
      key: ValueKey('study-note-link-${link.itemType.wireName}-${link.itemId}'),
      leading: Icon(
        isPoint ? Icons.lightbulb_outline_rounded : Icons.quiz_outlined,
        color: missing ? theme.colorScheme.error : theme.colorScheme.primary,
      ),
      title: Text(
        title.isEmpty ? '（无题干）' : title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        missing ? '来源已不存在 · ${link.itemId}' : subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: missing
              ? theme.colorScheme.error
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: Icon(
        missing ? Icons.error_outline_rounded : Icons.chevron_right_rounded,
        color: missing
            ? theme.colorScheme.error
            : theme.colorScheme.onSurfaceVariant,
      ),
      onTap: () => _openLink(link),
    );
  }
}
