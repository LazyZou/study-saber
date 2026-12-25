import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';

import '../data/study_asset_store.dart';
import '../data/study_database.dart';
import '../data/study_models.dart';
import '../data/study_repository.dart';
import 'study_validator.dart';

typedef StudyDebugBeforeCommit = Future<void> Function(DatabaseExecutor txn);

class StudyImportPlan {
  const StudyImportPlan({required this.document, required this.preview});

  final StudyDocument? document;
  final StudyImportPreview preview;
}

class _ApplyCounts {
  int inserted = 0;
  int updated = 0;
  int unchanged = 0;
  int linksInserted = 0;
  int aiGenerationsInserted = 0;
}

/// JSON preview/import/export service. Parsing never writes. Applying an import
/// stages attachment files first, then executes all database changes inside a
/// single SQLite transaction; a rollback also removes newly staged files.
class StudyImportExportService {
  StudyImportExportService({
    required this.database,
    required this.repository,
    required this.assetStore,
    required this.validator,
    DateTime Function()? now,
    this.debugBeforeCommit,
  }) : _now = now ?? DateTime.now;

  final StudyDatabase database;
  final StudyRepository repository;
  final StudyAssetStore assetStore;
  final StudyValidator validator;
  final DateTime Function() _now;

  /// Test-only hook invoked inside the transaction, immediately before commit.
  final StudyDebugBeforeCommit? debugBeforeCommit;

  Future<StudyImportPlan> prepare(Uint8List bytes, {String? sourceName}) async {
    final validation = validator.validateBytes(bytes, sourceName: sourceName);
    if (!validation.isValid) {
      return StudyImportPlan(
        document: null,
        preview: StudyImportPreview(
          valid: false,
          sourceName: sourceName,
          errors: validation.errors,
          warnings: validation.warnings,
        ),
      );
    }
    final preview = await _buildPreview(
      validation.document!,
      sourceName: sourceName,
      baseWarnings: validation.warnings,
    );
    return StudyImportPlan(document: validation.document, preview: preview);
  }

  Future<StudyImportPreview> previewBytes(
    Uint8List bytes, {
    String? sourceName,
  }) async => (await prepare(bytes, sourceName: sourceName)).preview;

  Future<StudyImportResult> importBytes(
    Uint8List bytes, {
    String? sourceName,
  }) async {
    final plan = await prepare(bytes, sourceName: sourceName);
    return apply(plan);
  }

  Future<StudyImportPreview> _buildPreview(
    StudyDocument document, {
    String? sourceName,
    required List<StudyIssue> baseWarnings,
  }) async {
    final warnings = [...baseWarnings];
    final unknownReferences = <StudyIssue>[];
    final errors = <StudyIssue>[];
    final knownKnowledgePointIds = await repository.existingKnowledgePointIds();
    final existingAssetIds = await repository.existingAssetIds();

    void checkKnowledgePointReferences(
      String collection,
      int index,
      String field,
      List<String> ids,
      Set<String> known, {
      bool idLeaf = false,
    }) {
      for (var j = 0; j < ids.length; j++) {
        if (!known.contains(ids[j])) {
          final issue = StudyIssue(
            path:
                '\$.$collection[$index].$field[$j]${idLeaf ? '.knowledge_point_id' : ''}',
            code: 'unresolved_knowledge_point',
            message: '知识点“${ids[j]}”尚未导入；导入后会在界面显示为未找到，不会阻止导入。',
            severity: StudyIssueSeverity.warning,
          );
          unknownReferences.add(issue);
          warnings.add(issue);
        }
      }
    }

    if (document is KnowledgeBaseDocument) {
      final existingPoints = await repository.existingKnowledgePointIds();
      var newPoints = 0;
      var updatedPoints = 0;
      for (final point in document.knowledgePoints) {
        if (existingPoints.contains(point.id)) {
          updatedPoints++;
        } else {
          newPoints++;
        }
      }
      var newAssets = 0;
      var updatedAssets = 0;
      for (final id in document.assets.keys) {
        if (existingAssetIds.contains(id)) {
          updatedAssets++;
        } else {
          newAssets++;
        }
      }
      final resolved = {
        ...knownKnowledgePointIds,
        ...document.knowledgePoints.map((point) => point.id),
      };
      for (var i = 0; i < document.knowledgePoints.length; i++) {
        final point = document.knowledgePoints[i];
        checkKnowledgePointReferences(
          'knowledge_points',
          i,
          'prerequisite_ids',
          point.prerequisiteIds,
          resolved,
        );
        checkKnowledgePointReferences(
          'knowledge_points',
          i,
          'related_ids',
          point.relatedIds,
          resolved,
        );
      }
      return StudyImportPreview(
        valid: true,
        type: StudyDocumentType.knowledgeBase,
        sourceName: sourceName,
        counts: StudyImportCounts(
          knowledgePoints: document.knowledgePoints.length,
          assets: document.assets.length,
          newKnowledgePoints: newPoints,
          updatedKnowledgePoints: updatedPoints,
          newAssets: newAssets,
          updatedAssets: updatedAssets,
          unknownReferences: unknownReferences.length,
        ),
        warnings: warnings,
        unknownReferences: unknownReferences,
      );
    }

    final bank = document as QuestionBankDocument;
    final existingPapers = await repository.existingPaperIds();
    final existingQuestions = await repository.existingQuestionIds();
    final existingLinks = await repository.existingLinkIds(
      existingQuestions.intersection(bank.questions.map((q) => q.id).toSet()),
    );
    final existingAiIds = await repository.existingAiGenerationIds();
    var newPapers = 0;
    var updatedPapers = 0;
    for (final paper in bank.papers) {
      if (existingPapers.contains(paper.id)) {
        updatedPapers++;
      } else {
        newPapers++;
      }
    }
    var newAssets = 0;
    var updatedAssets = 0;
    for (final id in bank.assets.keys) {
      if (existingAssetIds.contains(id)) {
        updatedAssets++;
      } else {
        newAssets++;
      }
    }
    var newQuestions = 0;
    var updatedQuestions = 0;
    var newLinks = 0;
    var newAiGenerations = 0;
    for (var i = 0; i < bank.questions.length; i++) {
      final question = bank.questions[i];
      final isNew = !existingQuestions.contains(question.id);
      checkKnowledgePointReferences(
        'questions',
        i,
        'knowledge_point_ids',
        question.knowledgePointIds,
        knownKnowledgePointIds,
      );
      if (isNew) {
        newQuestions++;
        final personal = question.personal;
        final linkIds = <String>{...question.knowledgePointIds};
        if (personal != null) {
          for (var j = 0; j < personal.links.length; j++) {
            final link = personal.links[j];
            checkKnowledgePointReferences(
              'questions',
              i,
              'personal.links',
              [link.knowledgePointId],
              knownKnowledgePointIds,
              idLeaf: true,
            );
            linkIds.add(link.knowledgePointId);
          }
          newAiGenerations += personal.aiGenerations.length;
          for (var j = 0; j < personal.aiGenerations.length; j++) {
            final generation = personal.aiGenerations[j];
            if (existingAiIds.contains(generation.id)) {
              errors.add(
                StudyIssue(
                  path: '\$.questions[$i].personal.ai_generations[$j].id',
                  code: 'duplicate_ai_generation_id',
                  message: 'AI 生成记录 ID“${generation.id}”已被本机其他题目使用。',
                ),
              );
            }
          }
        }
        newLinks += linkIds.length;
      } else {
        updatedQuestions++;
        final existing = existingLinks[question.id] ?? const <String>{};
        newLinks += question.knowledgePointIds
            .where((id) => !existing.contains(id))
            .length;
        final personal = question.personal;
        if (personal != null && !personal.isEmpty) {
          warnings.add(
            StudyIssue(
              path: '\$.questions[$i].personal',
              code: 'existing_personal_preserved',
              message: '题目“${question.id}”已存在，文件中的个人数据不会覆盖本机记录。',
              severity: StudyIssueSeverity.warning,
            ),
          );
        }
      }
    }
    final counts = StudyImportCounts(
      papers: bank.papers.length,
      questions: bank.questions.length,
      assets: bank.assets.length,
      newPapers: newPapers,
      updatedPapers: updatedPapers,
      newQuestions: newQuestions,
      updatedQuestions: updatedQuestions,
      newAssets: newAssets,
      updatedAssets: updatedAssets,
      newLinks: newLinks,
      newAiGenerations: newAiGenerations,
      unknownReferences: unknownReferences.length,
    );
    return StudyImportPreview(
      valid: errors.isEmpty,
      type: StudyDocumentType.questionBank,
      sourceName: sourceName,
      counts: counts,
      errors: errors,
      warnings: warnings,
      unknownReferences: unknownReferences,
    );
  }

  Future<StudyImportResult> apply(StudyImportPlan plan) async {
    if (!plan.preview.canImport || plan.document == null) {
      throw StudyImportException(plan.preview);
    }
    final document = plan.document!;
    final preparedAssets = <PreparedStudyAsset>[];
    final createdFiles = <String>[];
    try {
      for (final asset in document.assets.values) {
        final prepared = await assetStore.stage(asset);
        preparedAssets.add(prepared);
        if (prepared.created) createdFiles.add(prepared.relativePath);
      }
    } catch (_) {
      for (final path in createdFiles) {
        await assetStore.deleteCreatedFile(path);
      }
      rethrow;
    }

    final now = _now().toUtc().toIso8601String();
    var committed = false;
    try {
      final counts = await database.database.transaction((txn) async {
        final counts = _ApplyCounts();
        await _upsertAssets(txn, preparedAssets, now, counts);
        if (document is KnowledgeBaseDocument) {
          await _applyKnowledgePoints(txn, document, now, counts);
        } else if (document is QuestionBankDocument) {
          await _applyQuestionBank(txn, document, now, counts);
        } else {
          throw StateError('Unknown study document type: $document');
        }
        if (debugBeforeCommit != null) await debugBeforeCommit!(txn);
        return counts;
      });
      committed = true;
      return StudyImportResult(
        preview: plan.preview,
        inserted: counts.inserted,
        updated: counts.updated,
        unchanged: counts.unchanged,
        linksInserted: counts.linksInserted,
        aiGenerationsInserted: counts.aiGenerationsInserted,
      );
    } catch (_) {
      if (!committed) {
        for (final path in createdFiles) {
          await assetStore.deleteCreatedFile(path);
        }
      }
      rethrow;
    }
  }

  Future<void> _upsertAssets(
    Transaction txn,
    List<PreparedStudyAsset> assets,
    String now,
    _ApplyCounts counts,
  ) async {
    for (final asset in assets) {
      final rows = await txn.query(
        'study_assets',
        where: 'id = ?',
        whereArgs: [asset.id],
        limit: 1,
      );
      final content = <String, Object?>{
        'sha256': asset.sha256,
        'mime': asset.mime,
        'byte_size': asset.byteSize,
        'local_path': asset.relativePath,
      };
      if (rows.isEmpty) {
        await txn.insert('study_assets', {
          'id': asset.id,
          ...content,
          'created_at': now,
          'updated_at': now,
        });
        counts.inserted++;
      } else if (!_sameFields(rows.first, content)) {
        await txn.update(
          'study_assets',
          {...content, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [asset.id],
        );
        counts.updated++;
      } else {
        counts.unchanged++;
      }
    }
  }

  Future<void> _applyKnowledgePoints(
    Transaction txn,
    KnowledgeBaseDocument document,
    String now,
    _ApplyCounts counts,
  ) async {
    for (final point in document.knowledgePoints) {
      final content = _knowledgePointContent(point);
      final rows = await txn.query(
        'knowledge_points',
        where: 'id = ?',
        whereArgs: [point.id],
        limit: 1,
      );
      if (rows.isEmpty) {
        await txn.insert('knowledge_points', {
          'id': point.id,
          ...content,
          'created_at': now,
          'updated_at': now,
        });
        counts.inserted++;
      } else if (!_sameFields(rows.first, content)) {
        await txn.update(
          'knowledge_points',
          {...content, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [point.id],
        );
        counts.updated++;
      } else {
        counts.unchanged++;
      }
    }
  }

  Future<void> _applyQuestionBank(
    Transaction txn,
    QuestionBankDocument document,
    String now,
    _ApplyCounts counts,
  ) async {
    for (final paper in document.papers) {
      final content = _paperContent(paper);
      final rows = await txn.query(
        'question_papers',
        where: 'id = ?',
        whereArgs: [paper.id],
        limit: 1,
      );
      if (rows.isEmpty) {
        await txn.insert('question_papers', {
          'id': paper.id,
          ...content,
          'created_at': now,
          'updated_at': now,
        });
        counts.inserted++;
      } else if (!_sameFields(rows.first, content)) {
        await txn.update(
          'question_papers',
          {...content, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [paper.id],
        );
        counts.updated++;
      } else {
        counts.unchanged++;
      }
    }

    for (final question in document.questions) {
      final content = _questionContent(question);
      final rows = await txn.query(
        'questions',
        where: 'id = ?',
        whereArgs: [question.id],
        limit: 1,
      );
      final isNew = rows.isEmpty;
      if (isNew) {
        await txn.insert('questions', {
          'id': question.id,
          ...content,
          'created_at': now,
          'updated_at': now,
        });
        counts.inserted++;
      } else if (!_sameFields(rows.first, content)) {
        await txn.update(
          'questions',
          {...content, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [question.id],
        );
        counts.updated++;
      } else {
        counts.unchanged++;
      }

      if (isNew) {
        // A personal link may coincide with an import declaration. Keep the
        // personal row (source/status/reason/confidence) as the single row for
        // that pair; the declaration remains in the question content.
        final personal = question.personal;
        final personalLinkIds = <String>{};
        if (personal != null) {
          for (final link in personal.links) {
            await txn.insert('question_kp_links', {
              'question_id': question.id,
              'knowledge_point_id': link.knowledgePointId,
              'source': link.source.wireName,
              'status': link.status.wireName,
              'reason': link.reason,
              'confidence': link.confidence,
              'created_at': link.createdAt ?? now,
              'updated_at': now,
            });
            personalLinkIds.add(link.knowledgePointId);
            counts.linksInserted++;
          }
        }
        for (final kpId in _sorted(question.knowledgePointIds)) {
          if (personalLinkIds.contains(kpId)) continue;
          await txn.insert('question_kp_links', {
            'question_id': question.id,
            'knowledge_point_id': kpId,
            'source': StudyLinkSource.imported.wireName,
            'status': StudyLinkStatus.confirmed.wireName,
            'reason': null,
            'confidence': null,
            'created_at': now,
            'updated_at': now,
          });
          counts.linksInserted++;
        }
        if (personal != null) {
          for (final generation in personal.aiGenerations) {
            final suggested = generation.toJson()['suggested_links'];
            await txn.insert('ai_generations', {
              'id': generation.id,
              'question_id': question.id,
              'model': generation.model,
              'prompt_version': generation.promptVersion,
              'generated_at': generation.generatedAt,
              'raw_response': generation.rawResponse,
              'answer': generation.answer,
              'explanation_markdown': generation.explanationMarkdown,
              'suggested_links_json': jsonEncode(suggested),
              'insufficient_basis': generation.insufficientBasis ? 1 : 0,
              'adopted': generation.adopted ? 1 : 0,
              'created_at': now,
            });
            counts.aiGenerationsInserted++;
          }
        }
      } else {
        // Imported declarations are content: removed declarations are removed
        // only when their row is still an imported row. Personal rows survive.
        final existingLinkRows = await txn.query(
          'question_kp_links',
          columns: ['knowledge_point_id', 'source'],
          where: 'question_id = ?',
          whereArgs: [question.id],
        );
        final existingLinkIds = existingLinkRows
            .map((row) => row['knowledge_point_id']! as String)
            .toSet();
        final existingImportedIds = existingLinkRows
            .where((row) => row['source'] == StudyLinkSource.imported.wireName)
            .map((row) => row['knowledge_point_id']! as String)
            .toSet();
        final declaredIds = _sorted(question.knowledgePointIds).toSet();
        for (final removedId in existingImportedIds.difference(declaredIds)) {
          await txn.delete(
            'question_kp_links',
            where: "question_id = ? AND knowledge_point_id = ? AND source = 'imported'",
            whereArgs: [question.id, removedId],
          );
        }
        for (final kpId in declaredIds) {
          if (existingLinkIds.contains(kpId)) continue;
          await txn.insert('question_kp_links', {
            'question_id': question.id,
            'knowledge_point_id': kpId,
            'source': StudyLinkSource.imported.wireName,
            'status': StudyLinkStatus.confirmed.wireName,
            'reason': null,
            'confidence': null,
            'created_at': now,
            'updated_at': now,
          });
          counts.linksInserted++;
        }
      }
    }
  }

  /// Builds the complete formatted UTF-8 JSON string for a knowledge base. The
  /// caller should write/share all bytes only after this returns successfully.
  Future<String> exportKnowledgeBase() async {
    final points = await repository.getAllKnowledgePoints();
    final assets = await _readAssets();
    return _encodeCanonical(
      KnowledgeBaseDocument(knowledgePoints: points, assets: assets),
    );
  }

  Future<Uint8List> exportKnowledgeBaseBytes() async =>
      Uint8List.fromList(utf8.encode(await exportKnowledgeBase()));

  Future<String> exportQuestionBank() async {
    final papers = await repository.getAllPapers();
    final rawQuestions = await repository.getAllQuestions();
    final questions = <Question>[];
    for (final question in rawQuestions) {
      final links = await repository.getPersonalLinks(question.id);
      final generations = await repository.getAiGenerations(question.id);
      final personal = PersonalQuestionData(
        links: links,
        aiGenerations: generations,
      );
      questions.add(question.withPersonal(personal.isEmpty ? null : personal));
    }
    final assets = await _readAssets();
    return _encodeCanonical(
      QuestionBankDocument(
        papers: papers,
        questions: questions,
        assets: assets,
      ),
    );
  }

  Future<Uint8List> exportQuestionBankBytes() async =>
      Uint8List.fromList(utf8.encode(await exportQuestionBank()));

  Future<Map<String, StudyAsset>> _readAssets() async {
    final result = <String, StudyAsset>{};
    for (final record in await repository.getAllAssetRecords()) {
      result[record.id] = StudyAsset(
        id: record.id,
        mime: record.mime,
        bytes: await assetStore.readVerified(record),
      );
    }
    return result;
  }

  String _encodeCanonical(StudyDocument document) {
    final encoded = const JsonEncoder.withIndent('  ')
        .convert(document.toJson());
    return '$encoded\n';
  }
}

Map<String, Object?> _knowledgePointContent(KnowledgePoint point) => {
  'grade': point.grade,
  'subject': point.subject,
  'textbook_version': point.textbookVersion,
  'volume': point.volume,
  'chapter_path_json': jsonEncode(point.chapterPath),
  'title': point.title,
  'summary': point.summary,
  'content': point.content,
  'keywords_json': jsonEncode(point.keywords),
  'difficulty': point.difficulty,
  'prerequisite_ids_json': jsonEncode(_sorted(point.prerequisiteIds)),
  'related_ids_json': jsonEncode(_sorted(point.relatedIds)),
  'asset_ids_json': jsonEncode(_sorted(point.assetIds)),
  'source': point.source,
};

Map<String, Object?> _paperContent(QuestionPaper paper) => {
  'title': paper.title,
  'grade': paper.grade,
  'subject': paper.subject,
  'term': paper.term,
  'year': paper.year,
  'exam_type': paper.examType,
  'total_score': paper.totalScore,
  'duration_minutes': paper.durationMinutes,
};

Map<String, Object?> _questionContent(Question question) => {
  'paper_id': question.paperId,
  'type': question.type.wireName,
  'section': question.section,
  'question_order': question.order,
  'stem': question.stem,
  'options_json': jsonEncode(
    question.options.map((option) => option.toJson()).toList(),
  ),
  'answer': question.answer,
  'explanation': question.explanation,
  'knowledge_point_ids_json': jsonEncode(_sorted(question.knowledgePointIds)),
  'difficulty': question.difficulty,
  'score': question.score,
  'asset_ids_json': jsonEncode(_sorted(question.assetIds)),
};

bool _sameFields(Map<String, Object?> row, Map<String, Object?> content) {
  for (final entry in content.entries) {
    if (row[entry.key] != entry.value) return false;
  }
  return true;
}

List<String> _sorted(Iterable<String> values) {
  final result = values.toSet().toList()..sort();
  return result;
}
