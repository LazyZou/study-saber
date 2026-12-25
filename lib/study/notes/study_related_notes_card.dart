import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/study/data/study_data_layer.dart';
import 'package:study_core/study_core.dart';

/// Shows notes that were generated from, or inserted a reference to, a study
/// item. Links live in the study SQLite database, not inside the note file.
class StudyRelatedNotesCard extends StatefulWidget {
  const StudyRelatedNotesCard({
    super.key,
    required this.dataLayer,
    required this.itemType,
    required this.itemId,
  });

  final StudyDataLayer dataLayer;
  final StudyNoteItemType itemType;
  final String itemId;

  @override
  State<StudyRelatedNotesCard> createState() => _StudyRelatedNotesCardState();
}

class _StudyRelatedNotesCardState extends State<StudyRelatedNotesCard> {
  List<StudyNoteLink> _links = const [];
  bool _loading = true;
  Object? _error;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load() async {
    if (!_disposed) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final links = await widget.dataLayer.repository.getLinksForItem(
        widget.itemType,
        widget.itemId,
      );
      if (_disposed) return;
      setState(() {
        _links = links;
        _loading = false;
      });
    } catch (error) {
      if (_disposed) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  bool _noteExists(String notePath) {
    return FileManager.doesFileExist(notePath + Editor.extension) ||
        FileManager.doesFileExist(notePath + Editor.extensionOldJson);
  }

  Future<void> _open(String notePath) async {
    if (!_noteExists(notePath)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('这份笔记文件已不存在，可以点击右侧按钮清理关联。')),
        );
      return;
    }
    await context.push(RoutePaths.editFilePath(notePath));
    if (mounted) await _load();
  }

  Future<void> _removeMissingLink(String notePath) async {
    try {
      await widget.dataLayer.repository.deleteNoteLinks(notePath);
      if (mounted) await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('清理关联失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      key: ValueKey(
        'study-related-notes-${widget.itemType.wireName}-${widget.itemId}',
      ),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.note_alt_outlined, color: colors.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _loading ? '关联笔记' : '关联笔记（${_links.length}）',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '刷新关联笔记',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
            if (_loading && _links.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              )
            else if (_error != null)
              Row(
                children: [
                  Expanded(child: Text('读取关联笔记失败：$_error')),
                  TextButton(onPressed: _load, child: const Text('重试')),
                ],
              )
            else if (_links.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '还没有笔记引用这个'
                  '${widget.itemType == StudyNoteItemType.knowledgePoint ? '知识点' : '题目'}。'
                  '可在学习库多选生成笔记，或在已有笔记中选择“插入学习库引用”。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              )
            else
              for (final link in _links)
                _RelatedNoteTile(
                  key: ValueKey('study-related-note-${link.notePath}'),
                  title: p.basename(link.notePath),
                  notePath: link.notePath,
                  exists: _noteExists(link.notePath),
                  onOpen: () => _open(link.notePath),
                  onRemoveMissing: () => _removeMissingLink(link.notePath),
                ),
          ],
        ),
      ),
    );
  }
}

class _RelatedNoteTile extends StatelessWidget {
  const _RelatedNoteTile({
    super.key,
    required this.title,
    required this.notePath,
    required this.exists,
    required this.onOpen,
    required this.onRemoveMissing,
  });

  final String title;
  final String notePath;
  final bool exists;
  final VoidCallback onOpen;
  final VoidCallback onRemoveMissing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        exists ? Icons.description_outlined : Icons.broken_image_outlined,
        color: exists ? colors.primary : colors.error,
      ),
      title: Text(title),
      subtitle: Text(
        exists ? notePath : '笔记文件已不存在：$notePath',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: exists ? colors.onSurfaceVariant : colors.error,
        ),
      ),
      trailing: exists
          ? Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant)
          : TextButton(onPressed: onRemoveMissing, child: const Text('清理关联')),
      onTap: exists ? onOpen : null,
    );
  }
}
