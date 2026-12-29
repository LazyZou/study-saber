import 'package:material_ui/material_ui.dart';

/// Full-page empty state for the study list pages, with either a
/// clear-filters action (filtered result empty) or an import action.
class StudyEmptyState extends StatelessWidget {
  const StudyEmptyState({
    super.key,
    required this.hasAnyItems,
    required this.hasActiveFilters,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.filteredEmptyTitle,
    required this.emptyDescription,
    required this.importButtonKey,
    required this.importButtonLabel,
    required this.clearButtonKey,
    required this.onImport,
    required this.onClearFilters,
  });

  final bool hasAnyItems;
  final bool hasActiveFilters;
  final IconData emptyIcon;
  final String emptyTitle;
  final String filteredEmptyTitle;
  final String emptyDescription;
  final Key importButtonKey;
  final String importButtonLabel;
  final Key clearButtonKey;
  final VoidCallback onImport;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredEmpty = hasAnyItems && hasActiveFilters;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                filteredEmpty ? Icons.search_off_rounded : emptyIcon,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 14),
              Text(
                filteredEmpty ? filteredEmptyTitle : emptyTitle,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                filteredEmpty ? '试试更换关键词，或清除当前筛选条件。' : emptyDescription,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              if (filteredEmpty)
                OutlinedButton.icon(
                  key: clearButtonKey,
                  onPressed: onClearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: const Text('清除筛选'),
                )
              else
                FilledButton.icon(
                  key: importButtonKey,
                  onPressed: onImport,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: Text(importButtonLabel),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-page load failure state with a retry button.
class StudyLoadErrorState extends StatelessWidget {
  const StudyLoadErrorState({
    super.key,
    required this.error,
    required this.title,
    required this.onRetry,
    this.retryButtonKey,
  });

  final Object error;
  final String title;
  final VoidCallback onRetry;
  final Key? retryButtonKey;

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
            Text(title, style: theme.textTheme.titleLarge),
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
              key: retryButtonKey,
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