import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';

import 'app_database.dart';
import 'money.dart';

const _header = [
  'date',
  'kind',
  'name',
  'amount',
  'currency',
  'account',
  'to_account',
  'to_amount',
  'to_currency',
  'category',
];

const _pageSize = 1000;

/// The usual CSV rule: a field with a comma, a double quote, CR or LF is
/// wrapped in double quotes, with its double quotes doubled.
String csvField(String value) {
  if (!value.contains(RegExp('[",\r\n]'))) return value;
  return '"${value.replaceAll('"', '""')}"';
}

/// A spreadsheet runs a cell that starts with = + - @ (or a tab or CR) as a
/// formula; a leading ' makes it text.
String safeCell(String value) =>
    value.startsWith(RegExp('[=+\\-@\t\r]')) ? "'$value" : value;

/// Every transaction that is not deleted, newest first, as CSV for
/// spreadsheets: UTF-8 with a byte order mark, CRLF line ends, names rather
/// than IDs. Read in pages, so a long history is not held twice. Every text
/// column can carry text from another device or a backup file, so each one
/// goes through safeCell.
Future<Uint8List> buildTransactionsCsv(AppDatabase db) async {
  final out = BytesBuilder(copy: false)
    ..add(const [0xef, 0xbb, 0xbf])
    ..add(utf8.encode('${_header.join(',')}\r\n'));
  String text(String? v) => csvField(safeCell(v ?? ''));
  List<Variable<Object>>? after;
  while (true) {
    final page = await db
        .customSelect(
          'SELECT t.id, t.date, t.created_at, t.kind, t.name, t.amount_minor, '
          't.to_amount_minor, a.name AS acc, a.currency AS cur, '
          'b.name AS to_acc, b.currency AS to_cur, '
          'CASE WHEN c.deleted = 0 THEN c.name END AS cat '
          'FROM txn t '
          'LEFT JOIN account a ON a.id = t.account_id '
          'LEFT JOIN account b ON b.id = t.to_account_id '
          'LEFT JOIN category c ON c.id = t.category_id '
          'WHERE t.deleted = 0 '
          '${after == null ? '' : 'AND (t.date, t.created_at, t.id) < (?, ?, ?) '}'
          'ORDER BY t.date DESC, t.created_at DESC, t.id DESC '
          'LIMIT $_pageSize',
          variables: after ?? const [],
          readsFrom: {db.txn, db.accounts, db.categories},
        )
        .get();
    for (final r in page) {
      final cur = r.read<String?>('cur') ?? '';
      final toCur = r.read<String?>('to_cur');
      final toAmount = r.read<int?>('to_amount_minor');
      final fields = [
        r.read<String>('date'),
        r.read<String>('kind'),
        text(r.read<String>('name')),
        formatPlain(r.read<int>('amount_minor'), cur),
        text(cur),
        text(r.read<String?>('acc')),
        text(r.read<String?>('to_acc')),
        toAmount == null ? '' : formatPlain(toAmount, toCur ?? ''),
        text(toAmount == null ? '' : toCur),
        text(r.read<String?>('cat')),
      ];
      out.add(utf8.encode('${fields.join(',')}\r\n'));
    }
    if (page.length < _pageSize) break;
    final last = page.last;
    after = [
      Variable<String>(last.read<String>('date')),
      Variable<int>(last.read<int>('created_at')),
      Variable<String>(last.read<String>('id')),
    ];
  }
  return out.takeBytes();
}
