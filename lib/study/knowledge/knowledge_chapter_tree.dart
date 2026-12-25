import 'package:material_ui/material_ui.dart';
import 'package:saber/study/knowledge/knowledge_list_controller.dart';

/// Expandable chapter browser shared by wide layouts and the mobile sheet.
class KnowledgeChapterTree extends StatefulWidget {
  const KnowledgeChapterTree({
    super.key,
    required this.chapters,
    required this.totalCount,
    required this.uncategorizedCount,
    required this.selectedPath,
    required this.onSelected,
  });

  final List<KnowledgeChapterNode> chapters;
  final int totalCount;
  final int uncategorizedCount;
  final List<String>? selectedPath;
  final ValueChanged<List<String>?> onSelected;

  @override
  State<KnowledgeChapterTree> createState() => _KnowledgeChapterTreeState();
}

class _KnowledgeChapterTreeState extends State<KnowledgeChapterTree> {
  final Set<String> _collapsed = <String>{};

  String _keyOf(List<String> path) => path.join('\u0000');

  List<Widget> _buildNodes(
    List<KnowledgeChapterNode> nodes,
    ThemeData theme,
    int depth,
  ) {
    final rows = <Widget>[];
    for (final node in nodes) {
      final key = _keyOf(node.path);
      final hasChildren = node.children.isNotEmpty;
      final collapsed = _collapsed.contains(key);
      rows.add(
        _ChapterTreeRow(
          key: ValueKey('chapter-${node.path.join('/')}'),
          label: node.label,
          count: node.count,
          depth: depth,
          selected: _samePath(widget.selectedPath, node.path),
          icon: hasChildren
              ? Icons.folder_outlined
              : Icons.description_outlined,
          trailing: hasChildren
              ? IconButton(
                  key: ValueKey('chapter-toggle-${node.path.join('/')}'),
                  tooltip: collapsed ? '展开章节' : '折叠章节',
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  icon: Icon(
                    collapsed
                        ? Icons.chevron_right_rounded
                        : Icons.expand_more_rounded,
                  ),
                  onPressed: () {
                    setState(() {
                      if (collapsed) {
                        _collapsed.remove(key);
                      } else {
                        _collapsed.add(key);
                      }
                    });
                  },
                )
              : null,
          onTap: () => widget.onSelected(node.path),
        ),
      );
      if (hasChildren && !collapsed) {
        rows.addAll(_buildNodes(node.children, theme, depth + 1));
      }
    }
    return rows;
  }

  bool _samePath(List<String>? a, List<String> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        _ChapterTreeRow(
          key: const ValueKey('chapter-all'),
          label: '全部章节',
          count: widget.totalCount,
          depth: 0,
          selected: widget.selectedPath == null,
          icon: Icons.library_books_outlined,
          onTap: () => widget.onSelected(null),
        ),
        if (widget.uncategorizedCount > 0)
          _ChapterTreeRow(
            key: const ValueKey('chapter-uncategorized'),
            label: '未分章节',
            count: widget.uncategorizedCount,
            depth: 0,
            selected: widget.selectedPath?.isEmpty ?? false,
            icon: Icons.folder_off_outlined,
            onTap: () => widget.onSelected(const []),
          ),
        ..._buildNodes(widget.chapters, theme, 0),
      ],
    );
  }
}

class _ChapterTreeRow extends StatelessWidget {
  const _ChapterTreeRow({
    super.key,
    required this.label,
    required this.count,
    required this.depth,
    required this.selected,
    required this.icon,
    required this.onTap,
    this.trailing,
  });

  final String label;
  final int count;
  final int depth;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Material(
        color: selected ? colors.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(8 + depth * 18.0, 6, 2, 6),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected
                      ? colors.onSecondaryContainer
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? colors.onSecondaryContainer
                          : colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '$count',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selected
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
