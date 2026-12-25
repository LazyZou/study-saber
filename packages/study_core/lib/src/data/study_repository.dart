import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';

import 'study_database.dart';
import 'study_models.dart';

class StudyAssetRecord {
  const StudyAssetRecord({
    required this.id,
    required this.sha256,
    required this.mime,
    required this.byteSize,
    required this.localPath,
  });

  final String id;
  final String sha256;
  final String mime;
  final int byteSize;
  final String localPath;
}

/// Read/query facade over the study database. All list methods are bounded;
/// callers can request subsequent pages with [offset].
class StudyRepository {
  StudyRepository(this.studyDatabase);

  final StudyDatabase studyDatabase;
  Database get _db => studyDatabase.database;

  Future<KnowledgePoint?> getKnowledgePoint(String id) async {
    final rows = await _db.query(
      'knowledge_points',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _knowledgePointFromRow(rows.first);
  }

  Future<List<KnowledgePoint>> listKnowledgePoints({
    int limit = 50,
    int offset = 0,
    String? grade,
    String? subject,
    String? query,
  }) {
    return _listKnowledgePoints(
      limit: limit,
      offset: offset,
      grade: grade,
      subject: subject,
      query: query,
    );
  }

  Future<List<KnowledgePoint>> getAllKnowledgePoints() =>
      _listKnowledgePoints();

  Future<List<KnowledgePoint>> _listKnowledgePoints({
    int? limit,
    int offset = 0,
    String? grade,
    String? subject,
    String? query,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (grade != null) {
      where.add('grade = ?');
      args.add(grade);
    }
    if (subject != null) {
      where.add('subject = ?');
      args.add(subject);
    }
    final search = query?.trim();
    if (search != null && search.isNotEmpty) {
      final pattern = '%${_escapeLike(search)}%';
      where.add(
        "(title LIKE ? ESCAPE '\\' OR summary LIKE ? ESCAPE '\\' "
        "OR content LIKE ? ESCAPE '\\' OR keywords_json LIKE ? ESCAPE '\\')",
      );
      args.addAll([pattern, pattern, pattern, pattern]);
    }
    final rows = await _db.query(
      'knowledge_points',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args,
      orderBy: 'grade COLLATE NOCASE, subject COLLATE NOCASE, id',
      limit: limit == null ? null : limit.clamp(1, 500),
      offset: offset < 0 ? 0 : offset,
    );
    return rows.map(_knowledgePointFromRow).toList(growable: false);
  }

  Future<List<QuestionPaper>> listPapers({
    int limit = 100,
    int offset = 0,
  }) async {
    final rows = await _db.query(
      'question_papers',
      orderBy: 'grade COLLATE NOCASE, subject COLLATE NOCASE, id',
      limit: limit.clamp(1, 500),
      offset: offset < 0 ? 0 : offset,
    );
    return rows.map(_paperFromRow).toList(growable: false);
  }

  Future<List<QuestionPaper>> getAllPapers() async {
    final rows = await _db.query(
      'question_papers',
      orderBy: 'grade COLLATE NOCASE, subject COLLATE NOCASE, id',
    );
    return rows.map(_paperFromRow).toList(growable: false);
  }

  Future<QuestionPaper?> getPaper(String id) async {
    final rows = await _db.query(
      'question_papers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _paperFromRow(rows.first);
  }

  Future<Question?> getQuestion(
    String id, {
    bool includePersonal = false,
  }) async {
    final rows = await _db.query(
      'questions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final question = _questionFromRow(rows.first);
    if (!includePersonal) return question;
    final personal = await _personalForQuestion(id);
    return question.withPersonal(personal.isEmpty ? null : personal);
  }

  Future<List<Question>> listQuestions({
    int limit = 50,
    int offset = 0,
    String? paperId,
    String? questionType,
    String? grade,
    String? subject,
    String? query,
    bool includePersonal = false,
  }) {
    return _listQuestions(
      limit: limit,
      offset: offset,
      paperId: paperId,
      questionType: questionType,
      grade: grade,
      subject: subject,
      query: query,
      includePersonal: includePersonal,
    );
  }

  Future<List<Question>> getAllQuestions({bool includePersonal = false}) {
    return _listQuestions(includePersonal: includePersonal);
  }

  Future<List<Question>> _listQuestions({
    int? limit,
    int offset = 0,
    String? paperId,
    String? questionType,
    String? grade,
    String? subject,
    String? query,
    bool includePersonal = false,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (paperId != null) {
      where.add('q.paper_id = ?');
      args.add(paperId);
    }
    if (questionType != null) {
      where.add('q.type = ?');
      args.add(questionType);
    }
    if (grade != null) {
      where.add('p.grade = ?');
      args.add(grade);
    }
    if (subject != null) {
      where.add('p.subject = ?');
      args.add(subject);
    }
    final search = query?.trim();
    if (search != null && search.isNotEmpty) {
      final pattern = '%${_escapeLike(search)}%';
      where.add(
        "(q.stem LIKE ? ESCAPE '\\' OR q.section LIKE ? ESCAPE '\\' "
        "OR q.options_json LIKE ? ESCAPE '\\')",
      );
      args.addAll([pattern, pattern, pattern]);
    }
    final rows = await _db.rawQuery(
      'SELECT q.* FROM questions q '
      'JOIN question_papers p ON p.id = q.paper_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY p.grade COLLATE NOCASE, p.subject COLLATE NOCASE, '
      'q.paper_id, CASE WHEN q.question_order IS NULL THEN 1 ELSE 0 END, '
      'q.question_order, q.id '
      '${limit == null ? '' : 'LIMIT ? OFFSET ?'}',
      [
        ...args,
        if (limit != null) limit.clamp(1, 500),
        if (limit != null) offset < 0 ? 0 : offset,
      ],
    );
    final questions = <Question>[];
    for (final row in rows) {
      final question = _questionFromRow(row);
      if (!includePersonal) {
        questions.add(question);
      } else {
        final personal = await _personalForQuestion(question.id);
        questions.add(
          question.withPersonal(personal.isEmpty ? null : personal),
        );
      }
    }
    return questions;
  }

  /// Returns confirmed linked questions for a knowledge point in the same
  /// order as [listQuestions], without loading personal data.
  Future<List<Question>> listQuestionsForKnowledgePoint(
    String knowledgePointId, {
    int limit = 50,
    int offset = 0,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT q.* FROM questions q '
      'JOIN question_papers p ON p.id = q.paper_id '
      'JOIN question_kp_links l ON l.question_id = q.id '
      'JOIN knowledge_points k ON k.id = l.knowledge_point_id '
      "WHERE l.knowledge_point_id = ? AND l.status = 'confirmed' "
      'ORDER BY p.grade COLLATE NOCASE, p.subject COLLATE NOCASE, '
      'q.paper_id, CASE WHEN q.question_order IS NULL THEN 1 ELSE 0 END, '
      'q.question_order, q.id '
      'LIMIT ? OFFSET ?',
      [knowledgePointId, limit.clamp(1, 500), offset < 0 ? 0 : offset],
    );
    return rows.map(_questionFromRow).toList(growable: false);
  }

  Future<List<PersonalLink>> getPersonalLinks(String questionId) async {
    final rows = await _db.query(
      'question_kp_links',
      where: "question_id = ? AND source != 'imported'",
      whereArgs: [questionId],
      orderBy: 'knowledge_point_id',
    );
    return rows.map(_personalLinkFromRow).toList(growable: false);
  }

  /// Returns all raw link rows, including source/status, ordered by KP ID.
  Future<List<PersonalLink>> getQuestionLinks(String questionId) async {
    final rows = await _db.query(
      'question_kp_links',
      where: 'question_id = ?',
      whereArgs: [questionId],
      orderBy: 'knowledge_point_id',
    );
    return rows.map(_personalLinkFromRow).toList(growable: false);
  }

  /// Effective associations = import declarations (confirmed) plus personal
  /// link rows. A declaration takes precedence if both represent the same pair.
  Future<List<PersonalLink>> getEffectiveLinks(String questionId) async {
    final question = await getQuestion(questionId);
    if (question == null) return const [];
    final declared = question.knowledgePointIds.toSet();
    final links = <String, PersonalLink>{
      for (final id in declared)
        id: PersonalLink(
          knowledgePointId: id,
          source: StudyLinkSource.imported,
          status: StudyLinkStatus.confirmed,
        ),
    };
    for (final link in await getQuestionLinks(questionId)) {
      if (declared.contains(link.knowledgePointId)) continue;
      links.putIfAbsent(link.knowledgePointId, () => link);
    }
    final result = links.values.toList()
      ..sort((a, b) => a.knowledgePointId.compareTo(b.knowledgePointId));
    return result;
  }

  Future<List<AiGeneration>> getAiGenerations(String questionId) async {
    final rows = await _db.query(
      'ai_generations',
      where: 'question_id = ?',
      whereArgs: [questionId],
      orderBy: 'generated_at, id',
    );
    return rows.map(_aiGenerationFromRow).toList(growable: false);
  }

  /// Adds a confirmed manual link for [questionId] and [knowledgePointId].
  ///
  /// Both the question and the knowledge point must already exist. An existing
  /// imported/confirmed row is kept as-is; any other existing row is promoted
  /// to manual/confirmed, replacing its reason and clearing its confidence.
  Future<void> addManualLink(
    String questionId,
    String knowledgePointId, {
    String? reason,
    DateTime? now,
  }) async {
    final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();
    await _db.transaction((txn) async {
      final questionRows = await txn.query(
        'questions',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [questionId],
        limit: 1,
      );
      if (questionRows.isEmpty) {
        throw StateError('题目不存在：$questionId');
      }
      final knowledgePointRows = await txn.query(
        'knowledge_points',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [knowledgePointId],
        limit: 1,
      );
      if (knowledgePointRows.isEmpty) {
        throw StateError('知识点不存在：$knowledgePointId');
      }
      final existingRows = await txn.query(
        'question_kp_links',
        columns: ['source', 'status'],
        where: 'question_id = ? AND knowledge_point_id = ?',
        whereArgs: [questionId, knowledgePointId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        await txn.insert('question_kp_links', {
          'question_id': questionId,
          'knowledge_point_id': knowledgePointId,
          'source': StudyLinkSource.manual.wireName,
          'status': StudyLinkStatus.confirmed.wireName,
          'reason': reason,
          'confidence': null,
          'created_at': timestamp,
          'updated_at': timestamp,
        });
        return;
      }
      final existing = existingRows.first;
      if (existing['source'] == StudyLinkSource.imported.wireName &&
          existing['status'] == StudyLinkStatus.confirmed.wireName) {
        return;
      }
      await txn.update(
        'question_kp_links',
        {
          'source': StudyLinkSource.manual.wireName,
          'status': StudyLinkStatus.confirmed.wireName,
          'reason': reason,
          'confidence': null,
          'updated_at': timestamp,
        },
        where: 'question_id = ? AND knowledge_point_id = ?',
        whereArgs: [questionId, knowledgePointId],
      );
    });
  }

  /// Removes the personal (manual or AI, in any status) link for the pair.
  ///
  /// Imported rows are never removed. Returns whether a row was deleted.
  Future<bool> removePersonalLink(
    String questionId,
    String knowledgePointId,
  ) async {
    final deleted = await _db.delete(
      'question_kp_links',
      where: 'question_id = ? AND knowledge_point_id = ? AND source != ?',
      whereArgs: [
        questionId,
        knowledgePointId,
        StudyLinkSource.imported.wireName,
      ],
    );
    return deleted > 0;
  }

  /// Updates only the status/updated_at of an existing AI link row.
  ///
  /// Manual and imported rows are left untouched and yield `false`.
  Future<bool> updateAiLinkStatus(
    String questionId,
    String knowledgePointId,
    StudyLinkStatus status, {
    DateTime? now,
  }) async {
    final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();
    final updated = await _db.update(
      'question_kp_links',
      {'status': status.wireName, 'updated_at': timestamp},
      where: "question_id = ? AND knowledge_point_id = ? AND source = 'ai'",
      whereArgs: [questionId, knowledgePointId],
    );
    return updated > 0;
  }

  /// Adopts [generation] for [questionId] in a single transaction.
  ///
  /// The previous adopted generation (if any) is demoted, the AI
  /// suggested/ignored links are replaced by the new adopted suggestions, and
  /// confirmed AI/manual/imported links are preserved. Suggestions whose
  /// knowledge point is missing or already linked are skipped.
  Future<void> saveAdoptedAiGeneration(
    String questionId,
    AiGeneration generation, {
    DateTime? now,
  }) async {
    if (!generation.adopted) {
      throw ArgumentError.value(
        generation.adopted,
        'generation.adopted',
        '只能保存已采纳的 AI 生成记录',
      );
    }
    final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();
    await _db.transaction((txn) async {
      final questionRows = await txn.query(
        'questions',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [questionId],
        limit: 1,
      );
      if (questionRows.isEmpty) {
        throw StateError('题目不存在：$questionId');
      }
      await txn.update(
        'ai_generations',
        {'adopted': 0},
        where: 'question_id = ? AND adopted = 1',
        whereArgs: [questionId],
      );
      await txn.insert('ai_generations', {
        'id': generation.id,
        'question_id': questionId,
        'model': generation.model,
        'prompt_version': generation.promptVersion,
        'generated_at': generation.generatedAt,
        'raw_response': generation.rawResponse,
        'answer': generation.answer,
        'explanation_markdown': generation.explanationMarkdown,
        'suggested_links_json': jsonEncode(
          generation.toJson()['suggested_links'],
        ),
        'insufficient_basis': generation.insufficientBasis ? 1 : 0,
        'adopted': 1,
        'created_at': timestamp,
      });
      await txn.delete(
        'question_kp_links',
        where:
            'question_id = ? AND source = ? '
            "AND status IN ('suggested', 'ignored')",
        whereArgs: [questionId, StudyLinkSource.ai.wireName],
      );
      final existingRows = await txn.query(
        'question_kp_links',
        columns: ['knowledge_point_id'],
        where: 'question_id = ?',
        whereArgs: [questionId],
      );
      final existingIds = existingRows
          .map((row) => row['knowledge_point_id']! as String)
          .toSet();
      final seen = <String>{};
      for (final suggestion in generation.suggestedLinks) {
        final knowledgePointId = suggestion.knowledgePointId;
        if (!seen.add(knowledgePointId)) continue;
        if (existingIds.contains(knowledgePointId)) continue;
        final knowledgePointRows = await txn.query(
          'knowledge_points',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [knowledgePointId],
          limit: 1,
        );
        if (knowledgePointRows.isEmpty) continue;
        await txn.insert('question_kp_links', {
          'question_id': questionId,
          'knowledge_point_id': knowledgePointId,
          'source': StudyLinkSource.ai.wireName,
          'status': StudyLinkStatus.suggested.wireName,
          'reason': suggestion.reason,
          'confidence': suggestion.confidence,
          'created_at': timestamp,
          'updated_at': timestamp,
        });
        existingIds.add(knowledgePointId);
      }
    });
  }

  /// Returns the currently adopted AI generation for [questionId], if any.
  Future<AiGeneration?> getAdoptedAiGeneration(String questionId) async {
    final rows = await _db.query(
      'ai_generations',
      where: 'question_id = ? AND adopted = 1',
      whereArgs: [questionId],
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _aiGenerationFromRow(rows.first);
  }

  // ---------------------------------------------------------------------------
  // Note <-> study item links
  // ---------------------------------------------------------------------------

  /// Adds links from [notePath] to [items] in a single transaction.
  ///
  /// The note file and the referenced items do not need to exist (a link may
  /// point at a missing/deleted item so the UI can show it as missing).
  /// [notePath] is stored verbatim: no `.sbn2` extension is appended and the
  /// caller's path form is preserved. Duplicate references, both within
  /// [items] and already stored, are ignored and keep their original
  /// `created_at`. Every newly inserted row shares the timestamp
  /// `(now ?? DateTime.now()).toUtc().toIso8601String()`.
  Future<void> addNoteLinks(
    String notePath,
    Iterable<StudyNoteReference> items, {
    DateTime? now,
  }) async {
    _requireNotePath(notePath);
    final unique = <StudyNoteReference>{};
    for (final item in items) {
      _requireItemId(item.itemId);
      unique.add(item);
    }
    if (unique.isEmpty) return;
    final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();
    await _db.transaction((txn) async {
      for (final item in unique) {
        await txn.rawInsert(
          'INSERT OR IGNORE INTO study_note_links '
          '(note_path, item_type, item_id, created_at) '
          'VALUES (?, ?, ?, ?)',
          [notePath, item.itemType.wireName, item.itemId, timestamp],
        );
      }
    });
  }

  /// Returns every link stored for [notePath].
  ///
  /// Sorted by `created_at ASC, item_type ASC, item_id ASC`. Insertion order is
  /// not persisted, so this is a stable order based on the stored values.
  Future<List<StudyNoteLink>> getNoteLinks(String notePath) async {
    _requireNotePath(notePath);
    final rows = await _db.query(
      'study_note_links',
      where: 'note_path = ?',
      whereArgs: [notePath],
      orderBy: 'created_at ASC, item_type ASC, item_id ASC',
    );
    return rows.map(_noteLinkFromRow).toList(growable: false);
  }

  /// Returns every link pointing at [itemType] + [itemId].
  ///
  /// Sorted by `note_path ASC, created_at ASC` (with item type/id as final
  /// tie-breakers). Type and id are matched independently, so the same id
  /// string on a knowledge point and a question never mixes.
  Future<List<StudyNoteLink>> getLinksForItem(
    StudyNoteItemType itemType,
    String itemId,
  ) async {
    _requireItemId(itemId);
    final rows = await _db.query(
      'study_note_links',
      where: 'item_type = ? AND item_id = ?',
      whereArgs: [itemType.wireName, itemId],
      orderBy: 'note_path ASC, created_at ASC, item_type ASC, item_id ASC',
    );
    return rows.map(_noteLinkFromRow).toList(growable: false);
  }

  /// Moves all links from [oldPath] to [newPath] in a single transaction.
  ///
  /// Paths are stored verbatim (no slash/extension normalization). When
  /// [newPath] already has links, overlapping items are kept at the target
  /// (their `created_at` is preserved by `INSERT OR IGNORE`) while every other
  /// item from both paths is present afterwards. No-op when paths are equal or
  /// [oldPath] has no links.
  Future<void> renameNotePath(String oldPath, String newPath) async {
    _requireNotePath(oldPath);
    _requireNotePath(newPath);
    if (oldPath == newPath) return;
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'study_note_links',
        columns: ['note_path'],
        where: 'note_path = ?',
        whereArgs: [oldPath],
        limit: 1,
      );
      if (existing.isEmpty) return;
      await txn.rawInsert(
        'INSERT OR IGNORE INTO study_note_links '
        '(note_path, item_type, item_id, created_at) '
        'SELECT ?, item_type, item_id, created_at FROM study_note_links '
        'WHERE note_path = ?',
        [newPath, oldPath],
      );
      await txn.delete(
        'study_note_links',
        where: 'note_path = ?',
        whereArgs: [oldPath],
      );
    });
  }

  /// Moves every link in the directory [oldPrefix] to [newPrefix] in a single
  /// transaction.
  ///
  /// Trailing `/` characters are stripped from both prefixes (a lone `/` is
  /// kept). A path matches when it equals the old prefix or starts with
  /// `oldPrefix + '/'`, so `'/dir'` matches `'/dir'`, `'/dir/a'` and
  /// `'/dir/sub/b'`, but not `'/directory/a'`. Matching uses `substr`, not
  /// `LIKE`, so `%` and `_` in paths are literal characters. The remainder
  /// below the old prefix is preserved and joined to the new prefix
  /// (`'/dir/sub/b'` -> `'/new/sub/b'`).
  ///
  /// A prefix of `/` is the root directory: it matches every path that starts
  /// with `/` and maps `'/a/b'` to `'<newPrefix>/a/b'` (or `'/a/b'` when the
  /// new prefix is also `/`); relative paths are not touched.
  ///
  /// Existing target rows are never overwritten: moved rows are inserted with
  /// `INSERT OR IGNORE`, so overlapping links keep the target's `created_at`
  /// and all other items are still moved. Original rows are removed inside the
  /// same transaction first, which also makes moving a directory into its own
  /// descendant (for example `/dir` -> `/dir/archive`) safe.
  Future<void> renameNotePathPrefix(String oldPrefix, String newPrefix) async {
    final oldBase = _normalizePrefix(oldPrefix);
    final newBase = _normalizePrefix(newPrefix);
    if (oldBase == newBase) return;
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'study_note_links',
        columns: ['note_path', 'item_type', 'item_id', 'created_at'],
        where: _prefixWhere(oldBase),
        whereArgs: _prefixArgs(oldBase),
        orderBy: 'note_path ASC, item_type ASC, item_id ASC',
      );
      if (rows.isEmpty) return;
      final moves = <({Map<String, Object?> row, String newPath})>[];
      for (final row in rows) {
        final newPath = _replacePrefix(
          row['note_path']! as String,
          oldBase,
          newBase,
        );
        moves.add((row: row, newPath: newPath));
      }
      // Delete the old rows before inserting their new locations. If the new
      // prefix lies under the old one, inserted rows could otherwise still
      // match the old prefix and be removed again.
      await txn.delete(
        'study_note_links',
        where: _prefixWhere(oldBase),
        whereArgs: _prefixArgs(oldBase),
      );
      for (final move in moves) {
        final row = move.row;
        await txn.rawInsert(
          'INSERT OR IGNORE INTO study_note_links '
          '(note_path, item_type, item_id, created_at) '
          'VALUES (?, ?, ?, ?)',
          [move.newPath, row['item_type'], row['item_id'], row['created_at']],
        );
      }
    });
  }

  /// Deletes all links stored for exactly [notePath] in a single transaction.
  Future<void> deleteNoteLinks(String notePath) async {
    _requireNotePath(notePath);
    await _db.transaction((txn) async {
      await txn.delete(
        'study_note_links',
        where: 'note_path = ?',
        whereArgs: [notePath],
      );
    });
  }

  /// Deletes every link under [prefix] in a single transaction.
  ///
  /// Prefix normalization and matching are the same as
  /// [renameNotePathPrefix]: `'/dir'` matches `'/dir'` and `'/dir/...'` but not
  /// `'/directory/...'`, and trailing `/` are ignored. A root prefix `/`
  /// deletes every link whose `note_path` starts with `/` (all absolute note
  /// paths); relative paths are kept. Empty prefixes throw [ArgumentError]
  /// before touching the database.
  Future<void> deleteNoteLinksPrefix(String prefix) async {
    final base = _normalizePrefix(prefix);
    await _db.transaction((txn) async {
      await txn.rawDelete(
        'DELETE FROM study_note_links WHERE ${_prefixWhere(base)}',
        _prefixArgs(base),
      );
    });
  }

  Future<List<StudyAssetRecord>> getAllAssetRecords() async {
    final rows = await _db.query('study_assets', orderBy: 'id');
    return rows
        .map(
          (row) => StudyAssetRecord(
            id: row['id']! as String,
            sha256: row['sha256']! as String,
            mime: row['mime']! as String,
            byteSize: row['byte_size']! as int,
            localPath: row['local_path']! as String,
          ),
        )
        .toList(growable: false);
  }

  Future<PersonalQuestionData> _personalForQuestion(String questionId) async {
    final links = await getPersonalLinks(questionId);
    final generations = await getAiGenerations(questionId);
    return PersonalQuestionData(links: links, aiGenerations: generations);
  }

  Future<Set<String>> existingKnowledgePointIds() =>
      _ids('SELECT id FROM knowledge_points');

  Future<Set<String>> existingPaperIds() =>
      _ids('SELECT id FROM question_papers');

  Future<Set<String>> existingQuestionIds() => _ids('SELECT id FROM questions');

  Future<Set<String>> existingAssetIds() => _ids('SELECT id FROM study_assets');

  Future<Set<String>> existingAiGenerationIds() =>
      _ids('SELECT id FROM ai_generations');

  Future<Map<String, Set<String>>> existingLinkIds(
    Iterable<String> questionIds,
  ) async {
    final ids = questionIds.toList();
    final result = <String, Set<String>>{};
    for (var start = 0; start < ids.length; start += 400) {
      final chunk = ids.sublist(start, (start + 400).clamp(0, ids.length));
      if (chunk.isEmpty) continue;
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await _db.rawQuery(
        'SELECT question_id, knowledge_point_id FROM question_kp_links '
        'WHERE question_id IN ($placeholders)',
        chunk,
      );
      for (final row in rows) {
        result
            .putIfAbsent(row['question_id']! as String, () => <String>{})
            .add(row['knowledge_point_id']! as String);
      }
    }
    return result;
  }

  Future<int> countKnowledgePoints() => _count('knowledge_points');
  Future<int> countPapers() => _count('question_papers');
  Future<int> countQuestions() => _count('questions');
  Future<int> countLinks() => _count('question_kp_links');
  Future<int> countAiGenerations() => _count('ai_generations');
  Future<int> countAssets() => _count('study_assets');

  Future<int> _count(String table) async {
    final rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM $table');
    return rows.first['c']! as int;
  }

  Future<Set<String>> _ids(String sql) async {
    final rows = await _db.rawQuery(sql);
    return rows.map((row) => row['id']! as String).toSet();
  }

  KnowledgePoint _knowledgePointFromRow(Map<String, Object?> row) {
    return KnowledgePoint(
      id: row['id']! as String,
      grade: row['grade']! as String,
      subject: row['subject']! as String,
      textbookVersion: row['textbook_version'] as String?,
      volume: row['volume'] as String?,
      chapterPath: _decodeStringList(row['chapter_path_json']! as String),
      title: row['title']! as String,
      summary: row['summary'] as String?,
      content: row['content']! as String,
      keywords: _decodeStringList(row['keywords_json']! as String),
      difficulty: row['difficulty'] as int?,
      prerequisiteIds: _decodeStringList(
        row['prerequisite_ids_json']! as String,
      ),
      relatedIds: _decodeStringList(row['related_ids_json']! as String),
      assetIds: _decodeStringList(row['asset_ids_json']! as String),
      source: row['source'] as String?,
    );
  }

  QuestionPaper _paperFromRow(Map<String, Object?> row) {
    return QuestionPaper(
      id: row['id']! as String,
      title: row['title']! as String,
      grade: row['grade']! as String,
      subject: row['subject']! as String,
      term: row['term'] as String?,
      year: row['year'] as int?,
      examType: row['exam_type'] as String?,
      totalScore: row['total_score'] as num?,
      durationMinutes: row['duration_minutes'] as int?,
    );
  }

  Question _questionFromRow(Map<String, Object?> row) {
    final optionsJson =
        jsonDecode(row['options_json']! as String) as List<dynamic>;
    return Question(
      id: row['id']! as String,
      paperId: row['paper_id']! as String,
      type: StudyQuestionType.fromWireName(row['type']! as String),
      section: row['section'] as String?,
      order: row['question_order'] as int?,
      stem: row['stem']! as String,
      options: optionsJson
          .cast<Map<String, dynamic>>()
          .map(QuestionOption.fromJson)
          .toList(growable: false),
      answer: row['answer'] as String?,
      explanation: row['explanation'] as String?,
      knowledgePointIds: _decodeStringList(
        row['knowledge_point_ids_json']! as String,
      ),
      difficulty: row['difficulty'] as int?,
      score: row['score'] as num?,
      assetIds: _decodeStringList(row['asset_ids_json']! as String),
    );
  }

  PersonalLink _personalLinkFromRow(Map<String, Object?> row) {
    return PersonalLink(
      knowledgePointId: row['knowledge_point_id']! as String,
      source: StudyLinkSource.fromWireName(row['source']! as String),
      status: StudyLinkStatus.fromWireName(row['status']! as String),
      reason: row['reason'] as String?,
      confidence: row['confidence'] as num?,
      createdAt: row['created_at'] as String?,
    );
  }

  AiGeneration _aiGenerationFromRow(Map<String, Object?> row) {
    final suggested =
        jsonDecode(row['suggested_links_json']! as String) as List<dynamic>;
    return AiGeneration(
      id: row['id']! as String,
      model: row['model']! as String,
      promptVersion: row['prompt_version']! as String,
      generatedAt: row['generated_at']! as String,
      rawResponse: row['raw_response']! as String,
      answer: row['answer']! as String,
      explanationMarkdown: row['explanation_markdown']! as String,
      suggestedLinks: suggested
          .cast<Map<String, dynamic>>()
          .map(AiSuggestedLink.fromJson)
          .toList(growable: false),
      insufficientBasis: row['insufficient_basis'] == 1,
      adopted: row['adopted'] == 1,
    );
  }

  StudyNoteLink _noteLinkFromRow(Map<String, Object?> row) {
    return StudyNoteLink(
      notePath: row['note_path']! as String,
      itemType: StudyNoteItemType.fromWireName(row['item_type']! as String),
      itemId: row['item_id']! as String,
      createdAt: row['created_at']! as String,
    );
  }
}

void _requireNotePath(String notePath) {
  if (notePath.isEmpty) {
    throw ArgumentError('notePath 不能为空');
  }
}

void _requireItemId(String itemId) {
  if (itemId.isEmpty) {
    throw ArgumentError('itemId 不能为空');
  }
}

/// Strips trailing `/` from a directory prefix while keeping a lone `/`.
///
/// A prefix is required to be non-empty; an empty prefix is rejected before
/// any database work happens.
String _normalizePrefix(String prefix) {
  if (prefix.isEmpty) {
    throw ArgumentError('prefix 不能为空');
  }
  var normalized = prefix;
  while (normalized.length > 1 && normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

/// SQL predicate selecting rows matched by a normalized directory prefix.
///
/// Uses `substr`/`length` rather than `LIKE` so `%` and `_` in note paths are
/// matched literally. The non-root case binds the prefix four times.
const String _prefixWhereNonRoot =
    '(note_path = ? OR (length(note_path) > length(?) '
    "AND substr(note_path, 1, length(?) + 1) = ? || '/'))";
const String _prefixWhereRoot =
    "(length(note_path) >= 1 AND substr(note_path, 1, 1) = '/')";

String _prefixWhere(String prefix) =>
    prefix == '/' ? _prefixWhereRoot : _prefixWhereNonRoot;

List<Object?> _prefixArgs(String prefix) =>
    prefix == '/' ? const [] : [prefix, prefix, prefix, prefix];

/// Maps a matched [notePath] from [oldBase] to [newBase].
String _replacePrefix(String notePath, String oldBase, String newBase) {
  if (notePath == oldBase) return newBase;
  final remainder = oldBase == '/'
      ? notePath.substring(1)
      : notePath.substring(oldBase.length + 1);
  return newBase == '/' ? '/$remainder' : '$newBase/$remainder';
}

List<String> _decodeStringList(String value) =>
    (jsonDecode(value) as List<dynamic>).cast<String>().toList(growable: false);

String _escapeLike(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
