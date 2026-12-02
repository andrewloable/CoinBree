import 'txn_queries.dart';

/// For each date in [items], income minus spending per currency, the
/// currencies in alphabetical order. Transfers move money between accounts
/// and are left out; a day with only transfers has an empty list. Amounts
/// of different currencies are never added together.
///
/// With [lastDayMayBeCut] (a page of a longer list), the last item's date has
/// no entry: some of its transactions may be on the next page.
Map<String, List<({String currency, int netMinor})>> dayTotals(
  List<TxnItem> items, {
  bool lastDayMayBeCut = false,
}) {
  final byDay = <String, Map<String, int>>{};
  for (final i in items) {
    final day = byDay.putIfAbsent(i.row.date, () => {});
    final sign = switch (i.row.kind) {
      'income' => 1,
      'expense' => -1,
      _ => 0,
    };
    if (sign == 0) continue;
    day[i.currency] = (day[i.currency] ?? 0) + sign * i.row.amountMinor;
  }
  if (lastDayMayBeCut && items.isNotEmpty) byDay.remove(items.last.row.date);
  return {
    for (final MapEntry(key: date, value: nets) in byDay.entries)
      date: [
        for (final c in nets.keys.toList()..sort())
          (currency: c, netMinor: nets[c]!),
      ],
  };
}
