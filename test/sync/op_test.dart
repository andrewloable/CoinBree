import 'dart:convert';
import 'dart:typed_data';

import 'package:coinbree/sync/op.dart';
import 'package:flutter_test/flutter_test.dart';

Op op({
  String table = 'txn',
  String id = 'id-1',
  int hlc = 10,
  String by = 'dev',
  bool deleted = false,
  Map<String, Object?> row = const {'name': 'A', 'amount_minor': 5},
}) => Op(table: table, id: id, hlc: hlc, by: by, deleted: deleted, row: row);

Uint8List bytes(Object json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

void main() {
  test('content sorts the keys', () {
    expect(op().content, '{"amount_minor":5,"deleted":0,"name":"A"}');
  });

  test('content marks a deletion', () {
    expect(
      op(deleted: true).content,
      '{"amount_minor":5,"deleted":1,"name":"A"}',
    );
  });

  test('content does not depend on insertion order', () {
    expect(
      op(row: {'amount_minor': 5, 'name': 'A'}).content,
      op(row: {'name': 'A', 'amount_minor': 5}).content,
    );
  });

  test('toJson and fromJson round trip', () {
    final a = op(
      row: {'note': null, 'name': 'x', 'amount_minor': 3},
      deleted: true,
    );
    final b = Op.fromJson(jsonDecode(jsonEncode(a.toJson())))!;
    expect(
      (b.table, b.id, b.hlc, b.by, b.deleted),
      (a.table, a.id, a.hlc, a.by, a.deleted),
    );
    expect(b.row, a.row);
  });

  test('toJson leaves deleted out when false', () {
    expect(op().toJson().containsKey('deleted'), isFalse);
  });

  test('fromJson rejects', () {
    final good = op().toJson();
    Map<String, Object?> with_(String k, Object? v) => {...good, k: v};
    final bad = <Object?>[
      'not a map',
      {...good}..remove('table'),
      with_('id', ''),
      with_('hlc', '10'),
      with_('hlc', -1),
      {...good}..remove('row'),
      with_('row', {'a': 1.5}),
      with_('row', {'a': true}),
      with_('row', {
        'a': [1],
      }),
      with_('row', {
        'a': {'b': 1},
      }),
      with_('deleted', 2),
      with_('table', 'x' * 101),
    ];
    for (final b in bad) {
      expect(Op.fromJson(b), isNull, reason: '$b');
    }
  });

  test('fromJson accepts an empty by', () {
    expect(Op.fromJson({...op().toJson(), 'by': ''}), isNotNull);
  });

  test('compareVersions orders by hlc first', () {
    expect(compareVersions(5, 'z', 'z', 6, 'a', 'a'), lessThan(0));
  });

  test('compareVersions orders by by second', () {
    expect(compareVersions(5, 'a', 'z', 5, 'b', 'a'), lessThan(0));
  });

  test('compareVersions orders by content last', () {
    expect(compareVersions(5, 'a', 'x', 5, 'a', 'y'), lessThan(0));
    expect(compareVersions(5, 'a', 'x', 5, 'a', 'x'), 0);
  });

  test('incomingWins', () {
    final o = op(hlc: 10, by: 'b');
    bool wins(int h, String by, String c) =>
        incomingWins(o, storedHlc: h, storedBy: by, storedContent: c);
    expect(wins(9, 'b', o.content), isTrue);
    expect(wins(11, 'b', o.content), isFalse);
    expect(wins(10, 'a', o.content), isTrue);
    expect(wins(10, 'b', '{"a":0}'), isTrue);
    expect(wins(10, 'b', o.content), isFalse);
  });

  test('an entry with a currency operation is version 2', () {
    const cur = Op(
      table: 'currency',
      id: 'USD',
      hlc: 3,
      by: 'a',
      row: {'rate': '56.25', 'main': 0},
    );
    const acc = Op(table: 'account', id: 'a1', hlc: 2, by: 'a', row: {});
    Map<String, Object?> json(List<Op> ops) =>
        jsonDecode(utf8.decode(encodeEntry(ops))) as Map<String, Object?>;
    expect(json([acc, cur])['v'], 2);
    expect(json([acc])['v'], 1, reason: 'an entry without one is version 1');
    expect(maxEntryVersion, 2);
    final d = decodeEntry(encodeEntry([acc, cur]));
    expect((d.ops.length, d.newerVersion, d.skipped), (2, false, 0));
    final v1 = decodeEntry(encodeEntry([acc]));
    expect((v1.ops.length, v1.newerVersion), (1, false));
  });

  test('version 3 is reported as newer', () {
    final d = decodeEntry(Uint8List.fromList(utf8.encode('{"v":3,"ops":[]}')));
    expect(d.newerVersion, isTrue);
  });

  test('an MVP reader would stop at a version 2 entry', () {
    // The MVP build's decodeEntry reports newerVersion for any v above 1 and
    // stops its log there (its maxEntryVersion was 1), so a currency
    // operation is never skipped past: the cursor waits until that device is
    // updated. Here the check is the version a currency entry carries.
    const cur = Op(
      table: 'currency',
      id: 'EUR',
      hlc: 3,
      by: 'a',
      row: {'rate': '', 'main': 1},
    );
    final v = (jsonDecode(utf8.decode(encodeEntry([cur]))) as Map)['v'] as int;
    const mvpMaxEntryVersion = 1;
    expect(v > mvpMaxEntryVersion, isTrue);
  });

  test('encodeEntry and decodeEntry round trip', () {
    final ops = [op(id: '1'), op(id: '2', deleted: true), op(id: '3')];
    final d = decodeEntry(encodeEntry(ops));
    expect(d.ops.map((o) => o.toJson()), ops.map((o) => o.toJson()));
    expect(d.skipped, 0);
    expect(d.newerVersion, isFalse);
  });

  test('encodeEntry rejects an empty list and 501 ops', () {
    expect(() => encodeEntry([]), throwsArgumentError);
    expect(() => encodeEntry(List.filled(501, op())), throwsArgumentError);
    expect(encodeEntry(List.filled(500, op())), isNotEmpty);
  });

  test('decodeEntry counts a bad op and keeps the rest', () {
    final ops = [
      op(id: '1').toJson(),
      {
        ...op(id: '2').toJson(),
        'row': {'a': 1.5},
      },
      op(id: '3').toJson(),
    ];
    final d = decodeEntry(bytes({'v': 1, 'ops': ops}));
    expect(d.ops.map((o) => o.id), ['1', '3']);
    expect(d.skipped, 1);
  });

  test('decodeEntry skips garbage', () {
    for (final b in [
      Uint8List.fromList([0xff, 0xfe]),
      bytes([]),
      bytes({'v': 1}),
      bytes({'v': 1, 'ops': 5}),
      bytes({'ops': []}),
      bytes({'v': '1', 'ops': []}),
    ]) {
      final d = decodeEntry(b);
      expect(d.ops, isEmpty);
      expect(d.skipped, 1);
      expect(d.newerVersion, isFalse);
    }
  });

  test('decodeEntry reports a newer version', () {
    final d = decodeEntry(bytes({'v': maxEntryVersion + 1, 'ops': []}));
    expect(d.ops, isEmpty);
    expect(d.skipped, 0);
    expect(d.newerVersion, isTrue);
  });

  test('decodeEntry skips an entry with too many ops', () {
    final ops = List.filled(501, op().toJson());
    final d = decodeEntry(bytes({'v': 1, 'ops': ops}));
    expect(d.ops, isEmpty);
    expect(d.skipped, 1);
  });

  test('chunkOps', () {
    final ops = List.generate(1201, (i) => op(id: '$i'));
    final chunks = chunkOps(ops);
    expect(chunks.map((c) => c.length), [500, 500, 201]);
    expect(chunks.expand((c) => c).map((o) => o.id), ops.map((o) => o.id));
    expect(chunkOps([]), isEmpty);
  });
}
