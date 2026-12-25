import 'package:flutter/foundation.dart';
import 'package:study_core/study_core.dart';

/// State and filtering logic for the question-bank list.
class QuestionListController extends ChangeNotifier {
  QuestionListController(this._repository);

  static const int _pageSize = 200;

  final StudyRepository _repository;
  List<Question> _questions = const [];
  List<Question> _visible = const [];
  List<QuestionPaper> _papers = const [];
  Map<String, QuestionPaper> _paperById = const {};
  List<String> _grades = const [];
  List<String> _subjects = const [];
  List<StudyQuestionType> _types = const [];
  bool _loading = true;
  Object? _error;
  String? _grade;
  String? _subject;
  String? _paperId;
  StudyQuestionType? _questionType;
  String _query = '';
  int _loadToken = 0;

  bool get loading => _loading;
  Object? get error => _error;
  List<Question> get allQuestions => _questions;
  List<Question> get visibleQuestions => _visible;
  List<QuestionPaper> get papers => _papers;
  List<String> get grades => _grades;
  List<String> get subjects => _subjects;
  List<StudyQuestionType> get questionTypes => _types;
  String? get grade => _grade;
  String? get subject => _subject;
  String? get paperId => _paperId;
  StudyQuestionType? get questionType => _questionType;
  String get query => _query;
  int get totalCount => _questions.length;
  int get filteredCount => _visible.length;

  bool get hasActiveFilters =>
      _grade != null ||
      _subject != null ||
      _paperId != null ||
      _questionType != null ||
      _query.trim().isNotEmpty;

  QuestionPaper? paperForQuestion(Question question) =>
      _paperById[question.paperId];

  bool hasAiExplanation(Question question) {
    final personal = question.personal;
    if (personal == null) return false;
    return personal.aiGenerations.any((generation) => generation.adopted);
  }

  Future<void> load() async {
    final token = ++_loadToken;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final papers = await _repository.getAllPapers();
      final paperById = {for (final paper in papers) paper.id: paper};
      final questions = <Question>[];
      for (var offset = 0; ; offset += _pageSize) {
        final page = await _repository.listQuestions(
          limit: _pageSize,
          offset: offset,
          includePersonal: true,
        );
        questions.addAll(page);
        if (page.length < _pageSize) break;
      }
      if (token != _loadToken) return;
      _papers = List.unmodifiable(papers);
      _paperById = Map.unmodifiable(paperById);
      _questions = List.unmodifiable(questions);
      _loading = false;
      _rebuildFacets();
      _applyFilters();
      notifyListeners();
    } catch (error) {
      if (token != _loadToken) return;
      _loading = false;
      _error = error;
      notifyListeners();
    }
  }

  void setGrade(String? value) {
    if (value != null && value.isEmpty) value = null;
    if (_grade == value) return;
    _grade = value;
    _applyFilters();
    notifyListeners();
  }

  void setSubject(String? value) {
    if (value != null && value.isEmpty) value = null;
    if (_subject == value) return;
    _subject = value;
    _applyFilters();
    notifyListeners();
  }

  void setPaperId(String? value) {
    if (value != null && value.isEmpty) value = null;
    if (_paperId == value) return;
    _paperId = value;
    _applyFilters();
    notifyListeners();
  }

  void setQuestionType(StudyQuestionType? value) {
    if (_questionType == value) return;
    _questionType = value;
    _applyFilters();
    notifyListeners();
  }

  void setQuery(String value) {
    if (_query == value) return;
    _query = value;
    _applyFilters();
    notifyListeners();
  }

  void clearFilters() {
    if (!hasActiveFilters) return;
    _grade = null;
    _subject = null;
    _paperId = null;
    _questionType = null;
    _query = '';
    _applyFilters();
    notifyListeners();
  }

  void _rebuildFacets() {
    final questionPaperIds = {
      for (final question in _questions) question.paperId,
    };
    final activePapers = _papers
        .where((paper) => questionPaperIds.contains(paper.id))
        .toList(growable: false);
    final grades = <String>{for (final paper in activePapers) paper.grade};
    final subjects = <String>{for (final paper in activePapers) paper.subject};
    final types = <StudyQuestionType>{
      for (final question in _questions) question.type,
    };
    _grades = List.unmodifiable(grades.toList()..sort());
    _subjects = List.unmodifiable(subjects.toList()..sort());
    _types = List.unmodifiable(StudyQuestionType.values.where(types.contains));
    _papers = List.unmodifiable(activePapers);

    if (_grade != null && !_grades.contains(_grade)) _grade = null;
    if (_subject != null && !_subjects.contains(_subject)) _subject = null;
    if (_paperId != null && !questionPaperIds.contains(_paperId)) {
      _paperId = null;
    }
    if (_questionType != null && !types.contains(_questionType)) {
      _questionType = null;
    }
  }

  void _applyFilters() {
    final search = _query.trim().toLowerCase();
    _visible = List.unmodifiable(
      _questions
          .where((question) {
            final paper = _paperById[question.paperId];
            if (_grade != null && paper?.grade != _grade) return false;
            if (_subject != null && paper?.subject != _subject) return false;
            if (_paperId != null && question.paperId != _paperId) return false;
            if (_questionType != null && question.type != _questionType) {
              return false;
            }
            if (search.isEmpty) return true;
            final searchable = <String>[
              question.id,
              question.stem,
              question.section ?? '',
              question.answer ?? '',
              question.explanation ?? '',
              for (final option in question.options)
                '${option.label} ${option.text}',
              paper?.title ?? '',
            ].join('\n').toLowerCase();
            return searchable.contains(search);
          })
          .toList(growable: false),
    );
  }
}
