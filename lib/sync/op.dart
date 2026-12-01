import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// The most operations one log entry may hold.
const maxOpsPerEntry = 500;

/// The newest entry version this build reads. An entry holding a currency
/// operation is version 2: a build that knows only version 1 stops there
/// and asks for an update, instead of moving its cursor past rows it cannot
/// store.
const maxEntryVersion = 2;

/// A change to a row as it travels between devices: the whole row after the
/// change, with the hlc of that change and the device that made it. The JSON
/// key names and [content] are a wire format shared by every device.
final class Op {
  const Op({
    required this.table,
    required this.id,
    required this.hlc,
    required this.by,
    required this.row,
    this.deleted = false,
  });

  final String table;
  final String id;
  final int hlc;
  final String by;
  final bool deleted;
  final Map<String, Object?> row;

  /// The row as JSON with its keys in alphabetical order, plus deleted.
  String get content => jsonEncode(
    SplayTreeMap<String, Object?>.of({...row, 'deleted': deleted ? 1 : 0}),
  );

  Map<String, Object?> toJson() => {
    'table': table,
    'id': id,
    'hlc': hlc,
    'by': by,
    'row': row,
    if (deleted) 'deleted': 1,
  };

  static bool _name(Object? v, {bool emptyOk = false}) =>
      v is String && (emptyOk || v.isNotEmpty) && v.length <= 100;

  /// Null for anything that is not a well-formed operation. Never throws.
  static Op? fromJson(Object? json) {
    if (json is! Map) return null;
    final table = json['table'];
    final id = json['id'];
    final by = json['by'];
    final hlc = json['hlc'];
    final row = json['row'];
    final deleted = json['deleted'];
    if (!_name(table) || !_name(id) || !_name(by, emptyOk: true)) return null;
    if (hlc is! int || hlc < 0) return null;
    if (deleted != null && deleted != 0 && deleted != 1) return null;
    if (row is! Map) return null;
    final clean = <String, Object?>{};
    for (final e in row.entries) {
      final v = e.value;
      if (e.key is! String || !(v == null || v is String || v is int)) {
        return null;
      }
      clean[e.key as String] = v;
    }
    return Op(
      table: table as String,
      id: id as String,
      hlc: hlc,
      by: by as String,
      row: clean,
      deleted: deleted == 1,
    );
  }
}

/// Compares (hlc, by, content) in that order.
int compareVersions(
  int hlcA,
  String byA,
  String contentA,
  int hlcB,
  String byB,
  String contentB,
) {
  if (hlcA != hlcB) return hlcA.compareTo(hlcB);
  final b = byA.compareTo(byB);
  return b != 0 ? b : contentA.compareTo(contentB);
}

/// The merge rule: apply [incoming] only if it is greater than what is stored.
bool incomingWins(
  Op incoming, {
  required int storedHlc,
  required String storedBy,
  required String storedContent,
}) =>
    compareVersions(
      incoming.hlc,
      incoming.by,
      incoming.content,
      storedHlc,
      storedBy,
      storedContent,
    ) >
    0;

Uint8List encodeEntry(List<Op> ops) {
  if (ops.isEmpty || ops.length > maxOpsPerEntry) {
    throw ArgumentError.value(
      ops.length,
      'ops',
      'must be 1 to $maxOpsPerEntry',
    );
  }
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'v': ops.any((o) => o.table == 'currency') ? 2 : 1,
        'ops': [for (final o in ops) o.toJson()],
      }),
    ),
  );
}

final class DecodedEntry {
  const DecodedEntry(this.ops, {this.skipped = 0, this.newerVersion = false});
  final List<Op> ops;
  final int skipped;
  final bool newerVersion;
}

const _skippedEntry = DecodedEntry([], skipped: 1);

/// Never throws: anything malformed is counted as skipped.
DecodedEntry decodeEntry(Uint8List bytes) {
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return _skippedEntry;
  }
  if (json is! Map) return _skippedEntry;
  final v = json['v'];
  if (v is int && v > maxEntryVersion) {
    return const DecodedEntry([], newerVersion: true);
  }
  final ops = json['ops'];
  if (v is! int || v < 1 || ops is! List || ops.length > maxOpsPerEntry) {
    return _skippedEntry;
  }
  final out = <Op>[];
  var skipped = 0;
  for (final o in ops) {
    final op = Op.fromJson(o);
    op == null ? skipped++ : out.add(op);
  }
  return DecodedEntry(out, skipped: skipped);
}

/// Consecutive slices of at most [size], in order.
List<List<Op>> chunkOps(List<Op> ops, {int size = maxOpsPerEntry}) => [
  for (var i = 0; i < ops.length; i += size)
    ops.sublist(i, i + size > ops.length ? ops.length : i + size),
];
