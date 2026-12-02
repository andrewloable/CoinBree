import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/day_totals.dart';
import '../../data/txn_queries.dart';
import '../app_scope.dart';
import '../entry/entry_sheet.dart';
import '../entry/pickers.dart';
import '../widgets/money_text.dart';
import '../widgets/txn_tile.dart';

const pageSize = 50;

/// Every transaction, grouped by day and loaded a page at a time.
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({
    super.key,
    this.filter = const TxnFilter(),
    this.categoryName,
  });

  /// Where the screen starts, for a view opened from Insights.
  final TxnFilter filter;

  /// The label of the filter's category chip.
  final String? categoryName;

  @override
  State<TransactionsScreen> createState() => TransactionsScreenState();
}

class TransactionsScreenState extends State<TransactionsScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  var _filter = const TxnFilter();
  var _limit = pageSize;
  var _loadingMore = false;
  Stream<List<TxnItem>>? _stream;

  // Labels of the set filters, shown on their chips.
  String? _accountName;
  String? _categoryName;

  /// The current page limit, for tests.
  @visibleForTesting
  int get limit => _limit;

  @override
  void initState() {
    super.initState();
    _filter = widget.filter;
    _search.text = widget.filter.search;
    _categoryName = widget.categoryName;
    _scroll.addListener(_maybeLoadMore);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream ??= _watch();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Stream<List<TxnItem>> _watch() =>
      AppScope.of(context).queries.watchPage(_filter, limit: _limit);

  void _setFilter(TxnFilter f) => setState(() {
    _filter = f;
    _limit = pageSize;
    _stream = _watch();
  });

  Future<void> _maybeLoadMore() async {
    if (_loadingMore || _scroll.position.extentAfter > 600) return;
    _loadingMore = true;
    final total = await AppScope.of(context).queries.count(_filter);
    if (mounted && total > _limit) {
      setState(() {
        _limit += pageSize;
        _stream = _watch();
      });
    }
    _loadingMore = false;
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _setFilter(_with(search: text.trim()));
    });
  }

  TxnFilter _with({
    String? search,
    String? Function()? accountId,
    String? Function()? categoryId,
    bool? noCategory,
    (String?, String?)? dates,
  }) => TxnFilter(
    search: search ?? _filter.search,
    accountId: accountId != null ? accountId() : _filter.accountId,
    categoryId: categoryId != null ? categoryId() : _filter.categoryId,
    noCategory: noCategory ?? _filter.noCategory,
    fromDate: dates != null ? dates.$1 : _filter.fromDate,
    toDate: dates != null ? dates.$2 : _filter.toDate,
  );

  Future<void> _pickAccount() async {
    final s = AppScope.of(context);
    final accounts = await s.accounts.watchAll().first;
    if (!mounted) return;
    final id = await pickAccount(context, accounts, _filter.accountId);
    if (id == null) return;
    _accountName = accounts.firstWhere((a) => a.id == id).name;
    _setFilter(_with(accountId: () => id));
  }

  Future<void> _pickCategory() async {
    final s = AppScope.of(context);
    final categories = await s.categories.watchAll().first;
    if (!mounted) return;
    final c = await pickCategory(context, categories, _filter.categoryId);
    if (c == null) return;
    if (c.id == null) {
      _categoryName = 'No category';
      _setFilter(_with(categoryId: () => null, noCategory: true));
    } else {
      _categoryName = categories.firstWhere((x) => x.id == c.id).name;
      _setFilter(_with(categoryId: () => c.id, noCategory: false));
    }
  }

  Future<void> _pickDates() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
    );
    if (r == null) return;
    _setFilter(_with(dates: (isoDate(r.start), isoDate(r.end))));
  }

  String _datesLabel() {
    final f = DateFormat.yMMMd();
    return '${f.format(DateTime.parse(_filter.fromDate!))} – '
        '${f.format(DateTime.parse(_filter.toDate!))}';
  }

  Widget _chip({
    required String label,
    required IconData icon,
    required String? value,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) => value == null
      ? ActionChip(avatar: Icon(icon), label: Text(label), onPressed: onPick)
      : InputChip(
          avatar: Icon(icon),
          label: Text(value),
          onPressed: onPick,
          onDeleted: onClear,
        );

  void _clearAll() {
    _debounce?.cancel();
    _search.clear();
    _setFilter(const TxnFilter());
  }

  /// A centred message with an icon and a way on.
  Widget _empty(IconData icon, String text, Widget action) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(text, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          action,
        ],
      ),
    ),
  );

  String _dayLabel(String date) {
    final today = todayIso();
    final now = DateTime.parse(today);
    final yesterday = isoDate(DateTime(now.year, now.month, now.day - 1));
    if (date == today) return 'Today';
    if (date == yesterday) return 'Yesterday';
    return DateFormat.yMMMEd().format(DateTime.parse(date));
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filter != const TxnFilter();
    return Scaffold(
      appBar: AppBar(title: const Text('Transactions')),
      // The search and filters sit in the body, not in the bar, so they
      // grow with the text size instead of squeezing the bar.
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: 'Search by name',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: _onSearch,
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        // First, so it is in view however wide the others are.
                        if (filtered)
                          ActionChip(
                            avatar: const Icon(Icons.close),
                            label: const Text('Clear'),
                            onPressed: _clearAll,
                          ),
                        _chip(
                          label: 'Account',
                          icon: Icons.account_balance_wallet_outlined,
                          value: _filter.accountId == null
                              ? null
                              : _accountName,
                          onPick: _pickAccount,
                          onClear: () =>
                              _setFilter(_with(accountId: () => null)),
                        ),
                        _chip(
                          label: 'Category',
                          icon: Icons.sell_outlined,
                          value:
                              _filter.noCategory || _filter.categoryId != null
                              ? _categoryName
                              : null,
                          onPick: _pickCategory,
                          onClear: () => _setFilter(
                            _with(categoryId: () => null, noCategory: false),
                          ),
                        ),
                        _chip(
                          label: 'Dates',
                          icon: Icons.date_range_outlined,
                          value: _filter.fromDate == null
                              ? null
                              : _datesLabel(),
                          onPick: _pickDates,
                          onClear: () => _setFilter(_with(dates: (null, null))),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder(
              stream: _stream,
              builder: (context, snap) {
                final items = snap.data;
                if (items == null) return const SizedBox.shrink();
                if (items.isEmpty) {
                  return filtered
                      ? _empty(
                          Icons.search_off,
                          'Nothing matches',
                          TextButton(
                            onPressed: _clearAll,
                            child: const Text('Clear filters'),
                          ),
                        )
                      : _empty(
                          Icons.receipt_long_outlined,
                          'No transactions yet',
                          FilledButton.tonal(
                            onPressed: () => showEntrySheet(context),
                            child: const Text('Add a transaction'),
                          ),
                        );
                }
                // A day cut off by the page end would show part of its
                // total, so the last day's total waits for the next page.
                final totals = dayTotals(
                  items,
                  lastDayMayBeCut: items.length >= _limit,
                );
                final rows = <Object>[];
                String? day;
                for (final i in items) {
                  if (i.row.date != day) {
                    day = i.row.date;
                    rows.add(day);
                  }
                  rows.add(i);
                }
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: rows.length,
                  itemBuilder: (context, n) => switch (rows[n]) {
                    final String d => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Row(
                        children: [
                          Expanded(
                            // As wide as the words: the + button floats
                            // over the row's empty end.
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                _dayLabel(d),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                          ),
                          if (totals[d] case final dayTotal?)
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final t in dayTotal)
                                  MoneyText(
                                    t.netMinor.abs(),
                                    t.currency,
                                    tone: switch (t.netMinor) {
                                      < 0 => MoneyTone.spending,
                                      > 0 => MoneyTone.income,
                                      _ => MoneyTone.plain,
                                    },
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    final TxnItem i => TxnTile(
                      i,
                      onTap: () => showEntrySheet(context, editing: i.row),
                    ),
                    _ => const SizedBox.shrink(),
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
