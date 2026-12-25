import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/study/notes/study_note_picker_controller.dart';
import 'package:saber/study/questions/question_list_page.dart'
    show studyQuestionTypeLabel;
import 'package:study_core/study_core.dart';

class StudyNoteReferencePickerPage extends StatefulWidget {
  const StudyNoteReferencePickerPage({
    super.key,
    required this.repository,
    this.showTitleField = false,
    this.confirmLabel = '确定',
    this.initialIncludeAnswers = true,
  });

  final StudyRepository repository;
  final bool showTitleField;
  final String confirmLabel;
  final bool initialIncludeAnswers;

  @override
  State<StudyNoteReferencePickerPage> createState() =>
      _StudyNoteReferencePickerPageState();
}

class _StudyNoteReferencePickerPageState
    extends State<StudyNoteReferencePickerPage>
    with SingleTickerProviderStateMixin {
  late final StudyNotePickerController _controller;
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  Timer? _debounce;
  bool _includeAnswers = true;

  @override
  void initState() {
    super.initState();
    _controller = StudyNotePickerController(widget.repository);
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    _includeAnswers = widget.initialIncludeAnswers;
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _searchController.dispose();
    _titleController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) _controller.setQuery(value);
    });
  }

  void _confirm() {
    if (_controller.selected.isEmpty) return;
    Navigator.of(context).pop(
      StudyNotePickerSelection(
        items: _controller.selected,
        includeAnswers: _includeAnswers,
        title: _titleController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('选择学习库内容')),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => _buildBody(context),
        ),
      ),
      bottomNavigationBar: _buildBottomBar(context),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CheckboxListTile(
                key: const ValueKey('study-note-include-answers'),
                value: _includeAnswers,
                onChanged: (value) =>
                    setState(() => _includeAnswers = value ?? true),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('题目包含答案与原解析（有则写）'),
                subtitle: const Text(
                  '知识点写入标题、摘要、正文；题目写入题干、选项、答案、原解析；不写入 AI 解析。',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(height: 4),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => FilledButton.icon(
                  key: const ValueKey('study-note-confirm'),
                  onPressed: _controller.selectedCount == 0 ? null : _confirm,
                  icon: const Icon(Icons.note_add_outlined),
                  label: Text(
                    _controller.selectedCount == 0
                        ? '${widget.confirmLabel}（请先选择内容）'
                        : '${widget.confirmLabel}（${_controller.selectedCount} 项）',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    if (_controller.loading &&
        _controller.knowledgePointCount == 0 &&
        _controller.questionCount == 0) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_controller.error != null &&
        _controller.knowledgePointCount == 0 &&
        _controller.questionCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              const Text('读取学习库内容失败'),
              const SizedBox(height: 8),
              Text(
                '${_controller.error}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _controller.load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final points = _controller.visibleKnowledgePoints;
    final questions = _controller.visibleQuestions;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              if (widget.showTitleField) ...[
                TextField(
                  key: const ValueKey('study-note-title'),
                  controller: _titleController,
                  maxLength: 72,
                  decoration: const InputDecoration(
                    labelText: '笔记标题（可选）',
                    hintText: '留空则自动命名为“学习笔记”并确保不重名',
                    prefixIcon: Icon(Icons.title_rounded),
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                key: const ValueKey('study-note-picker-search'),
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: '搜索知识点（标题/正文/关键词）或题目（题干/选项/ID）',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          onPressed: () {
                            _debounce?.cancel();
                            _searchController.clear();
                            _controller.setQuery('');
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '已选 ${_controller.selectedCount} 项'
                      '（知识点 ${_controller.selectedKnowledgePointCount} · '
                      '题目 ${_controller.selectedQuestionCount}）',
                      key: const ValueKey('study-note-picker-selected-count'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('study-note-picker-select-all'),
                    onPressed:
                        _controller.selectedCount == 0 &&
                            points.isEmpty &&
                            questions.isEmpty
                        ? null
                        : () {
                            if (_tabController.index == 0) {
                              _controller.addAllVisibleKnowledgePoints();
                            } else {
                              _controller.addAllVisibleQuestions();
                            }
                          },
                    child: Text(
                      _tabController.index == 0 ? '全选可见知识点' : '全选可见题目',
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('study-note-picker-clear'),
                    onPressed: _controller.selectedCount == 0
                        ? null
                        : _controller.clearSelection,
                    child: const Text('清空'),
                  ),
                ],
              ),
            ],
          ),
        ),
        TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: '知识点（${_controller.knowledgePointCount}）'),
            Tab(text: '题目（${_controller.questionCount}）'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              points.isEmpty
                  ? const _PickerEmpty(label: '没有匹配的知识点')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 16),
                      itemCount: points.length,
                      itemBuilder: (context, index) {
                        final point = points[index];
                        final selected = _controller.isSelected(
                          StudyNoteItemType.knowledgePoint,
                          point.id,
                        );
                        return CheckboxListTile(
                          key: ValueKey('study-note-picker-kp-${point.id}'),
                          value: selected,
                          onChanged: (_) => _controller.toggle(
                            StudyNoteItemType.knowledgePoint,
                            point.id,
                          ),
                          title: Text(point.title),
                          subtitle: Text(
                            '${point.grade} · ${point.subject}'
                            '${point.chapterPath.isEmpty ? '' : ' · ${point.chapterPath.join(' / ')}'}'
                            '${point.id.isEmpty ? '' : ' · ${point.id}'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        );
                      },
                    ),
              questions.isEmpty
                  ? const _PickerEmpty(label: '没有匹配的题目')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 16),
                      itemCount: questions.length,
                      itemBuilder: (context, index) {
                        final question = questions[index];
                        final selected = _controller.isSelected(
                          StudyNoteItemType.question,
                          question.id,
                        );
                        return CheckboxListTile(
                          key: ValueKey(
                            'study-note-picker-question-${question.id}',
                          ),
                          value: selected,
                          onChanged: (_) => _controller.toggle(
                            StudyNoteItemType.question,
                            question.id,
                          ),
                          title: Text(
                            _controller.questionTitle(question),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${studyQuestionTypeLabel(question.type)} · ${question.stem}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        );
                      },
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PickerEmpty extends StatelessWidget {
  const _PickerEmpty({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 42,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 10),
            Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
