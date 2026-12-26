import 'dart:io';

import 'package:study_core/study_core.dart';
import 'package:test/test.dart';

import 'study_test_support.dart';

const String _note = '/2025-03-10 学习笔记';
const String _t0 = '2025-01-01T08:00:00.000Z';
const String _t1 = '2025-01-01T09:00:00.000Z';

StudyNoteReference _kp(String id) =>
    StudyNoteReference(itemType: StudyNoteItemType.knowledgePoint, itemId: id);

StudyNoteReference _q(String id) =>
    StudyNoteReference(itemType: StudyNoteItemType.question, itemId: id);

String _key(StudyNoteLink link) => '${link.itemType.wireName}:${link.itemId}';

Map<String, StudyNoteLink> _byKey(List<StudyNoteLink> links) => {
  for (final link in links) _key(link): link,
};

Future<int> _rowCount(StudyTestContext context) async {
  final rows = await context.data.database.database.rawQuery(
    'SELECT COUNT(*) AS c FROM study_note_links',
  );
  return rows.first['c']! as int;
}

final Matcher _throwsEmptyNotePath = throwsA(
  isA<ArgumentError>().having(
    (error) => error.message,
    'message',
    'notePath 不能为空',
  ),
);

final Matcher _throwsEmptyItemId = throwsA(
  isA<ArgumentError>().having(
    (error) => error.message,
    'message',
    'itemId 不能为空',
  ),
);

final Matcher _throwsEmptyPrefix = throwsA(
  isA<ArgumentError>().having(
    (error) => error.message,
    'message',
    'prefix 不能为空',
  ),
);

void main() {
  late StudyTestContext context;
  late StudyRepository repository;

  setUp(() async {
    context = await openStudyTestContext();
    repository = context.data.repository;
  });

  tearDown(() async {
    await context.dispose();
  });

  test('addNoteLinks 使用固定 UTC 时间、输入去重并保持幂等', () async {
    await repository.addNoteLinks(_note, [
      _kp('KP-1'),
      _kp('KP-1'),
      _q('Q-1'),
      _kp('KP-1'),
      _q('Q-1'),
    ], now: DateTime.utc(2025, 3, 10, 12));

    final first = await repository.getNoteLinks(_note);
    expect(first, hasLength(2));
    expect(first.map(_key).toSet(), {'knowledge_point:KP-1', 'question:Q-1'});
    expect(first.map((link) => link.notePath).toSet(), {_note});
    expect(first.map((link) => link.createdAt).toSet(), {
      '2025-03-10T12:00:00.000Z',
    });
    for (final link in first) {
      expect(
        link.createdAt,
        matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$')),
      );
    }

    // Calling again with overlapping references keeps the original
    // created_at, while genuinely new references use the new now.
    await repository.addNoteLinks(_note, [
      _kp('KP-1'),
      _q('Q-1'),
      _q('Q-2'),
      _q('Q-2'),
    ], now: DateTime.utc(2025, 3, 11, 8, 30, 15));
    final second = _byKey(await repository.getNoteLinks(_note));
    expect(second.keys.toSet(), {
      'knowledge_point:KP-1',
      'question:Q-1',
      'question:Q-2',
    });
    expect(
      second['knowledge_point:KP-1']!.createdAt,
      '2025-03-10T12:00:00.000Z',
    );
    expect(second['question:Q-1']!.createdAt, '2025-03-10T12:00:00.000Z');
    expect(second['question:Q-2']!.createdAt, '2025-03-11T08:30:15.000Z');

    // A non-UTC input is converted to UTC before formatting.
    await repository.addNoteLinks('/local time note', [
      _kp('KP-TZ'),
    ], now: DateTime.parse('2025-03-10T12:00:00+08:00'));
    final local = await repository.getNoteLinks('/local time note');
    expect(local.single.createdAt, '2025-03-10T04:00:00.000Z');
  });

  test('addNoteLinks 原样保存调用方路径且不要求笔记或条目存在', () async {
    const path = '/2025-03-10 学习笔记';
    await repository.addNoteLinks(path, [
      _kp('MISSING-KP'),
      _q('MISSING-Q'),
    ], now: DateTime.utc(2025, 3, 10, 12));
    final links = await repository.getNoteLinks(path);
    expect(links, hasLength(2));
    expect(links.map((link) => link.notePath).toSet(), {path});
    // The database is empty apart from these links: neither the note file nor
    // the knowledge point/question rows need to exist.
    expect(await repository.getKnowledgePoint('MISSING-KP'), isNull);
    expect(await repository.getQuestion('MISSING-Q'), isNull);
    // No extension or slash normalization is applied to notePath.
    expect(await repository.getNoteLinks('$path.sbn2'), isEmpty);
    expect(await repository.getNoteLinks('$path/'), isEmpty);
    expect(await _rowCount(context), 2);
  });

  test('addNoteLinks 与读取方法校验空参数，空列表不写入', () async {
    await expectLater(
      repository.addNoteLinks('', [_kp('KP-1')]),
      _throwsEmptyNotePath,
    );
    await expectLater(
      repository.addNoteLinks('', const []),
      _throwsEmptyNotePath,
    );
    await expectLater(
      repository.addNoteLinks(_note, [_kp('KP-OK'), _q('')]),
      _throwsEmptyItemId,
    );
    await expectLater(repository.getNoteLinks(''), _throwsEmptyNotePath);
    await expectLater(
      repository.getLinksForItem(StudyNoteItemType.knowledgePoint, ''),
      _throwsEmptyItemId,
    );
    expect(await _rowCount(context), 0);

    await repository.addNoteLinks(_note, const []);
    await repository.addNoteLinks(
      _note,
      const [],
      now: DateTime.utc(2025, 1, 1),
    );
    expect(await repository.getNoteLinks(_note), isEmpty);
    expect(await _rowCount(context), 0);

    // Every item is validated before the transaction writes anything.
    await expectLater(
      repository.addNoteLinks(_note, [_kp('KP-OK'), _q('')]),
      _throwsEmptyItemId,
    );
    expect(await _rowCount(context), 0);
  });

  test('模型支持 wireName 解析与值相等', () {
    expect(StudyNoteItemType.knowledgePoint.wireName, 'knowledge_point');
    expect(StudyNoteItemType.question.wireName, 'question');
    expect(
      StudyNoteItemType.fromWireName('knowledge_point'),
      StudyNoteItemType.knowledgePoint,
    );
    expect(
      StudyNoteItemType.fromWireName('question'),
      StudyNoteItemType.question,
    );
    expect(() => StudyNoteItemType.fromWireName('other'), throwsStateError);

    expect(_kp('A'), _kp('A'));
    expect(_kp('A').hashCode, _kp('A').hashCode);
    expect(_kp('A'), isNot(_q('A')));
    expect(_kp('A'), isNot(_kp('B')));
    expect(_kp('A').toString(), contains('knowledge_point'));
    expect(_kp('A').toString(), contains('A'));

    const first = StudyNoteLink(
      notePath: '/n',
      itemType: StudyNoteItemType.question,
      itemId: 'Q-1',
      createdAt: _t0,
    );
    const same = StudyNoteLink(
      notePath: '/n',
      itemType: StudyNoteItemType.question,
      itemId: 'Q-1',
      createdAt: _t0,
    );
    const otherTimestamp = StudyNoteLink(
      notePath: '/n',
      itemType: StudyNoteItemType.question,
      itemId: 'Q-1',
      createdAt: _t1,
    );
    expect(first, same);
    expect(first.hashCode, same.hashCode);
    expect(first, isNot(otherTimestamp));
    expect(first, isNot(_kp('Q-1')));
    expect(first.toString(), contains('/n'));
  });

  test('getNoteLinks 按 created_at、item_type、item_id 稳定排序', () async {
    const note = '/sort note';
    await repository.addNoteLinks(note, [
      _q('Q-B'),
      _kp('KP-B'),
      _kp('KP-A'),
    ], now: DateTime.utc(2025, 1, 1, 10));
    await repository.addNoteLinks(note, [
      _kp('KP-0'),
      _q('Q-A'),
    ], now: DateTime.utc(2025, 1, 1, 9));
    await repository.addNoteLinks(note, [
      _kp('KP-Z'),
    ], now: DateTime.utc(2025, 1, 1, 11));
    await repository.addNoteLinks('/other note', [
      _kp('KP-OTHER'),
    ], now: DateTime.utc(2025, 1, 1, 8));

    final links = await repository.getNoteLinks(note);
    expect(links.map(_key).toList(), [
      'knowledge_point:KP-0',
      'question:Q-A',
      'knowledge_point:KP-A',
      'knowledge_point:KP-B',
      'question:Q-B',
      'knowledge_point:KP-Z',
    ]);
    expect(links.map((link) => link.createdAt).toList(), [
      '2025-01-01T09:00:00.000Z',
      '2025-01-01T09:00:00.000Z',
      '2025-01-01T10:00:00.000Z',
      '2025-01-01T10:00:00.000Z',
      '2025-01-01T10:00:00.000Z',
      '2025-01-01T11:00:00.000Z',
    ]);
    // Repeated reads return the same stable order.
    expect(
      (await repository.getNoteLinks(note)).map(_key).toList(),
      links.map(_key).toList(),
    );
  });

  test('getLinksForItem 按类型+ID 精确过滤并按 note_path 排序', () async {
    await repository.addNoteLinks('/notes/c', [
      _kp('SAME'),
      _q('SAME'),
    ], now: DateTime.utc(2025, 1, 1, 10, 2));
    await repository.addNoteLinks('/notes/a', [
      _kp('SAME'),
      _q('OTHER'),
    ], now: DateTime.utc(2025, 1, 1, 10, 3));
    await repository.addNoteLinks('/notes/b', [
      _kp('SAME'),
      _kp('SAME-2'),
      _q('SAME'),
    ], now: DateTime.utc(2025, 1, 1, 10, 1));

    final knowledgePointLinks = await repository.getLinksForItem(
      StudyNoteItemType.knowledgePoint,
      'SAME',
    );
    // note_path is the primary sort key, even though created_at is not in
    // path order.
    expect(knowledgePointLinks.map((link) => link.notePath).toList(), [
      '/notes/a',
      '/notes/b',
      '/notes/c',
    ]);
    expect(knowledgePointLinks.map((link) => link.createdAt).toList(), [
      '2025-01-01T10:03:00.000Z',
      '2025-01-01T10:01:00.000Z',
      '2025-01-01T10:02:00.000Z',
    ]);
    expect(
      knowledgePointLinks.every(
        (link) =>
            link.itemType == StudyNoteItemType.knowledgePoint &&
            link.itemId == 'SAME',
      ),
      isTrue,
    );

    final questionLinks = await repository.getLinksForItem(
      StudyNoteItemType.question,
      'SAME',
    );
    expect(questionLinks.map((link) => link.notePath).toList(), [
      '/notes/b',
      '/notes/c',
    ]);
    expect(
      questionLinks.every(
        (link) =>
            link.itemType == StudyNoteItemType.question &&
            link.itemId == 'SAME',
      ),
      isTrue,
    );

    // Same id string on the other type, and longer ids, never leak in.
    expect(
      await repository.getLinksForItem(StudyNoteItemType.question, 'SAME-2'),
      isEmpty,
    );
    expect(
      await repository.getLinksForItem(
        StudyNoteItemType.knowledgePoint,
        'SAME-2',
      ),
      hasLength(1),
    );
    expect(
      await repository.getLinksForItem(
        StudyNoteItemType.knowledgePoint,
        'missing',
      ),
      isEmpty,
    );
  });

  test('renameNotePath 正常重命名，冲突时合并并保留目标 created_at', () async {
    const oldPath = '/folder/old note';
    const newPath = '/folder/新笔记';
    final t0 = DateTime.utc(2025, 1, 1, 8);
    final t1 = DateTime.utc(2025, 1, 1, 9);

    await repository.addNoteLinks(newPath, [
      _kp('SHARED'),
      _q('Q-TARGET'),
    ], now: t0);
    await repository.addNoteLinks(oldPath, [
      _kp('SHARED'),
      _q('Q-OLD'),
      _kp('KP-OLD'),
    ], now: t1);
    await repository.addNoteLinks('/folder/other', [_kp('OTHER')], now: t0);

    await repository.renameNotePath(oldPath, newPath);

    expect(await repository.getNoteLinks(oldPath), isEmpty);
    final merged = _byKey(await repository.getNoteLinks(newPath));
    expect(merged.keys.toSet(), {
      'knowledge_point:SHARED',
      'question:Q-TARGET',
      'question:Q-OLD',
      'knowledge_point:KP-OLD',
    });
    // Target's older rows keep their created_at; only overlapping rows collide.
    expect(merged['knowledge_point:SHARED']!.createdAt, _t0);
    expect(merged['question:Q-TARGET']!.createdAt, _t0);
    expect(merged['question:Q-OLD']!.createdAt, _t1);
    expect(merged['knowledge_point:KP-OLD']!.createdAt, _t1);
    expect(merged.values.map((link) => link.notePath).toSet(), {newPath});
    expect((await repository.getNoteLinks('/folder/other')).map(_key), [
      'knowledge_point:OTHER',
    ]);

    // Repeating the rename after the source is gone changes nothing.
    await repository.renameNotePath(oldPath, newPath);
    expect(_byKey(await repository.getNoteLinks(newPath)).keys.toSet(), {
      ...merged.keys,
    });

    // old == new is a no-op; a missing source touches neither path.
    await repository.renameNotePath(newPath, newPath);
    expect(_byKey(await repository.getNoteLinks(newPath)).keys.toSet(), {
      ...merged.keys,
    });
    await repository.renameNotePath('/missing/old', '/missing/new');
    expect(await repository.getNoteLinks('/missing/old'), isEmpty);
    expect(await repository.getNoteLinks('/missing/new'), isEmpty);
    await repository.renameNotePath('/missing/old', newPath);
    expect(_byKey(await repository.getNoteLinks(newPath)).keys.toSet(), {
      ...merged.keys,
    });

    await expectLater(
      repository.renameNotePath('', newPath),
      _throwsEmptyNotePath,
    );
    await expectLater(
      repository.renameNotePath(oldPath, ''),
      _throwsEmptyNotePath,
    );
    expect(_byKey(await repository.getNoteLinks(newPath)).keys.toSet(), {
      ...merged.keys,
    });
  });

  test('renameNotePathPrefix 移动目录、包含目录自身并守住前缀边界', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    final t1 = DateTime.utc(2025, 1, 1, 9);
    await repository.addNoteLinks('/dir/a', [_kp('A1'), _q('A-Q')], now: t1);
    await repository.addNoteLinks('/dir/sub/b', [_kp('B1')], now: t1);
    await repository.addNoteLinks('/dir', [_kp('DIR-ROOT')], now: t0);
    await repository.addNoteLinks('/directory/a', [_kp('OUTSIDE')], now: t0);
    await repository.addNoteLinks('/dir2/a', [_kp('DIR2')], now: t0);
    await repository.addNoteLinks('/other', [_kp('OTHER')], now: t0);

    await repository.renameNotePathPrefix('/dir', '/new');

    expect(await repository.getNoteLinks('/dir'), isEmpty);
    expect(await repository.getNoteLinks('/dir/a'), isEmpty);
    expect(await repository.getNoteLinks('/dir/sub/b'), isEmpty);
    // The prefix itself moves to exactly the new prefix.
    expect((await repository.getNoteLinks('/new')).map(_key), [
      'knowledge_point:DIR-ROOT',
    ]);
    expect(_byKey(await repository.getNoteLinks('/new/a')).keys.toSet(), {
      'knowledge_point:A1',
      'question:A-Q',
    });
    expect((await repository.getNoteLinks('/new/sub/b')).map(_key), [
      'knowledge_point:B1',
    ]);
    final movedA = _byKey(await repository.getNoteLinks('/new/a'));
    expect(movedA.values.map((link) => link.createdAt).toSet(), {
      '2025-01-01T09:00:00.000Z',
    });
    // /directory/a and /dir2/a do not start with /dir/.
    expect((await repository.getNoteLinks('/directory/a')).map(_key), [
      'knowledge_point:OUTSIDE',
    ]);
    expect((await repository.getNoteLinks('/dir2/a')).map(_key), [
      'knowledge_point:DIR2',
    ]);
    expect((await repository.getNoteLinks('/other')).map(_key), [
      'knowledge_point:OTHER',
    ]);
    expect(await _rowCount(context), 7);
  });

  test('renameNotePathPrefix 处理尾斜杠、old==new 与无匹配', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/dir/a', [_kp('K1')], now: t0);
    await repository.addNoteLinks('/directory/b', [_kp('K2')], now: t0);

    // Trailing slashes are normalized away on both sides.
    await repository.renameNotePathPrefix('/dir/', '/dir');
    await repository.renameNotePathPrefix('/dir', '/dir//');
    expect((await repository.getNoteLinks('/dir/a')).map(_key), [
      'knowledge_point:K1',
    ]);
    expect((await repository.getNoteLinks('/directory/b')).map(_key), [
      'knowledge_point:K2',
    ]);

    await repository.renameNotePathPrefix('/dir/', '/mobile/');
    expect(await repository.getNoteLinks('/dir/a'), isEmpty);
    expect(await repository.getNoteLinks('/mobile'), isEmpty);
    expect((await repository.getNoteLinks('/mobile/a')).map(_key), [
      'knowledge_point:K1',
    ]);
    expect((await repository.getNoteLinks('/directory/b')).map(_key), [
      'knowledge_point:K2',
    ]);

    await repository.renameNotePathPrefix('/absent', '/elsewhere');
    expect(await repository.getNoteLinks('/elsewhere'), isEmpty);
    expect((await repository.getNoteLinks('/mobile/a')).map(_key), [
      'knowledge_point:K1',
    ]);
    expect((await repository.getNoteLinks('/directory/b')).map(_key), [
      'knowledge_point:K2',
    ]);
    expect(await _rowCount(context), 2);

    await expectLater(
      repository.renameNotePathPrefix('', '/new'),
      _throwsEmptyPrefix,
    );
    await expectLater(
      repository.renameNotePathPrefix('/mobile', ''),
      _throwsEmptyPrefix,
    );
    expect((await repository.getNoteLinks('/mobile/a')).map(_key), [
      'knowledge_point:K1',
    ]);
    expect(await _rowCount(context), 2);
  });

  test('renameNotePathPrefix 与目标冲突时合并，不丢条目且保留目标时间', () async {
    const oldPrefix = '/src/dir';
    const newPrefix = '/dst/dir';
    final t0 = DateTime.utc(2025, 1, 1, 8);
    final t1 = DateTime.utc(2025, 1, 1, 9);

    await repository.addNoteLinks('$newPrefix/a', [
      _kp('SHARED'),
      _kp('TARGET-ONLY'),
    ], now: t0);
    await repository.addNoteLinks('$newPrefix/sub/b', [
      _kp('SUB-TARGET'),
    ], now: t0);
    await repository.addNoteLinks('$oldPrefix/a', [
      _kp('SHARED'),
      _kp('MOVED-ONLY'),
    ], now: t1);
    await repository.addNoteLinks('$oldPrefix/sub/b', [_q('B')], now: t1);

    await repository.renameNotePathPrefix(oldPrefix, newPrefix);

    expect(await repository.getNoteLinks('$oldPrefix/a'), isEmpty);
    expect(await repository.getNoteLinks('$oldPrefix/sub/b'), isEmpty);
    final mergedA = _byKey(await repository.getNoteLinks('$newPrefix/a'));
    expect(mergedA.keys.toSet(), {
      'knowledge_point:SHARED',
      'knowledge_point:TARGET-ONLY',
      'knowledge_point:MOVED-ONLY',
    });
    expect(mergedA['knowledge_point:SHARED']!.createdAt, _t0);
    expect(mergedA['knowledge_point:TARGET-ONLY']!.createdAt, _t0);
    expect(mergedA['knowledge_point:MOVED-ONLY']!.createdAt, _t1);
    final mergedB = _byKey(await repository.getNoteLinks('$newPrefix/sub/b'));
    expect(mergedB.keys.toSet(), {'knowledge_point:SUB-TARGET', 'question:B'});
    expect(mergedB['knowledge_point:SUB-TARGET']!.createdAt, _t0);
    expect(mergedB['question:B']!.createdAt, _t1);
    expect(await _rowCount(context), 5);
  });

  test('renameNotePathPrefix 把 % 和 _ 当作普通字符并支持中文与 emoji', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/a%b_c/one', [_kp('MATCH1')], now: t0);
    await repository.addNoteLinks('/a%b_c/sub/two', [_kp('MATCH2')], now: t0);
    // These would match a naive LIKE '/a%b_c/%' pattern.
    await repository.addNoteLinks('/aXXbYc/one', [_kp('NOT-LIKE1')], now: t0);
    await repository.addNoteLinks('/a%bXc/one', [_kp('NOT-LIKE2')], now: t0);
    await repository.addNoteLinks('/a%b_c2/one', [_kp('NOT-LIKE3')], now: t0);

    await repository.renameNotePathPrefix('/a%b_c', '/new%_dir');

    expect(await repository.getNoteLinks('/a%b_c/one'), isEmpty);
    expect(await repository.getNoteLinks('/a%b_c/sub/two'), isEmpty);
    expect((await repository.getNoteLinks('/new%_dir/one')).map(_key), [
      'knowledge_point:MATCH1',
    ]);
    expect((await repository.getNoteLinks('/new%_dir/sub/two')).map(_key), [
      'knowledge_point:MATCH2',
    ]);
    expect((await repository.getNoteLinks('/aXXbYc/one')).map(_key), [
      'knowledge_point:NOT-LIKE1',
    ]);
    expect((await repository.getNoteLinks('/a%bXc/one')).map(_key), [
      'knowledge_point:NOT-LIKE2',
    ]);
    expect((await repository.getNoteLinks('/a%b_c2/one')).map(_key), [
      'knowledge_point:NOT-LIKE3',
    ]);
    expect(await _rowCount(context), 5);

    // Chinese characters (3 UTF-8 bytes, 1 SQLite character) and emoji
    // (a surrogate pair in Dart) are both handled by SQLite length/substr.
    await repository.addNoteLinks('/学习资料/数学/笔记', [_kp('CN1')], now: t0);
    await repository.addNoteLinks('/学习资料', [_kp('CN-ROOT')], now: t0);
    await repository.renameNotePathPrefix('/学习资料/', '/归档/学习资料/');
    expect(await repository.getNoteLinks('/学习资料/数学/笔记'), isEmpty);
    expect(await repository.getNoteLinks('/学习资料'), isEmpty);
    expect((await repository.getNoteLinks('/归档/学习资料/数学/笔记')).map(_key), [
      'knowledge_point:CN1',
    ]);
    expect((await repository.getNoteLinks('/归档/学习资料')).map(_key), [
      'knowledge_point:CN-ROOT',
    ]);

    await repository.addNoteLinks('/📘/数学/笔记', [_kp('EMOJI')], now: t0);
    await repository.renameNotePathPrefix('/📘/数学', '/📗/数学');
    expect(await repository.getNoteLinks('/📘/数学/笔记'), isEmpty);
    expect((await repository.getNoteLinks('/📗/数学/笔记')).map(_key), [
      'knowledge_point:EMOJI',
    ]);
  });

  test('renameNotePathPrefix 根前缀覆盖所有绝对路径，不影响相对路径', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/a/one', [_kp('ABS1')], now: t0);
    await repository.addNoteLinks('/two', [_q('ABS2')], now: t0);
    await repository.addNoteLinks('/', [_kp('ROOT-NOTE')], now: t0);
    await repository.addNoteLinks('relative/three', [_kp('REL')], now: t0);

    await repository.renameNotePathPrefix('/', '/archive');

    expect(await repository.getNoteLinks('/'), isEmpty);
    expect(await repository.getNoteLinks('/a/one'), isEmpty);
    expect(await repository.getNoteLinks('/two'), isEmpty);
    expect((await repository.getNoteLinks('/archive/a/one')).map(_key), [
      'knowledge_point:ABS1',
    ]);
    expect((await repository.getNoteLinks('/archive/two')).map(_key), [
      'question:ABS2',
    ]);
    expect((await repository.getNoteLinks('/archive')).map(_key), [
      'knowledge_point:ROOT-NOTE',
    ]);
    expect((await repository.getNoteLinks('relative/three')).map(_key), [
      'knowledge_point:REL',
    ]);

    // Moving back to the root maps every remainder to exactly one leading /.
    await repository.renameNotePathPrefix('/archive/', '/');
    expect((await repository.getNoteLinks('/a/one')).map(_key), [
      'knowledge_point:ABS1',
    ]);
    expect((await repository.getNoteLinks('/two')).map(_key), [
      'question:ABS2',
    ]);
    expect((await repository.getNoteLinks('/')).map(_key), [
      'knowledge_point:ROOT-NOTE',
    ]);
    expect(await repository.getNoteLinks('/archive'), isEmpty);
    expect(await repository.getNoteLinks('/archive/a/one'), isEmpty);
    expect((await repository.getNoteLinks('relative/three')).map(_key), [
      'knowledge_point:REL',
    ]);

    // Root to root is a no-op.
    await repository.renameNotePathPrefix('/', '/');
    expect((await repository.getNoteLinks('/a/one')).map(_key), [
      'knowledge_point:ABS1',
    ]);
    expect(await _rowCount(context), 4);
  });

  test('renameNotePathPrefix 支持把目录移动到自身子目录', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/dir/a', [_kp('N1')], now: t0);
    await repository.addNoteLinks('/dir/sub/b', [_kp('N2')], now: t0);

    await repository.renameNotePathPrefix('/dir', '/dir/archive');

    expect(await repository.getNoteLinks('/dir/a'), isEmpty);
    expect(await repository.getNoteLinks('/dir/sub/b'), isEmpty);
    expect(await repository.getNoteLinks('/dir/archive'), isEmpty);
    expect((await repository.getNoteLinks('/dir/archive/a')).map(_key), [
      'knowledge_point:N1',
    ]);
    expect((await repository.getNoteLinks('/dir/archive/sub/b')).map(_key), [
      'knowledge_point:N2',
    ]);
    expect(await _rowCount(context), 2);
  });

  test('deleteNoteLinks 只删除精确路径，空参数抛错且不写库', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/note', [_kp('N1'), _q('N2')], now: t0);
    await repository.addNoteLinks('/note/sub', [_kp('SUB')], now: t0);
    await repository.addNoteLinks('/note2', [_kp('NOTE2')], now: t0);
    await repository.addNoteLinks('/other', [_kp('OTHER')], now: t0);
    await repository.addNoteLinks('/relative/note', [_kp('REL')], now: t0);

    await repository.deleteNoteLinks('/note');
    expect(await repository.getNoteLinks('/note'), isEmpty);
    expect((await repository.getNoteLinks('/relative/note')).map(_key), [
      'knowledge_point:REL',
    ]);
    expect((await repository.getNoteLinks('/note/sub')).map(_key), [
      'knowledge_point:SUB',
    ]);
    expect((await repository.getNoteLinks('/note2')).map(_key), [
      'knowledge_point:NOTE2',
    ]);
    expect((await repository.getNoteLinks('/other')).map(_key), [
      'knowledge_point:OTHER',
    ]);
    expect(await _rowCount(context), 4);

    await repository.deleteNoteLinks('/missing');
    expect(await _rowCount(context), 4);

    await expectLater(repository.deleteNoteLinks(''), _throwsEmptyNotePath);
    expect(await _rowCount(context), 4);
  });

  test('deleteNoteLinksPrefix 删除目录及自身，不越过路径边界', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/dir', [_kp('SELF')], now: t0);
    await repository.addNoteLinks('/dir/a', [_kp('A')], now: t0);
    await repository.addNoteLinks('/dir/sub/b', [_kp('B')], now: t0);
    await repository.addNoteLinks('/directory/a', [_kp('OUTSIDE')], now: t0);
    await repository.addNoteLinks('/dir2/a', [_kp('DIR2')], now: t0);
    await repository.addNoteLinks('/other', [_kp('OTHER')], now: t0);
    await repository.addNoteLinks('relative/dir/a', [_kp('REL')], now: t0);
    await repository.addNoteLinks('/w%x_y/a', [_kp('W1')], now: t0);
    await repository.addNoteLinks('/wZZxQy/a', [_kp('W2')], now: t0);

    await repository.deleteNoteLinksPrefix('/dir/');
    expect(await repository.getNoteLinks('/dir'), isEmpty);
    expect(await repository.getNoteLinks('/dir/a'), isEmpty);
    expect(await repository.getNoteLinks('/dir/sub/b'), isEmpty);
    for (final path in [
      '/directory/a',
      '/dir2/a',
      '/other',
      'relative/dir/a',
      '/w%x_y/a',
      '/wZZxQy/a',
    ]) {
      expect(await repository.getNoteLinks(path), hasLength(1), reason: path);
    }
    expect((await repository.getNoteLinks('/directory/a')).map(_key), [
      'knowledge_point:OUTSIDE',
    ]);
    expect((await repository.getNoteLinks('relative/dir/a')).map(_key), [
      'knowledge_point:REL',
    ]);
    expect(await _rowCount(context), 6);

    await repository.deleteNoteLinksPrefix('/missing');
    expect(await _rowCount(context), 6);

    // % and _ are literal characters, not LIKE wildcards.
    await repository.deleteNoteLinksPrefix('/w%x_y');
    expect(await repository.getNoteLinks('/w%x_y/a'), isEmpty);
    expect((await repository.getNoteLinks('/wZZxQy/a')).map(_key), [
      'knowledge_point:W2',
    ]);
    expect(await _rowCount(context), 5);

    await expectLater(repository.deleteNoteLinksPrefix(''), _throwsEmptyPrefix);
    expect(await _rowCount(context), 5);
  });

  test('deleteNoteLinksPrefix 根前缀删除所有以 / 开头的关联', () async {
    final t0 = DateTime.utc(2025, 1, 1, 8);
    await repository.addNoteLinks('/a', [_kp('ABS1')], now: t0);
    await repository.addNoteLinks('/dir/b', [_kp('ABS2')], now: t0);
    await repository.addNoteLinks('/', [_kp('ABS-ROOT')], now: t0);
    await repository.addNoteLinks('relative/c', [_kp('REL1')], now: t0);
    await repository.addNoteLinks('dir/relative', [_kp('REL2')], now: t0);

    await repository.deleteNoteLinksPrefix('/');
    expect(await repository.getNoteLinks('/'), isEmpty);
    expect(await repository.getNoteLinks('/a'), isEmpty);
    expect(await repository.getNoteLinks('/dir/b'), isEmpty);
    expect((await repository.getNoteLinks('relative/c')).map(_key), [
      'knowledge_point:REL1',
    ]);
    expect((await repository.getNoteLinks('dir/relative')).map(_key), [
      'knowledge_point:REL2',
    ]);
    expect(await _rowCount(context), 2);

    // Other spellings of the root prefix normalize to `/`.
    await repository.deleteNoteLinksPrefix('///');
    expect(await _rowCount(context), 2);
  });

  test('从版本 1 升级后可以写入、读取、重命名和删除笔记关联', () async {
    final dir = await Directory.systemTemp.createTemp(
      'saber_note_links_upgrade_test_',
    );
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final paths = StudyStoragePaths(dir.path);
    final factory = StudyDatabase.defaultFactory();

    final legacy = await factory.openDatabase(
      paths.databasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await StudyMigrations.migrate(db, from: 0, to: 1);
        },
      ),
    );
    await legacy.insert('knowledge_points', {
      'id': 'KP-OLD',
      'grade': '八年级',
      'subject': '物理',
      'chapter_path_json': '["力学"]',
      'title': '旧知识点',
      'content': '旧内容',
      'keywords_json': '[]',
      'prerequisite_ids_json': '[]',
      'related_ids_json': '[]',
      'asset_ids_json': '[]',
      'created_at': '2025-01-01T00:00:00.000Z',
      'updated_at': '2025-01-01T00:00:00.000Z',
    });
    expect(
      (await legacy.rawQuery('PRAGMA user_version')).first['user_version'],
      1,
    );
    await legacy.close();

    final upgraded = await StudyDatabase.open(paths, databaseFactory: factory);
    addTearDown(upgraded.close);
    final upgradedRepository = StudyRepository(upgraded);

    expect(
      (await upgraded.database.rawQuery('PRAGMA user_version'))
          .first['user_version'],
      StudyDatabase.currentVersion,
    );
    final migrations = await upgraded.database.query(
      'study_schema_migrations',
      orderBy: 'version',
    );
    expect(migrations.map((row) => row['version']), [1, 2, 3]);
    final legacyRows = await upgraded.database.query(
      'knowledge_points',
      where: 'id = ?',
      whereArgs: ['KP-OLD'],
    );
    expect(legacyRows, hasLength(1));
    expect(legacyRows.single['title'], '旧知识点');
    expect(
      (await upgraded.database.rawQuery('PRAGMA foreign_keys'))
          .first['foreign_keys'],
      1,
    );

    // Write/read an association to the legacy item and to a missing item.
    await upgradedRepository.addNoteLinks('/旧笔记', const [
      StudyNoteReference(
        itemType: StudyNoteItemType.knowledgePoint,
        itemId: 'KP-OLD',
      ),
      StudyNoteReference(
        itemType: StudyNoteItemType.question,
        itemId: 'Q-NOT-IMPORTED',
      ),
    ], now: DateTime.utc(2025, 6, 1, 12));
    final links = await upgradedRepository.getNoteLinks('/旧笔记');
    expect(links, hasLength(2));
    expect(links.map(_key).toSet(), {
      'knowledge_point:KP-OLD',
      'question:Q-NOT-IMPORTED',
    });
    expect(links.map((link) => link.createdAt).toSet(), {
      '2025-06-01T12:00:00.000Z',
    });
    final reverse = await upgradedRepository.getLinksForItem(
      StudyNoteItemType.knowledgePoint,
      'KP-OLD',
    );
    expect(reverse.map((link) => link.notePath).toList(), ['/旧笔记']);

    await upgradedRepository.renameNotePath('/旧笔记', '/新笔记');
    expect(await upgradedRepository.getNoteLinks('/旧笔记'), isEmpty);
    expect(await upgradedRepository.getNoteLinks('/新笔记'), hasLength(2));

    await upgradedRepository.deleteNoteLinks('/新笔记');
    expect(await upgradedRepository.getNoteLinks('/新笔记'), isEmpty);
    final legacyAfter = await upgraded.database.query(
      'knowledge_points',
      where: 'id = ?',
      whereArgs: ['KP-OLD'],
    );
    expect(legacyAfter, hasLength(1));
  });
}
