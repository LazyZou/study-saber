import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

Uint8List _jsonBytes(Object? json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

Map<String, dynamic> _knowledgeBase() =>
    jsonDecode(readStudyFixture(validKnowledgeBasePath))
        as Map<String, dynamic>;

Map<String, dynamic> _questionBank() =>
    jsonDecode(readStudyFixture(validQuestionBankPath)) as Map<String, dynamic>;

Uint8List _knowledgeBaseBytes([Map<String, dynamic>? json]) =>
    _jsonBytes(json ?? _knowledgeBase());

Uint8List _questionBankBytes([Map<String, dynamic>? json]) =>
    _jsonBytes(json ?? _questionBank());

Future<void> _importBoth(StudyTestContext context) async {
  final kb = await context.formats.importBytes(_knowledgeBaseBytes());
  expect(kb.preview.canImport, isTrue, reason: '${kb.preview.errors}');
  final qb = await context.formats.importBytes(_questionBankBytes());
  expect(qb.preview.canImport, isTrue, reason: '${qb.preview.errors}');
}

void main() {
  late StudyTestContext context;

  setUp(() async {
    context = await openStudyTestContext();
  });

  tearDown(() async {
    await context.dispose();
  });

  test('合法知识库与题库导入 SQLite，并处理附件、关联与 AI 记录', () async {
    final kbPlan = await context.formats.prepare(
      _knowledgeBaseBytes(),
      sourceName: 'valid-knowledge-base.json',
    );
    expect(kbPlan.preview.valid, isTrue);
    expect(kbPlan.preview.type, StudyDocumentType.knowledgeBase);
    expect(kbPlan.preview.errors, isEmpty);
    expect(kbPlan.preview.counts.knowledgePoints, 2);
    expect(kbPlan.preview.counts.newKnowledgePoints, 2);
    expect(kbPlan.preview.counts.updatedKnowledgePoints, 0);
    expect(kbPlan.preview.counts.unknownReferences, 0);
    final kbResult = await context.formats.apply(kbPlan);
    expect(kbResult.inserted, 2);
    expect(kbResult.preview.sourceName, 'valid-knowledge-base.json');

    final qbPlan = await context.formats.prepare(
      _questionBankBytes(),
      sourceName: 'valid-question-bank.json',
    );
    expect(qbPlan.preview.valid, isTrue, reason: '${qbPlan.preview.errors}');
    expect(qbPlan.preview.counts.papers, 1);
    expect(qbPlan.preview.counts.questions, 2);
    expect(qbPlan.preview.counts.assets, 1);
    expect(qbPlan.preview.counts.newPapers, 1);
    expect(qbPlan.preview.counts.newQuestions, 2);
    expect(qbPlan.preview.counts.newAssets, 1);
    expect(qbPlan.preview.counts.newLinks, 3);
    expect(qbPlan.preview.counts.newAiGenerations, 1);
    expect(qbPlan.preview.counts.unknownReferences, 0);
    final qbResult = await context.formats.apply(qbPlan);
    expect(qbResult.inserted, 4);
    expect(qbResult.updated, 0);
    expect(qbResult.unchanged, 0);
    expect(qbResult.linksInserted, 3);
    expect(qbResult.aiGenerationsInserted, 1);

    final repo = context.data.repository;
    expect(await repo.countKnowledgePoints(), 2);
    expect(await repo.countPapers(), 1);
    expect(await repo.countQuestions(), 2);
    expect(await repo.countLinks(), 3);
    expect(await repo.countAiGenerations(), 1);
    expect(await repo.countAssets(), 1);

    const q1Id = 'Q-2025-G7-MATH-MID-001';
    final q1 = await repo.getQuestion(q1Id, includePersonal: true);
    expect(q1, isNotNull);
    expect(q1!.stem, contains(r'(-3)+5'));
    expect(q1.options, hasLength(4));
    expect(q1.answer, 'B');
    expect(q1.personal!.links, hasLength(1));
    expect(q1.personal!.links.first.knowledgePointId, 'MATH-G7-UP-0103');
    expect(q1.personal!.links.first.source, StudyLinkSource.manual);
    expect(q1.personal!.aiGenerations, hasLength(1));
    expect(q1.personal!.aiGenerations.first.adopted, isTrue);

    final effective = await repo.getEffectiveLinks(q1Id);
    expect(effective.map((link) => link.knowledgePointId), [
      'MATH-G7-UP-0103',
      'MATH-G7-UP-0201',
    ]);
    expect(effective[0].source, StudyLinkSource.manual);
    expect(effective[1].source, StudyLinkSource.imported);
    expect(effective[1].status, StudyLinkStatus.confirmed);

    final assetRecords = await repo.getAllAssetRecords();
    expect(assetRecords, hasLength(1));
    expect(assetRecords.single.mime, 'image/png');
    final assetFile = context.data.assetStore.fileFor(
      assetRecords.single.localPath,
    );
    expect(await assetFile.exists(), isTrue);
    final storedBytes = await context.data.assetStore.readVerified(
      assetRecords.single,
    );
    final expectedBytes = base64Decode(
      ((_questionBank()['assets'] as Map)['IMG-NUMBER-LINE-01']
              as Map)['data_base64']
          as String,
    );
    expect(storedBytes, expectedBytes);
    expect(
      Directory(context.data.assetStore.directoryPath)
          .listSync()
          .whereType<File>()
          .length,
      1,
    );
  });

  test('未知知识点引用只产生警告，导入知识库后自动解析', () async {
    final repo = context.data.repository;
    final beforePlan = await context.formats.prepare(_questionBankBytes());
    expect(beforePlan.preview.valid, isTrue);
    expect(beforePlan.preview.counts.unknownReferences, 3);
    expect(
      beforePlan.preview.unknownReferences.map((issue) => issue.path),
      containsAll(<String>[
        r'$.questions[0].knowledge_point_ids[0]',
        r'$.questions[0].personal.links[0].knowledge_point_id',
        r'$.questions[1].knowledge_point_ids[0]',
      ]),
    );
    expect(beforePlan.preview.warnings, hasLength(3));
    final first = await context.formats.apply(beforePlan);
    expect(first.preview.canImport, isTrue);
    expect(await repo.getQuestion('Q-2025-G7-MATH-MID-001'), isNotNull);
    expect(
      (await repo.getEffectiveLinks('Q-2025-G7-MATH-MID-001'))
          .map((link) => link.knowledgePointId),
      ['MATH-G7-UP-0103', 'MATH-G7-UP-0201'],
    );

    await context.formats.importBytes(_knowledgeBaseBytes());
    final afterPlan = await context.formats.prepare(_questionBankBytes());
    expect(afterPlan.preview.valid, isTrue);
    expect(afterPlan.preview.counts.unknownReferences, 0);
    expect(afterPlan.preview.unknownReferences, isEmpty);
    expect(afterPlan.preview.counts.newQuestions, 0);
    expect(afterPlan.preview.counts.updatedQuestions, 2);
  });

  test('知识库自身的未知引用保留为警告且可往返', () async {
    final json = _knowledgeBase();
    ((json['knowledge_points'] as List)[0] as Map)['prerequisite_ids'] = [
      'MATH-G7-UP-9999',
    ];
    final plan = await context.formats.prepare(_knowledgeBaseBytes(json));
    expect(plan.preview.valid, isTrue);
    expect(plan.preview.counts.unknownReferences, 1);
    expect(
      plan.preview.unknownReferences.single.path,
      r'$.knowledge_points[0].prerequisite_ids[0]',
    );
    await context.formats.apply(plan);
    final point = await context.data.repository.getKnowledgePoint(
      'MATH-G7-UP-0103',
    );
    expect(point!.prerequisiteIds, ['MATH-G7-UP-9999']);
    final exported = await context.formats.exportKnowledgeBase();
    expect(exported, contains('MATH-G7-UP-9999'));
  });

  test('重复导入幂等：内容、个人数据、链接与导出字节保持不变', () async {
    await _importBoth(context);
    final repo = context.data.repository;
    final kbFirst = await context.formats.exportKnowledgeBase();
    final qbFirst = await context.formats.exportQuestionBank();
    final kpRowsBefore = await context.data.database.database.query(
      'knowledge_points',
      orderBy: 'id',
    );
    final questionRowsBefore = await context.data.database.database.query(
      'questions',
      orderBy: 'id',
    );

    final kbSecond = await context.formats.importBytes(_knowledgeBaseBytes());
    expect(kbSecond.preview.counts.newCount, 0);
    expect(kbSecond.preview.counts.updatedKnowledgePoints, 2);
    expect(kbSecond.inserted, 0);
    expect(kbSecond.updated, 0);
    expect(kbSecond.unchanged, 2);

    final qbSecond = await context.formats.importBytes(_questionBankBytes());
    expect(qbSecond.preview.counts.newCount, 0);
    expect(qbSecond.preview.counts.newLinks, 0);
    expect(qbSecond.preview.counts.newAiGenerations, 0);
    expect(qbSecond.preview.counts.updatedQuestions, 2);
    expect(
      qbSecond.preview.warnings
          .where((issue) => issue.code == 'existing_personal_preserved')
          .length,
      1,
    );
    expect(qbSecond.inserted, 0);
    expect(qbSecond.updated, 0);
    expect(qbSecond.unchanged, 4);
    expect(qbSecond.linksInserted, 0);
    expect(qbSecond.aiGenerationsInserted, 0);

    final kbAfter = await context.formats.exportKnowledgeBase();
    final qbAfter = await context.formats.exportQuestionBank();
    expect(kbAfter, kbFirst);
    expect(qbAfter, qbFirst);
    expect(
      await context.data.database.database.query(
        'knowledge_points',
        orderBy: 'id',
      ),
      kpRowsBefore,
    );
    expect(
      await context.data.database.database.query('questions', orderBy: 'id'),
      questionRowsBefore,
    );
    expect(await repo.countLinks(), 3);
    expect(await repo.countAiGenerations(), 1);
  });

  test('导出、清空、导入、再导出字节一致，附件可恢复', () async {
    await _importBoth(context);
    final kbFirst = await context.formats.exportKnowledgeBase();
    final qbFirst = await context.formats.exportQuestionBank();
    final kbBytesFirst = await context.formats.exportKnowledgeBaseBytes();
    final qbBytesFirst = await context.formats.exportQuestionBankBytes();
    expect(kbBytesFirst, utf8.encode(kbFirst));
    expect(qbBytesFirst, utf8.encode(qbFirst));

    await clearStudyData(context);
    final repo = context.data.repository;
    expect(await repo.countKnowledgePoints(), 0);
    expect(await repo.countQuestions(), 0);
    expect(await repo.countAssets(), 0);
    expect(
      Directory(context.data.assetStore.directoryPath)
          .listSync()
          .whereType<File>(),
      isEmpty,
    );

    final kbPlan = await context.formats.prepare(utf8.encode(kbFirst));
    expect(kbPlan.preview.counts.newKnowledgePoints, 2);
    await context.formats.apply(kbPlan);
    final qbPlan = await context.formats.prepare(utf8.encode(qbFirst));
    expect(qbPlan.preview.counts.unknownReferences, 0);
    expect(qbPlan.preview.counts.newQuestions, 2);
    expect(qbPlan.preview.counts.newLinks, 3);
    await context.formats.apply(qbPlan);

    expect(await context.formats.exportKnowledgeBase(), kbFirst);
    expect(await context.formats.exportQuestionBank(), qbFirst);
    final q1 = await repo.getQuestion(
      'Q-2025-G7-MATH-MID-001',
      includePersonal: true,
    );
    expect(q1!.personal!.aiGenerations.single.rawResponse, contains('B'));
    final records = await repo.getAllAssetRecords();
    expect(records, hasLength(1));
    expect(
      await context.data.assetStore.fileFor(records.single.localPath).exists(),
      isTrue,
    );
  });

  test('同 ID 更新内容，保留本机个人数据，不删除文件中缺少的记录', () async {
    await _importBoth(context);
    final repo = context.data.repository;
    final db = context.data.database.database;
    const q1Id = 'Q-2025-G7-MATH-MID-001';
    const q2Id = 'Q-2025-G7-MATH-MID-002';

    await db.insert('question_kp_links', {
      'question_id': q2Id,
      'knowledge_point_id': 'MATH-G7-UP-0201',
      'source': 'manual',
      'status': 'confirmed',
      'created_at': '2025-03-03T08:00:00Z',
      'updated_at': '2025-03-03T08:00:00Z',
    });
    await db.insert('ai_generations', {
      'id': 'AI-LOCAL-Q2',
      'question_id': q2Id,
      'model': 'local-model',
      'prompt_version': '1',
      'generated_at': '2025-03-04T08:00:00Z',
      'raw_response': '{"answer":"-3"}',
      'answer': '-3',
      'explanation_markdown': '本机生成的解析',
      'suggested_links_json': '[]',
      'insufficient_basis': 0,
      'adopted': 1,
      'created_at': '2025-03-04T08:00:00Z',
    });

    final incoming = _questionBank();
    final questions = incoming['questions'] as List;
    final incomingQ1 = questions[0] as Map<String, dynamic>;
    final incomingQ2 = questions[1] as Map<String, dynamic>;
    incomingQ1['stem'] = r'更新后的题干：计算 $(-3)+5$。';
    incomingQ1['personal'] = {
      'links': [
        {
          'knowledge_point_id': 'MATH-G7-UP-0301',
          'source': 'manual',
          'status': 'confirmed',
        },
      ],
      'ai_generations': [
        {
          'id': 'AI-INCOMING-Q1',
          'model': 'other-model',
          'prompt_version': '2',
          'generated_at': '2025-03-05T08:00:00Z',
          'raw_response': '{}',
          'answer': 'A',
          'explanation_markdown': '不应覆盖',
          'suggested_links': [],
          'insufficient_basis': false,
          'adopted': true,
        },
      ],
    };
    incomingQ2['stem'] = r'更新后的题干：$|x|=3$ 且 $x<0$。';
    incomingQ2['personal'] = {
      'links': [
        {
          'knowledge_point_id': 'MATH-G7-UP-0201',
          'source': 'manual',
          'status': 'confirmed',
        },
      ],
      'ai_generations': [
        {
          'id': 'AI-INCOMING-Q2',
          'model': 'other-model',
          'prompt_version': '2',
          'generated_at': '2025-03-05T08:00:00Z',
          'raw_response': '{}',
          'answer': 'ignored',
          'explanation_markdown': '不应覆盖',
          'suggested_links': [],
          'insufficient_basis': false,
          'adopted': true,
        },
      ],
    };
    final plan = await context.formats.prepare(_questionBankBytes(incoming));
    expect(plan.preview.valid, isTrue, reason: '${plan.preview.errors}');
    expect(plan.preview.counts.newQuestions, 0);
    expect(plan.preview.counts.updatedQuestions, 2);
    expect(plan.preview.counts.newLinks, 0);
    expect(plan.preview.counts.newAiGenerations, 0);
    expect(
      plan.preview.warnings
          .where((issue) => issue.code == 'existing_personal_preserved')
          .map((issue) => issue.path),
      containsAll(<String>[
        r'$.questions[0].personal',
        r'$.questions[1].personal',
      ]),
    );
    final result = await context.formats.apply(plan);
    expect(result.updated, 2);
    expect(result.linksInserted, 0);
    expect(result.aiGenerationsInserted, 0);

    final q1 = await repo.getQuestion(q1Id, includePersonal: true);
    final q2 = await repo.getQuestion(q2Id, includePersonal: true);
    expect(q1!.stem, r'更新后的题干：计算 $(-3)+5$。');
    expect(q2!.stem, r'更新后的题干：$|x|=3$ 且 $x<0$。');
    expect(q1.personal!.aiGenerations.map((g) => g.id), [
      'AI-Q-2025-G7-MATH-MID-001-01',
    ]);
    expect(q1.personal!.links.map((link) => link.knowledgePointId), [
      'MATH-G7-UP-0103',
    ]);
    expect(q2.personal!.aiGenerations.map((g) => g.id), ['AI-LOCAL-Q2']);
    expect(q2.personal!.links.map((link) => link.knowledgePointId), [
      'MATH-G7-UP-0201',
    ]);
    expect(
      (await repo.getEffectiveLinks(q1Id)).map((link) => link.knowledgePointId),
      ['MATH-G7-UP-0103', 'MATH-G7-UP-0201'],
    );
    expect(
      (await repo.getEffectiveLinks(q2Id)).map((link) => link.knowledgePointId),
      ['MATH-G7-UP-0103', 'MATH-G7-UP-0201'],
    );

    final onlyQ1 = _questionBank();
    (onlyQ1['questions'] as List).removeAt(1);
    final removePlan = await context.formats.prepare(
      _questionBankBytes(onlyQ1),
    );
    expect(removePlan.preview.counts.updatedQuestions, 1);
    expect(removePlan.preview.counts.newQuestions, 0);
    await context.formats.apply(removePlan);
    expect(await repo.getQuestion(q2Id), isNotNull);
    expect(await repo.getKnowledgePoint('MATH-G7-UP-0201'), isNotNull);
    expect(await repo.countKnowledgePoints(), 2);
    expect(await repo.countQuestions(), 2);
  });

  test('全新题目可恢复文件中的 personal 链接与 AI 生成记录', () async {
    await _importBoth(context);
    final incoming = _questionBank();
    (incoming['questions'] as List).add({
      'id': 'Q-2025-G7-MATH-MID-003',
      'paper_id': 'P-2025-G7-MATH-MID',
      'type': 'true_false',
      'order': 3,
      'stem': '判断：两个负数相加，和一定为负数。',
      'answer': '正确',
      'knowledge_point_ids': ['MATH-G7-UP-0201'],
      'personal': {
        'links': [
          {
            'knowledge_point_id': 'MATH-G7-UP-0103',
            'source': 'manual',
            'status': 'confirmed',
          },
          {
            'knowledge_point_id': 'MATH-G7-UP-0301',
            'source': 'ai',
            'status': 'ignored',
            'reason': '重复建议',
            'confidence': 0.4,
          },
        ],
        'ai_generations': [
          {
            'id': 'AI-NEW-Q3',
            'model': 'fixed-model',
            'prompt_version': '1',
            'generated_at': '2025-03-06T08:00:00Z',
            'raw_response': '{"answer":"正确"}',
            'answer': '正确',
            'explanation_markdown': '根据同号相加法则。',
            'suggested_links': [
              {
                'knowledge_point_id': 'MATH-G7-UP-0201',
                'reason': '同号相加',
                'confidence': 0.9,
              },
            ],
            'insufficient_basis': false,
            'adopted': true,
          },
        ],
      },
    });
    final plan = await context.formats.prepare(_questionBankBytes(incoming));
    expect(plan.preview.valid, isTrue, reason: '${plan.preview.errors}');
    expect(plan.preview.counts.newQuestions, 1);
    expect(plan.preview.counts.newLinks, 3);
    expect(plan.preview.counts.newAiGenerations, 1);
    final result = await context.formats.apply(plan);
    expect(result.inserted, 1);
    expect(result.linksInserted, 3);
    expect(result.aiGenerationsInserted, 1);

    final question = await context.data.repository.getQuestion(
      'Q-2025-G7-MATH-MID-003',
      includePersonal: true,
    );
    expect(question!.personal!.links, hasLength(2));
    expect(
      question.personal!.links
          .firstWhere((link) => link.knowledgePointId == 'MATH-G7-UP-0103')
          .createdAt,
      '2025-03-10T12:00:00.000Z',
    );
    expect(question.personal!.aiGenerations.single.id, 'AI-NEW-Q3');
    final exported = jsonDecode(await context.formats.exportQuestionBank());
    final q3 = (exported['questions'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((q) => q['id'] == 'Q-2025-G7-MATH-MID-003');
    expect((q3['personal'] as Map)['ai_generations'], hasLength(1));
  });

  test('同内容附件按哈希去重，两份资源 ID 往返一致', () async {
    await context.formats.importBytes(_knowledgeBaseBytes());
    final incoming = _questionBank();
    final assets = incoming['assets'] as Map<String, dynamic>;
    assets['IMG-NUMBER-LINE-COPY'] = Map<String, dynamic>.from(
      assets['IMG-NUMBER-LINE-01'] as Map,
    );
    (incoming['questions'] as List)[0]['asset_ids'] = [
      'IMG-NUMBER-LINE-01',
      'IMG-NUMBER-LINE-COPY',
    ];
    final plan = await context.formats.prepare(_questionBankBytes(incoming));
    expect(plan.preview.valid, isTrue);
    expect(plan.preview.counts.assets, 2);
    expect(
      plan.preview.warnings.map((issue) => issue.code),
      contains('duplicate_asset_content'),
    );
    await context.formats.apply(plan);
    final records = await context.data.repository.getAllAssetRecords();
    expect(records, hasLength(2));
    expect(records.map((record) => record.sha256).toSet(), hasLength(1));
    expect(records.map((record) => record.localPath).toSet(), hasLength(1));
    final files = Directory(context.data.assetStore.directoryPath)
        .listSync()
        .whereType<File>()
        .toList();
    expect(files, hasLength(1));
    final exported = jsonDecode(await context.formats.exportQuestionBank());
    expect((exported['assets'] as Map).keys, [
      'IMG-NUMBER-LINE-01',
      'IMG-NUMBER-LINE-COPY',
    ]);
  });

  test('非法文件不写入：已有数据与导出保持不变', () async {
    await _importBoth(context);
    final kbBefore = await context.formats.exportKnowledgeBase();
    final qbBefore = await context.formats.exportQuestionBank();
    final repo = context.data.repository;
    final countsBefore = [
      await repo.countKnowledgePoints(),
      await repo.countPapers(),
      await repo.countQuestions(),
      await repo.countLinks(),
      await repo.countAiGenerations(),
      await repo.countAssets(),
    ];

    for (final name in [
      'invalid-syntax.json',
      'invalid-missing-required.json',
      'invalid-enum.json',
      'invalid-duplicate-id.json',
      'invalid-wrong-type.json',
      'invalid-unknown-schema-version.json',
      'invalid-question-missing-options.json',
      'invalid-unknown-paper.json',
      'invalid-unknown-asset.json',
      'invalid-duplicate-option-labels.json',
      'invalid-asset-mime-mismatch.json',
      'invalid-bad-base64.json',
    ]) {
      final bytes = File('$studyDocsRoot/examples/$name').readAsBytesSync();
      await expectLater(
        context.formats.importBytes(bytes, sourceName: name),
        throwsA(isA<StudyImportException>()),
        reason: name,
      );
    }
    expect(await context.formats.exportKnowledgeBase(), kbBefore);
    expect(await context.formats.exportQuestionBank(), qbBefore);
    final countsAfter = [
      await repo.countKnowledgePoints(),
      await repo.countPapers(),
      await repo.countQuestions(),
      await repo.countLinks(),
      await repo.countAiGenerations(),
      await repo.countAssets(),
    ];
    expect(countsAfter, countsBefore);
  });

  test('SQLite 事务失败时回滚全部写入并清理新建附件', () async {
    final hooked = await openStudyTestContext(
      debugBeforeCommit: (txn) async {
        throw StateError('injected transaction failure');
      },
    );
    try {
      await expectLater(
        hooked.formats.importBytes(_questionBankBytes()),
        throwsA(isA<StateError>()),
      );
      expect(await hooked.data.repository.countPapers(), 0);
      expect(await hooked.data.repository.countQuestions(), 0);
      expect(await hooked.data.repository.countAssets(), 0);
      expect(await hooked.data.repository.countLinks(), 0);
      expect(await hooked.data.repository.countAiGenerations(), 0);
      expect(
        Directory(hooked.data.assetStore.directoryPath)
            .listSync()
            .whereType<File>(),
        isEmpty,
      );
    } finally {
      await hooked.dispose();
    }
  });

  test('已有数据时事务失败不破坏原知识库', () async {
    final first = await openStudyTestContext();
    final root = first.directory;
    await first.formats.importBytes(_knowledgeBaseBytes());
    final before = await first.formats.exportKnowledgeBase();
    await first.data.close();
    final hooked = await openStudyTestContext(
      directory: root,
      debugBeforeCommit: (txn) async {
        throw StateError('injected rollback');
      },
    );
    try {
      final changed = _knowledgeBase();
      (changed['knowledge_points'] as List).add({
        'id': 'MATH-G7-UP-9999',
        'grade': '七年级',
        'subject': '数学',
        'title': '不应写入',
        'content': '不应写入',
      });
      await expectLater(
        hooked.formats.importBytes(_knowledgeBaseBytes(changed)),
        throwsA(isA<StateError>()),
      );
    } finally {
      await hooked.data.close();
    }
    final verify = await openStudyTestContext(directory: root);
    try {
      expect(await verify.formats.exportKnowledgeBase(), before);
      expect(
        await verify.data.repository.getKnowledgePoint('MATH-G7-UP-9999'),
        isNull,
      );
    } finally {
      await verify.dispose();
    }
  });

  test('附件缺失或被篡改时导出明确失败，不静默丢图', () async {
    await _importBoth(context);
    final record = (await context.data.repository.getAllAssetRecords()).single;
    final file = context.data.assetStore.fileFor(record.localPath);
    final original = await file.readAsBytes();
    await file.delete();
    await expectLater(
      context.formats.exportQuestionBank(),
      throwsA(isA<StudyExportException>()),
    );
    await file.writeAsBytes(
      Uint8List.fromList([...original.sublist(0, 8), ...original.skip(9)]),
    );
    await expectLater(
      context.formats.exportQuestionBank(),
      throwsA(isA<StudyExportException>()),
    );
  });

  test('已有题目引用本机 AI 记录 ID 时预览报错且不写入', () async {
    await _importBoth(context);
    final incoming = _questionBank();
    (incoming['questions'] as List).add({
      'id': 'Q-COLLISION',
      'paper_id': 'P-2025-G7-MATH-MID',
      'type': 'other',
      'stem': '测试 AI 记录 ID 冲突。',
      'personal': {
        'ai_generations': [
          {
            'id': 'AI-Q-2025-G7-MATH-MID-001-01',
            'model': 'x',
            'prompt_version': '1',
            'generated_at': '2025-03-06T08:00:00Z',
            'raw_response': '{}',
            'answer': '',
            'explanation_markdown': '',
            'suggested_links': [],
            'insufficient_basis': false,
            'adopted': true,
          },
        ],
      },
    });
    final plan = await context.formats.prepare(_questionBankBytes(incoming));
    expect(plan.preview.canImport, isFalse);
    expect(
      plan.preview.errors.map((issue) => issue.code),
      contains('duplicate_ai_generation_id'),
    );
    expect(
      plan.preview.errors.map((issue) => issue.path),
      contains(r'$.questions[2].personal.ai_generations[0].id'),
    );
    await expectLater(
      context.formats.apply(plan),
      throwsA(isA<StudyImportException>()),
    );
    expect(await context.data.repository.getQuestion('Q-COLLISION'), isNull);
  });

  test('列表按 ID/order 稳定排序，支持筛选、搜索和分页', () async {
    await _importBoth(context);
    final repo = context.data.repository;
    final page1 = await repo.listKnowledgePoints(limit: 1);
    final page2 = await repo.listKnowledgePoints(limit: 1, offset: 1);
    expect(page1.single.id, 'MATH-G7-UP-0103');
    expect(page2.single.id, 'MATH-G7-UP-0201');
    expect(
      (await repo.listKnowledgePoints(
        grade: '七年级',
        subject: '数学',
        query: '加法',
      )).single.id,
      'MATH-G7-UP-0201',
    );
    expect(
      (await repo.listKnowledgePoints(query: '绝对值')).single.id,
      'MATH-G7-UP-0201',
    );
    final questions = await repo.listQuestions(
      limit: 1,
      offset: 0,
      grade: '七年级',
      subject: '数学',
      questionType: 'single_choice',
    );
    expect(questions.single.id, 'Q-2025-G7-MATH-MID-001');
    final searched = await repo.listQuestions(query: '若');
    expect(searched.map((q) => q.id), ['Q-2025-G7-MATH-MID-002']);
    final all = await repo.listQuestions(limit: 1, offset: 1);
    expect(all.single.id, 'Q-2025-G7-MATH-MID-002');
    expect(await repo.listPapers(), hasLength(1));
    final withPersonal = await repo.listQuestions(
      includePersonal: true,
      paperId: 'P-2025-G7-MATH-MID',
    );
    expect(
      withPersonal.firstWhere((q) => q.id.endsWith('001')).personal,
      isNotNull,
    );
    expect(
      withPersonal.firstWhere((q) => q.id.endsWith('002')).personal,
      isNull,
    );
  });

  test('超过文件大小上限时给出明确错误且不解析', () async {
    final tooLarge = Uint8List(StudyLimits.maxImportBytes + 1);
    final plan = await context.formats.prepare(tooLarge);
    expect(plan.preview.canImport, isFalse);
    expect(plan.preview.errors.single.code, 'file_too_large');
    expect(plan.preview.errors.single.path, r'$');
    expect(await context.data.repository.countKnowledgePoints(), 0);
  });

  test('导入声明与本机个人关联重叠时保留来源，导出仍可再次导入', () async {
    await _importBoth(context);
    final repo = context.data.repository;
    const q1Id = 'Q-2025-G7-MATH-MID-001';
    final incoming = _questionBank();
    final incomingQ1 =
        (incoming['questions'] as List)[0] as Map<String, dynamic>;
    incomingQ1['knowledge_point_ids'] = ['MATH-G7-UP-0201', 'MATH-G7-UP-0103'];
    final plan = await context.formats.prepare(_questionBankBytes(incoming));
    expect(plan.preview.valid, isTrue, reason: '${plan.preview.errors}');
    expect(plan.preview.counts.newLinks, 0);
    final result = await context.formats.apply(plan);
    expect(result.linksInserted, 0);

    final rowFor0103 = (await repo.getQuestionLinks(q1Id))
        .singleWhere((link) => link.knowledgePointId == 'MATH-G7-UP-0103');
    expect(rowFor0103.source, StudyLinkSource.manual);
    expect(rowFor0103.status, StudyLinkStatus.confirmed);
    final effective = await repo.getEffectiveLinks(q1Id);
    expect(effective.map((link) => link.knowledgePointId), [
      'MATH-G7-UP-0103',
      'MATH-G7-UP-0201',
    ]);
    expect(
      effective.every((link) => link.status == StudyLinkStatus.confirmed),
      isTrue,
    );

    final exported = await context.formats.exportQuestionBank();
    final exportedQ1 =
        ((jsonDecode(exported)['questions'] as List)[0]
            as Map<String, dynamic>);
    expect((exportedQ1['knowledge_point_ids'] as List).cast<String>(), [
      'MATH-G7-UP-0103',
      'MATH-G7-UP-0201',
    ]);
    expect(
      ((exportedQ1['personal'] as Map)['links'] as List)
          .cast<Map<String, dynamic>>()
          .map((link) => link['knowledge_point_id']),
      ['MATH-G7-UP-0103'],
    );
    expect(
      (await context.formats.prepare(utf8.encode(exported))).preview.valid,
      isTrue,
    );

    await clearStudyData(context);
    await context.formats.importBytes(_knowledgeBaseBytes());
    final reimport = await context.formats.importBytes(utf8.encode(exported));
    expect(reimport.preview.counts.newLinks, 3);
    expect(reimport.linksInserted, 3);
    final reimported0103 = (await repo.getQuestionLinks(q1Id))
        .singleWhere((link) => link.knowledgePointId == 'MATH-G7-UP-0103');
    expect(reimported0103.source, StudyLinkSource.manual);
    expect(await context.formats.exportQuestionBank(), exported);
  });

  test('重新导入时只移除不再声明的导入关联，不影响个人关联', () async {
    await _importBoth(context);
    final repo = context.data.repository;
    const q2Id = 'Q-2025-G7-MATH-MID-002';
    final incoming = _questionBank();
    final incomingQ2 =
        (incoming['questions'] as List)[1] as Map<String, dynamic>;
    incomingQ2['knowledge_point_ids'] = ['MATH-G7-UP-0201'];
    final plan = await context.formats.prepare(_questionBankBytes(incoming));
    expect(plan.preview.valid, isTrue, reason: '${plan.preview.errors}');
    expect(plan.preview.counts.newLinks, 1);
    final result = await context.formats.apply(plan);
    expect(result.linksInserted, 1);

    expect((await repo.getQuestion(q2Id))!.knowledgePointIds, [
      'MATH-G7-UP-0201',
    ]);
    final rows = await repo.getQuestionLinks(q2Id);
    expect(rows.map((link) => link.knowledgePointId), ['MATH-G7-UP-0201']);
    expect(rows.single.source, StudyLinkSource.imported);
    expect(
      (await repo.getEffectiveLinks(q2Id)).map((link) => link.knowledgePointId),
      ['MATH-G7-UP-0201'],
    );

    final exported = await context.formats.exportQuestionBank();
    final exportedQ2 =
        ((jsonDecode(exported)['questions'] as List)[1]
            as Map<String, dynamic>);
    expect((exportedQ2['knowledge_point_ids'] as List).cast<String>(), [
      'MATH-G7-UP-0201',
    ]);
    await clearStudyData(context);
    await context.formats.importBytes(_knowledgeBaseBytes());
    await context.formats.importBytes(utf8.encode(exported));
    expect(await context.formats.exportQuestionBank(), exported);
  });

  test('Schema 合法的整数形式小数（2.0 等）被规范化为整数而非崩溃', () async {
    final kb = _knowledgeBase();
    ((kb['knowledge_points'] as List)[0] as Map)['difficulty'] = 2.0;
    final kbPlan = await context.formats.prepare(_knowledgeBaseBytes(kb));
    expect(kbPlan.preview.valid, isTrue, reason: '${kbPlan.preview.errors}');
    await context.formats.apply(kbPlan);
    expect(
      (await context.data.repository.getKnowledgePoint('MATH-G7-UP-0103'))!
          .difficulty,
      2,
    );
    expect(
      await context.formats.exportKnowledgeBase(),
      contains('"difficulty": 2'),
    );

    final qb = _questionBank();
    ((qb['papers'] as List)[0] as Map)['year'] = 2025.0;
    ((qb['papers'] as List)[0] as Map)['duration_minutes'] = 120.0;
    ((qb['questions'] as List)[0] as Map)['order'] = 1.0;
    ((qb['questions'] as List)[0] as Map)['difficulty'] = 2.0;
    ((qb['questions'] as List)[1] as Map)['order'] = 2.0;
    final qbPlan = await context.formats.prepare(_questionBankBytes(qb));
    expect(qbPlan.preview.valid, isTrue, reason: '${qbPlan.preview.errors}');
    await context.formats.apply(qbPlan);
    final paper = await context.data.repository.getPaper('P-2025-G7-MATH-MID');
    expect(paper!.year, 2025);
    expect(paper.durationMinutes, 120);
    final q1 = await context.data.repository.getQuestion(
      'Q-2025-G7-MATH-MID-001',
    );
    expect(q1!.order, 1);
    expect(q1.difficulty, 2);
  });
}
