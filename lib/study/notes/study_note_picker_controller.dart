import 'package:flutter/foundation.dart';
import 'package:study_core/study_core.dart';

/// Shared data and selection state for the mixed knowledge-point/question
/// picker used both when generating a new note and when inserting references
/// into an existing note.
class StudyNotePickerController extends ChangeNotifier {
  StudyNotePickerController(this._repository);

  final StudyRepository _repository;
  bool _loading = true;
  Object? _error;
  bool _disposed = false;
  List<KnowledgePoint> _knowledgePoints = const [];
  List<Question> _questions = const [];
  List<QuestionPaper> _papers = const [];
  Map<String, QuestionPaper> _paperById = const {};
  final List<StudyNoteReference> _selected = [];
  String _query = '';

  bool get loading => _loading;
  Object? get error => _error;
  List<KnowledgePoint> get knowledgePoints => _knowledgePoints;
  List<Question> get questions => _questions;
  List<QuestionPaper> get papers => _papers;
  String get query => _query;
  List<StudyNoteReference> get selected => List.unmodifiable(_selected);
  int get selectedCount => _selected.length;
  int get knowledgePointCount => _knowledgePoints.length;
  int get questionCount => _questions.length;
  int get selectedKnowledgePointCount => _selected
      .where((item) => item.itemType == StudyNoteItemType.knowledgePoint)
      .length;
  int get selectedQuestionCount => _selected
      .where((item) => item.itemType == StudyNoteItemType.question)
      .length;

  QuestionPaper? paperFor(Question question) => _paperById[question.paperId];

  String questionTitle(Question question) {
    final paper = paperFor(question);
    final paperTitle = paper?.title.trim();
    final order = question.order == null ? '' : ' · 第 ${question.order} 题';
    final base = (paperTitle == null || paperTitle.isEmpty)
        ? question.id
        : paperTitle;
    return '$base$order';
  }

  List<KnowledgePoint> get visibleKnowledgePoints {
    final search = _query.trim().toLowerCase();
    if (search.isEmpty) return _knowledgePoints;
    return _knowledgePoints
        .where((point) {
          final haystack = [
            point.id,
            point.title,
            point.grade,
            point.subject,
            point.textbookVersion ?? '',
            point.volume ?? '',
            point.summary ?? '',
            point.content,
            point.keywords.join(' '),
            point.chapterPath.join(' '),
          ].join('\n').toLowerCase();
          return haystack.contains(search);
        })
        .toList(growable: false);
  }

  List<Question> get visibleQuestions {
    final search = _query.trim().toLowerCase();
    if (search.isEmpty) return _questions;
    return _questions
        .where((question) {
          final paper = paperFor(question);
          final haystack = [
            question.id,
            question.stem,
            question.section ?? '',
            question.answer ?? '',
            question.explanation ?? '',
            question.type.wireName,
            paper?.title ?? '',
            paper?.grade ?? '',
            paper?.subject ?? '',
            for (final option in question.options)
              '${option.label} ${option.text}',
          ].join('\n').toLowerCase();
          return haystack.contains(search);
        })
        .toList(growable: false);
  }

  bool isSelected(StudyNoteItemType type, String id) {
    return _selected.any((item) => item.itemType == type && item.itemId == id);
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    _notify();
    try {
      final points = await _repository.getAllKnowledgePoints();
      final papers = await _repository.getAllPapers();
      final questions = <Question>[];
      for (var offset = 0; ; offset += 500) {
        final page = await _repository.listQuestions(
          limit: 500,
          offset: offset,
        );
        questions.addAll(page);
        if (page.length < 500) break;
      }
      if (_disposed) return;
      _knowledgePoints = List.unmodifiable(points);
      _papers = List.unmodifiable(papers);
      _paperById = {for (final paper in papers) paper.id: paper};
      _questions = List.unmodifiable(questions);
      _loading = false;
      _notify();
    } catch (error) {
      if (_disposed) return;
      _loading = false;
      _error = error;
      _notify();
    }
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    _notify();
  }

  void toggle(StudyNoteItemType type, String id) {
    final index = _selected.indexWhere(
      (item) => item.itemType == type && item.itemId == id,
    );
    if (index >= 0) {
      _selected.removeAt(index);
    } else {
      _selected.add(StudyNoteReference(itemType: type, itemId: id));
    }
    _notify();
  }

  void addAllVisibleKnowledgePoints() {
    _addAll(
      visibleKnowledgePoints.map(
        (point) => StudyNoteReference(
          itemType: StudyNoteItemType.knowledgePoint,
          itemId: point.id,
        ),
      ),
    );
  }

  void addAllVisibleQuestions() {
    _addAll(
      visibleQuestions.map(
        (question) => StudyNoteReference(
          itemType: StudyNoteItemType.question,
          itemId: question.id,
        ),
      ),
    );
  }

  void _addAll(Iterable<StudyNoteReference> candidates) {
    var changed = false;
    for (final item in candidates) {
      if (!isSelected(item.itemType, item.itemId)) {
        _selected.add(item);
        changed = true;
      }
    }
    if (changed) _notify();
  }

  void clearSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class StudyNotePickerSelection {
  const StudyNotePickerSelection({
    required this.items,
    required this.includeAnswers,
    required this.title,
  });

  final List<StudyNoteReference> items;
  final bool includeAnswers;
  final String title;
}
