import 'package:flutter/foundation.dart';
import 'package:study_core/study_core.dart';

/// One node in the chapter tree derived from imported knowledge points.
class KnowledgeChapterNode {
  KnowledgeChapterNode({required this.label, required this.path})
    : children = <KnowledgeChapterNode>[];

  final String label;
  final List<String> path;
  final List<KnowledgeChapterNode> children;
  int count = 0;
}

/// State and filtering logic for the knowledge list.
///
/// The repository's paged API is used to load bounded pages. Filtering,
/// chapter grouping and search then run over the in-memory snapshot so chapter
/// counts remain consistent across all visible points. The list itself is
/// rendered lazily with `ListView.builder`.
class KnowledgeListController extends ChangeNotifier {
  KnowledgeListController(this._repository);

  static const int _pageSize = 200;

  final StudyRepository _repository;

  List<KnowledgePoint> _points = const [];
  List<KnowledgePoint> _visible = const [];
  List<String> _grades = const [];
  List<String> _subjects = const [];
  List<KnowledgeChapterNode> _chapters = const [];
  int _uncategorizedCount = 0;
  bool _loading = true;
  Object? _error;
  String? _grade;
  String? _subject;
  String? _query;
  List<String>? _chapterPath;
  int _loadToken = 0;

  bool get loading => _loading;
  Object? get error => _error;
  List<KnowledgePoint> get allPoints => _points;
  List<KnowledgePoint> get visiblePoints => _visible;
  List<String> get grades => _grades;
  List<String> get subjects => _subjects;
  List<KnowledgeChapterNode> get chapters => _chapters;
  int get uncategorizedCount => _uncategorizedCount;
  String? get grade => _grade;
  String? get subject => _subject;
  String get query => _query ?? '';
  List<String>? get selectedChapterPath => _chapterPath;
  int get totalCount => _points.length;
  int get filteredCount => _visible.length;

  bool get hasActiveFilters =>
      _grade != null ||
      _subject != null ||
      _chapterPath != null ||
      (_query?.trim().isNotEmpty ?? false);

  int get baseCount => _points
      .where(
        (point) =>
            (_grade == null || point.grade == _grade) &&
            (_subject == null || point.subject == _subject),
      )
      .length;

  String get chapterLabel {
    final path = _chapterPath;
    if (path == null) return '全部章节';
    if (path.isEmpty) return '未分章节';
    return path.join(' / ');
  }

  Future<void> load() async {
    final token = ++_loadToken;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final points = <KnowledgePoint>[];
      for (var offset = 0; ; offset += _pageSize) {
        final page = await _repository.listKnowledgePoints(
          limit: _pageSize,
          offset: offset,
        );
        points.addAll(page);
        if (page.length < _pageSize) break;
      }
      if (token != _loadToken) return;
      _points = List.unmodifiable(points);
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
    _rebuildFacets();
    _applyFilters();
    notifyListeners();
  }

  void setSubject(String? value) {
    if (value != null && value.isEmpty) value = null;
    if (_subject == value) return;
    _subject = value;
    _rebuildFacets();
    _applyFilters();
    notifyListeners();
  }

  void setChapterPath(List<String>? path) {
    final next = path == null ? null : List<String>.unmodifiable(path);
    if (listEquals(_chapterPath, next)) return;
    _chapterPath = next;
    _applyFilters();
    notifyListeners();
  }

  void setQuery(String value) {
    if ((_query ?? '') == value) return;
    _query = value;
    _applyFilters();
    notifyListeners();
  }

  void clearFilters() {
    if (!hasActiveFilters) return;
    _grade = null;
    _subject = null;
    _chapterPath = null;
    _query = '';
    _rebuildFacets();
    _applyFilters();
    notifyListeners();
  }

  void _rebuildFacets() {
    final grades = <String>{};
    final subjects = <String>{};
    for (final point in _points) {
      grades.add(point.grade);
      subjects.add(point.subject);
    }
    _grades = List.unmodifiable(grades.toList()..sort());
    _subjects = List.unmodifiable(subjects.toList()..sort());

    if (_grade != null && !_grades.contains(_grade)) _grade = null;
    if (_subject != null && !_subjects.contains(_subject)) _subject = null;

    final roots = <KnowledgeChapterNode>[];
    final rootByLabel = <String, KnowledgeChapterNode>{};
    final childByLabel =
        <KnowledgeChapterNode, Map<String, KnowledgeChapterNode>>{};
    var uncategorized = 0;

    for (final point in _points) {
      if (_grade != null && point.grade != _grade) continue;
      if (_subject != null && point.subject != _subject) continue;
      if (point.chapterPath.isEmpty) {
        uncategorized++;
        continue;
      }
      KnowledgeChapterNode? parent;
      for (var depth = 0; depth < point.chapterPath.length; depth++) {
        final label = point.chapterPath[depth];
        final siblings = parent == null ? roots : parent.children;
        final map = parent == null
            ? rootByLabel
            : childByLabel.putIfAbsent(parent, () => {});
        var node = map[label];
        if (node == null) {
          node = KnowledgeChapterNode(
            label: label,
            path: List.unmodifiable(point.chapterPath.sublist(0, depth + 1)),
          );
          map[label] = node;
          siblings.add(node);
        }
        node.count++;
        parent = node;
      }
    }

    _chapters = List.unmodifiable(roots);
    _uncategorizedCount = uncategorized;

    final selected = _chapterPath;
    if (selected != null) {
      final stillExists = selected.isEmpty
          ? uncategorized > 0
          : _containsPath(_chapters, selected);
      if (!stillExists) _chapterPath = null;
    }
  }

  void _applyFilters() {
    final query = (_query ?? '').trim().toLowerCase();
    _visible = List.unmodifiable(
      _points
          .where((point) {
            if (_grade != null && point.grade != _grade) return false;
            if (_subject != null && point.subject != _subject) return false;
            final selected = _chapterPath;
            if (selected != null) {
              if (selected.isEmpty) {
                if (point.chapterPath.isNotEmpty) return false;
              } else if (!_startsWith(point.chapterPath, selected)) {
                return false;
              }
            }
            if (query.isEmpty) return true;
            final searchable = [
              point.title,
              point.summary ?? '',
              point.content,
              point.keywords.join(' '),
              point.chapterPath.join(' '),
            ].join('\n').toLowerCase();
            return searchable.contains(query);
          })
          .toList(growable: false),
    );
  }

  bool _containsPath(List<KnowledgeChapterNode> nodes, List<String> path) {
    for (final node in nodes) {
      if (listEquals(node.path, path)) return true;
      if (_containsPath(node.children, path)) return true;
    }
    return false;
  }

  bool _startsWith(List<String> path, List<String> prefix) {
    if (path.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (path[i] != prefix[i]) return false;
    }
    return true;
  }
}
