import 'package:material_ui/material_ui.dart';
import 'package:saber/study/widgets/study_tile_tag.dart';
import 'package:study_core/study_core.dart';

/// List tile for one knowledge point: title, key toggle, difficulty,
/// metadata tags, chapter path, summary and keywords.
class KnowledgeTile extends StatelessWidget {
  const KnowledgeTile({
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
                  StudyTileTag(label: point.grade),
                  StudyTileTag(label: point.subject),
                  if (point.textbookVersion != null)
                    StudyTileTag(label: point.textbookVersion!),
                  if (point.volume != null) StudyTileTag(label: point.volume!),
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