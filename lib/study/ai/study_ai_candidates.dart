import 'package:study_core/study_core.dart';

/// Selects a small, local-only context for one AI analysis request.
///
/// Existing confirmed links are always preferred. Remaining candidates must be
/// from the same grade and subject and are ranked by simple title/keyword/
/// chapter substring matching against the question stem and options. This is
/// deliberately not a vector search.
List<KnowledgePoint> selectStudyAiCandidates({
  required Question question,
  required String grade,
  required String subject,
  required List<KnowledgePoint> knowledgePoints,
  List<String> existingLinkedIds = const [],
  int maxCandidates = 8,
}) {
  final byId = {for (final point in knowledgePoints) point.id: point};
  final selected = <KnowledgePoint>[];
  final seen = <String>{};
  for (final id in existingLinkedIds) {
    final point = byId[id];
    if (point != null && seen.add(id)) selected.add(point);
  }
  final remainingSlots = maxCandidates - selected.length;
  if (remainingSlots <= 0) return selected;

  final questionText = <String>[
    question.stem,
    question.section ?? '',
    for (final option in question.options) '${option.label} ${option.text}',
  ].join(' ').toLowerCase();

  final scored = <(KnowledgePoint, int)>[];
  for (final point in knowledgePoints) {
    if (seen.contains(point.id)) continue;
    if (point.grade != grade || point.subject != subject) continue;
    var score = 0;
    final title = point.title.toLowerCase().trim();
    if (title.isNotEmpty && questionText.contains(title)) score += 4;
    for (final keyword in point.keywords) {
      final term = keyword.toLowerCase().trim();
      if (term.isNotEmpty && questionText.contains(term)) score += 2;
    }
    if (point.chapterPath.isNotEmpty) {
      final chapter = point.chapterPath.last.toLowerCase();
      if (chapter.isNotEmpty && questionText.contains(chapter)) score += 1;
    }
    scored.add((point, score));
  }
  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    return a.$1.id.compareTo(b.$1.id);
  });
  for (final entry in scored.take(remainingSlots)) {
    selected.add(entry.$1);
  }
  return List.unmodifiable(selected);
}
