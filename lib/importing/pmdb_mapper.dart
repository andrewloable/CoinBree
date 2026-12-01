import '../data/money.dart';
import '../data/rates.dart';
import '../sync/op.dart';
import 'pmdb_reader.dart';

// Pure: PocketMoney records in, CoinBree operations out. The same input
// always gives exactly the same operations, on any device, so importing
// twice or on two devices is harmless. IDs are reused as they are.

const importAuthor = 'pocketmoney';

final _pmDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$');

/// `YYYY-MM-DD HH:MM:SS` read as UTC, in milliseconds times 1,000; 0 when
/// missing or not a real date and time.
int hlcFromPmDate(String? text) {
  final m = text == null ? null : _pmDate.firstMatch(text);
  if (m == null) return 0;
  final p = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
  final d = DateTime.utc(p[0], p[1], p[2], p[3], p[4], p[5]);
  final real =
      d.year == p[0] &&
      d.month == p[1] &&
      d.day == p[2] &&
      d.hour == p[3] &&
      d.minute == p[4] &&
      d.second == p[5];
  return real ? d.millisecondsSinceEpoch * 1000 : 0;
}

final _decimal = RegExp(r'^(-?)(\d{1,6})(?:\.(\d{1,9}))?$');

/// round(value * 255), clamped to 0..255, from decimal text; null if the
/// text is not a decimal. Integer arithmetic, half up.
int? _component(String text) {
  final m = _decimal.firstMatch(text);
  if (m == null) return null;
  final frac = m[3] ?? '';
  var scale = 1;
  for (var i = 0; i < frac.length; i++) {
    scale *= 10;
  }
  final n = int.parse('${m[2]}$frac');
  if (m[1] == '-') return 0;
  final v = (n * 255 * 2 + scale) ~/ (2 * scale);
  return v > 255 ? 255 : v;
}

const _defaultColour = '#7D8491';

/// Four decimals "red green blue alpha" as `#RRGGBB`.
String colourFromPm(String? text) {
  final parts = text?.split(' ');
  if (parts == null || parts.length != 4) return _defaultColour;
  final c = [for (final p in parts.take(3)) _component(p)];
  if (c.contains(null) || _component(parts[3]) == null) return _defaultColour;
  return '#${c.map((v) => v!.toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';
}

String accountTypeFromPm(String? code) {
  final c = code ?? '';
  if (c.contains('CreditCard')) return 'card';
  if (c.endsWith('CashAccount')) return 'cash';
  if (c.endsWith('CheckingAccount')) return 'bank';
  if (c.endsWith('SavingsAccount')) return 'savings';
  if (c.endsWith('AssetsAccount')) return 'asset';
  return 'other';
}

/// A category already in CoinBree, for matching.
final class ExistingCategory {
  const ExistingCategory({
    required this.id,
    required this.name,
    required this.deleted,
    required this.sort,
  });
  final String id;
  final String name;
  final bool deleted;
  final int sort;
}

final class MappedBasics {
  const MappedBasics({
    required this.ops,
    required this.accountCurrency,
    required this.categoryId,
    required this.accounts,
    required this.accountsSkipped,
    required this.categoriesNew,
    required this.categoriesMatched,
  });

  /// Accounts first, then categories.
  final List<Op> ops;

  /// PocketMoney account ID → currency code, for the accounts mapped.
  final Map<String, String> accountCurrency;

  /// PocketMoney category ID → the CoinBree category ID to use.
  final Map<String, String> categoryId;
  final int accounts;
  final int accountsSkipped;
  final int categoriesNew;
  final int categoriesMatched;
}

String _cut(String s) => s.length > 200 ? s.substring(0, 200) : s;

final _code = RegExp(r'^[A-Z]{3}$');

/// Accounts and categories: what transactions depend on.
MappedBasics mapBasics(
  PmdbData data, {
  required List<ExistingCategory> existing,
}) {
  final ops = <Op>[];
  final codes = {for (final c in data.currencies) c.id: c.code?.toUpperCase()};
  final accountCurrency = <String, String>{};
  var skipped = 0;
  for (final a in data.accounts) {
    final code = codes[a.currency];
    if (code == null || !_code.hasMatch(code)) {
      skipped++;
      continue;
    }
    accountCurrency[a.id] = code;
    final name = a.name == null || a.name!.isEmpty ? 'Account' : a.name!;
    ops.add(
      Op(
        table: 'account',
        id: a.id,
        hlc: hlcFromPmDate(a.lastModificationDate),
        by: importAuthor,
        row: {
          'name': _cut(name),
          'type': accountTypeFromPm(a.type),
          'currency': code,
          'opening_balance_minor': 0,
          'in_total': a.includedInTotal == 0 ? 0 : 1,
          'archived': a.hidden == 1 ? 1 : 0,
          'note': _cut(a.number ?? ''),
          'sort': a.index ?? 0,
        },
      ),
    );
  }

  final byId = {for (final c in data.categories) c.id: c};
  String fullName(PmCategory c) {
    final names = [c.name ?? ''];
    var parent = byId[c.parent];
    // At most 10 levels, so a parent loop cannot hang.
    for (var i = 0; parent != null && i < 9; i++) {
      names.insert(0, parent.name ?? '');
      parent = byId[parent.parent];
    }
    final n = _cut(names.join(': '));
    return n.isEmpty ? 'Unnamed' : n;
  }

  final existingIds = {for (final e in existing) e.id};
  final live = existing.where((e) => !e.deleted).toList()
    ..sort((a, b) {
      final s = a.sort.compareTo(b.sort);
      return s != 0 ? s : a.id.compareTo(b.id);
    });
  final categoryId = <String, String>{};
  var created = 0, matched = 0;
  for (final c in data.categories) {
    final name = fullName(c);
    if (existingIds.contains(c.id)) {
      categoryId[c.id] = c.id;
      matched++;
      continue;
    }
    final lower = name.toLowerCase();
    final same = live.where((e) => e.name.toLowerCase() == lower).firstOrNull;
    if (same != null) {
      categoryId[c.id] = same.id;
      matched++;
      continue;
    }
    categoryId[c.id] = c.id;
    created++;
    ops.add(
      Op(
        table: 'category',
        id: c.id,
        hlc: hlcFromPmDate(c.lastModificationDate),
        by: importAuthor,
        row: {
          'name': name,
          'colour': colourFromPm(c.color),
          'archived': 0,
          'sort': c.index ?? 0,
        },
      ),
    );
  }
  return MappedBasics(
    ops: ops,
    accountCurrency: accountCurrency,
    categoryId: categoryId,
    accounts: accountCurrency.length,
    accountsSkipped: skipped,
    categoriesNew: created,
    categoriesMatched: matched,
  );
}

/// One CoinBree transaction to be: a whole PocketMoney transaction, or one
/// split of it.
final class Piece {
  const Piece({
    required this.id,
    required this.transactionId,
    required this.splitId,
    required this.linkedSplitId,
    required this.accountId,
    required this.signedMinor,
    required this.name,
    required this.date,
    required this.categoryId,
    required this.createdAt,
    required this.hlc,
  });

  final String id;
  final String transactionId;
  final String? splitId;
  final String? linkedSplitId;
  final String accountId;
  final int signedMinor;
  final String name;
  final String date;

  /// Already the CoinBree category ID, or null.
  final String? categoryId;
  final int createdAt;
  final int hlc;
}

final class MappedPieces {
  const MappedPieces({
    required this.pieces,
    required this.skippedOrphanSplits,
    required this.skippedNoAccount,
    required this.skippedBadAmount,
    required this.skippedBadDate,
    required this.skippedNoSplit,
    required this.rounded,
    required this.multiSplit,
  });

  final List<Piece> pieces;
  final int skippedOrphanSplits;
  final int skippedNoAccount;
  final int skippedBadAmount;
  final int skippedBadDate;
  final int skippedNoSplit;
  final int rounded;

  /// Transactions that gave more than one piece.
  final int multiSplit;
}

final _ymd = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// UTC midnight of a real YYYY-MM-DD date in milliseconds, or null.
int? _midnight(String? date) {
  final m = date == null ? null : _ymd.firstMatch(date);
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final t = DateTime.utc(y, mo, d);
  return t.year == y && t.month == mo && t.day == d
      ? t.millisecondsSinceEpoch
      : null;
}

int _byIndexThenSqlId(int? ia, int? sa, int? ib, int? sb) {
  final i = (ia ?? 0).compareTo(ib ?? 0);
  return i != 0 ? i : (sa ?? 0).compareTo(sb ?? 0);
}

/// Every transaction and split as pieces, in order of date, index, sqlID.
/// Anything that cannot be understood is skipped and counted.
MappedPieces mapPieces(PmdbData data, MappedBasics basics) {
  final txnIds = {for (final t in data.transactions) t.id};
  final splitsOf = <String, List<PmSplit>>{};
  var orphans = 0;
  for (final s in data.splits) {
    if (s.transaction == null || !txnIds.contains(s.transaction)) {
      orphans++;
    } else {
      (splitsOf[s.transaction!] ??= []).add(s);
    }
  }
  for (final list in splitsOf.values) {
    list.sort((a, b) => _byIndexThenSqlId(a.index, a.sqlId, b.index, b.sqlId));
  }
  final txns = [...data.transactions]
    ..sort((a, b) {
      final d = (a.date ?? '').compareTo(b.date ?? '');
      return d != 0 ? d : _byIndexThenSqlId(a.index, a.sqlId, b.index, b.sqlId);
    });

  final pieces = <Piece>[];
  var noAccount = 0, badAmount = 0, badDate = 0, noSplit = 0;
  var rounded = 0, multi = 0;
  for (final t in txns) {
    final currency = basics.accountCurrency[t.account];
    if (currency == null) {
      noAccount++;
      continue;
    }
    final midnight = _midnight(t.date);
    if (midnight == null) {
      badDate++;
      continue;
    }
    final splits = splitsOf[t.id] ?? const <PmSplit>[];
    final useSum = t.useSumOfSplits != 0;
    if (useSum && splits.isEmpty) {
      noSplit++;
      continue;
    }
    final index = (t.index ?? 0).clamp(0, 86399);
    final createdAt = midnight + index * 1000 + (t.sqlId ?? 0) % 1000;
    final decimals = decimalsFor(currency);
    final name = _cut(t.name ?? '');
    final txnHlc = hlcFromPmDate(t.lastModificationDate);
    // (split, amount text) per piece; the first piece takes the
    // transaction's ID.
    final parts = useSum
        ? [for (final s in splits) (s, s.amount)]
        : [(splits.firstOrNull, t.amount)];
    var made = 0;
    for (final (i, (s, amountText)) in parts.indexed) {
      final amount = amountText == null
          ? null
          : parseSignedDecimal(amountText, decimals);
      if (amount == null) {
        badAmount++;
        continue;
      }
      if (amount.rounded) rounded++;
      final splitHlc = hlcFromPmDate(s?.lastModificationDate);
      made++;
      pieces.add(
        Piece(
          id: i == 0 ? t.id : s!.id,
          transactionId: t.id,
          splitId: s?.id,
          linkedSplitId: s?.linkedSplit,
          accountId: t.account!,
          signedMinor: amount.minor,
          name: name,
          date: t.date!,
          categoryId: basics.categoryId[s?.category],
          createdAt: createdAt,
          hlc: splitHlc > txnHlc ? splitHlc : txnHlc,
        ),
      );
    }
    if (made > 1) multi++;
  }
  return MappedPieces(
    pieces: pieces,
    skippedOrphanSplits: orphans,
    skippedNoAccount: noAccount,
    skippedBadAmount: badAmount,
    skippedBadDate: badDate,
    skippedNoSplit: noSplit,
    rounded: rounded,
    multiSplit: multi,
  );
}

/// An ordinary transaction: expense at zero or below, otherwise income.
Op pieceToOp(Piece p) => Op(
  table: 'txn',
  id: p.id,
  hlc: p.hlc,
  by: importAuthor,
  row: {
    'kind': p.signedMinor <= 0 ? 'expense' : 'income',
    'amount_minor': p.signedMinor.abs(),
    'name': p.name,
    'account_id': p.accountId,
    'to_account_id': null,
    'to_amount_minor': null,
    'category_id': p.categoryId,
    'date': p.date,
    'created_at': p.createdAt,
  },
);

final class MappedTxns {
  const MappedTxns({
    required this.ops,
    required this.expenses,
    required this.incomes,
    required this.transfers,
    required this.brokenTransfers,
  });

  final List<Op> ops;
  final int expenses;
  final int incomes;
  final int transfers;

  /// Pieces that had a link but were imported as ordinary transactions.
  final int brokenTransfers;
}

/// Pairs linked pieces into transfers; every other piece stays ordinary.
/// A broken pair never loses a side.
MappedTxns mapTransfers(List<Piece> pieces) {
  final bySplit = <String, int>{};
  for (final (i, p) in pieces.indexed) {
    if (p.splitId != null) bySplit.putIfAbsent(p.splitId!, () => i);
  }
  // partner[i] = j when pieces i and j form a transfer.
  final partner = <int, int>{};
  for (final (i, p) in pieces.indexed) {
    if (partner.containsKey(i) || p.linkedSplitId == null) continue;
    final j = bySplit[p.linkedSplitId];
    if (j == null || j == i || partner.containsKey(j)) continue;
    final q = pieces[j];
    final mutual = q.linkedSplitId != null && q.linkedSplitId == p.splitId;
    final opposite =
        (p.signedMinor < 0 && q.signedMinor > 0) ||
        (p.signedMinor > 0 && q.signedMinor < 0);
    if (mutual && opposite && p.accountId != q.accountId) {
      partner[i] = j;
      partner[j] = i;
    }
  }
  final ops = <Op>[];
  var expenses = 0, incomes = 0, transfers = 0, broken = 0;
  for (final (i, p) in pieces.indexed) {
    final j = partner[i];
    if (j != null) {
      if (p.signedMinor > 0) continue; // emitted at the negative side
      final q = pieces[j];
      transfers++;
      ops.add(
        Op(
          table: 'txn',
          id: p.id,
          hlc: q.hlc > p.hlc ? q.hlc : p.hlc,
          by: importAuthor,
          row: {
            'kind': 'transfer',
            'amount_minor': -p.signedMinor,
            'name': p.name.isEmpty ? q.name : p.name,
            'account_id': p.accountId,
            'to_account_id': q.accountId,
            'to_amount_minor': q.signedMinor,
            'category_id': null,
            'date': p.date,
            'created_at': p.createdAt,
          },
        ),
      );
      continue;
    }
    if (p.linkedSplitId != null) broken++;
    final o = pieceToOp(p);
    o.row['kind'] == 'income' ? incomes++ : expenses++;
    ops.add(o);
  }
  return MappedTxns(
    ops: ops,
    expenses: expenses,
    incomes: incomes,
    transfers: transfers,
    brokenTransfers: broken,
  );
}

final class MappedCurrencies {
  const MappedCurrencies(this.ops, {this.withRate = 0, this.ratesSkipped = 0});
  final List<Op> ops;

  /// Currencies imported with a rate (the main one not counted).
  final int withRate;

  /// Rates that could not be read, imported as empty.
  final int ratesSkipped;
}

final _one = RegExp(r'^1(\.0*)?$');

/// One currency row per PocketMoney currency an imported account uses, with
/// its rate as typed (the same direction as CoinBree's). The first with the
/// rate 1, in file order, becomes the main currency.
MappedCurrencies mapCurrencies(PmdbData data, Set<String> usedCodes) {
  final ops = <Op>[];
  final seen = <String>{};
  var withRate = 0, skipped = 0, mainTaken = false;
  for (final c in data.currencies) {
    final code = c.code?.toUpperCase();
    if (code == null ||
        !_code.hasMatch(code) ||
        !usedCodes.contains(code) ||
        !seen.add(code)) {
      continue;
    }
    final text = c.changeRate?.trim() ?? '';
    final isMain = !mainTaken && _one.hasMatch(text);
    mainTaken |= isMain;
    final rate = isMain ? null : parseRate(text);
    if (!isMain && rate == null) skipped++;
    if (rate != null) withRate++;
    ops.add(
      Op(
        table: 'currency',
        id: code,
        hlc: hlcFromPmDate(c.lastModificationDate),
        by: importAuthor,
        row: {'rate': rate?.text ?? '', 'main': isMain ? 1 : 0},
      ),
    );
  }
  return MappedCurrencies(ops, withRate: withRate, ratesSkipped: skipped);
}
