import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/chart_math.dart';
import '../../data/money.dart';
import '../../data/reports.dart';
import '../../data/txn_queries.dart';
import '../app_scope.dart';
import '../entry/entry_sheet.dart';
import '../entry/pickers.dart' show todayIso;
import '../settings/categories_screen.dart' show colourOf;
import '../transactions/transactions_screen.dart';
import 'bar_chart.dart';
import 'donut_chart.dart';
import '../widgets/money_text.dart';

const periodLabels = {
  ReportPeriod.thisMonth: 'This month',
  ReportPeriod.lastMonth: 'Last month',
  ReportPeriod.last3Months: 'Last 3 months',
  ReportPeriod.thisYear: 'This year',
  ReportPeriod.last12Months: 'Last 12 months',
};

enum _View { category, name, months }

/// A whole-number percent of [part] in [whole], rounded half up, from
/// integers only.
int percentOf(int part, int whole) =>
    whole == 0 ? 0 : (part * 200 + whole) ~/ (whole * 2);

/// Everything one view shows.
typedef _Data = ({
  List<String> currencies,
  String? currency,
  bool anyTransaction,
  List<CategorySlice> slices,
  List<NameTotal> names,
  List<MonthBar> bars,
});

/// Three fixed views, one currency at a time: spending by category, by
/// name, and income against spending over the last 12 months.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen>
    with SingleTickerProviderStateMixin {
  var _view = _View.category;
  late final TabController _tabs =
      TabController(length: _View.values.length, vsync: this)..addListener(() {
        final v = _View.values[_tabs.index];
        if (v != _view) _change(() => _view = v);
      });

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  var _period = ReportPeriod.thisMonth;
  String? _currency;
  Stream<_Data>? _stream;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream ??= _watch();
  }

  Stream<_Data> _watch() {
    final s = AppScope.of(context);
    final reports = s.reports;
    return reports.watch(() async {
      final currencies = await reports.currencies();
      final main = await s.currencies.mainCurrency();
      final c = currencies.contains(_currency)
          ? _currency
          : currencies.contains(main)
          ? main
          : currencies.firstOrNull;
      final today = todayIso();
      final any = await s.queries.count(const TxnFilter()) > 0;
      return (
        currencies: currencies,
        currency: c,
        anyTransaction: any,
        slices: c == null || _view != _View.category
            ? const <CategorySlice>[]
            : await reports.spendingByCategory(c, _period, today),
        names: c == null || _view != _View.name
            ? const <NameTotal>[]
            : await reports.spendingByName(c, _period, today),
        bars: c == null || _view != _View.months
            ? const <MonthBar>[]
            : await reports.incomeAgainstSpending(c, today),
      );
    });
  }

  void _change(VoidCallback f) => setState(() {
    f();
    _stream = _watch();
  });

  void _open(TxnFilter filter, {String? categoryName}) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          TransactionsScreen(filter: filter, categoryName: categoryName),
    ),
  );

  ({String from, String to}) get _range => periodRange(_period, todayIso());

  Widget _chips<T>(Map<T, String> options, T selected, ValueChanged<T> pick) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        // One row that scrolls sideways, so the chart starts high up.
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in options.entries)
                ChoiceChip(
                  label: Text(value),
                  selected: key == selected,
                  onSelected: (_) => pick(key),
                ),
            ],
          ),
        ),
      );

  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(text, textAlign: TextAlign.center),
  );

  List<Widget> _byCategory(String currency, List<CategorySlice> slices) {
    if (slices.isEmpty) return [_empty('Nothing spent in this period.')];
    final total = slices.fold(0, (s, x) => s + x.totalMinor);
    final money = [
      for (final x in slices) formatAmount(x.totalMinor, currency),
    ];
    return [
      Padding(
        padding: const EdgeInsets.all(24),
        // Centred: the list gives its rows the full width, which would
        // override the cap and fill a tablet.
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: DonutChart(
              values: [for (final x in slices) x.totalMinor],
              colours: [for (final x in slices) colourOf(x.colour)],
              centre: formatAmount(total, currency),
              label:
                  'Spending by category: '
                  '${[for (var i = 0; i < slices.length; i++) '${slices[i].name} ${money[i]}'].join(', ')}',
            ),
          ),
        ),
      ),
      ListTile(
        title: const Text('Total'),
        trailing: MoneyText(total, currency),
      ),
      for (var i = 0; i < slices.length; i++)
        ListTile(
          // The slice's own colour in the donut above.
          leading: CircleAvatar(
            radius: 6,
            backgroundColor: colourOf(slices[i].colour),
          ),
          title: Text(slices[i].name),
          subtitle: Text('${percentOf(slices[i].totalMinor, total)}%'),
          trailing: MoneyText(slices[i].totalMinor, currency),
          onTap: () => _open(
            TxnFilter(
              categoryId: slices[i].categoryId,
              noCategory: slices[i].categoryId == null,
              fromDate: _range.from,
              toDate: _range.to,
            ),
            categoryName: slices[i].name,
          ),
        ),
    ];
  }

  List<Widget> _byName(String currency, List<NameTotal> names) {
    if (names.isEmpty) return [_empty('Nothing spent in this period.')];
    return [
      for (final (i, n) in names.indexed)
        ListTile(
          title: Text(n.name),
          subtitle: Text(
            n.count == 1 ? '1 transaction' : '${n.count} transactions',
          ),
          trailing: MoneyText(n.totalMinor, currency),
          // The last row of more than 20 is the rest, not a name.
          onTap: i == 20 || n.name == 'No name'
              ? null
              : () => _open(
                  TxnFilter(
                    search: n.name,
                    fromDate: _range.from,
                    toDate: _range.to,
                  ),
                ),
        ),
    ];
  }

  List<Widget> _months(String currency, List<MonthBar> all) {
    // Months before any income or spending would only squeeze the bars.
    final bars = all.sublist(
      firstMonthToShow(
        [for (final b in all) b.incomeMinor],
        [for (final b in all) b.spendingMinor],
      ),
    );
    String month(String ym, String pattern) =>
        DateFormat(pattern).format(DateTime.parse('$ym-01'));
    String m(int v) => formatAmount(v, currency);
    // The calendar year so far: every month of it is among the last 12.
    final year = todayIso().substring(0, 4);
    final y = yearTotals(all, year);
    final theme = Theme.of(context);
    Widget figure(String label, int minor, MoneyTone tone) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        MoneyText(
          minor,
          currency,
          tone: tone,
          style: theme.textTheme.titleLarge,
        ),
      ],
    );
    return [
      Card.filled(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$year so far', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 32,
                runSpacing: 8,
                children: [
                  figure('Money in', y.income, MoneyTone.income),
                  figure('Money out', y.spending, MoneyTone.spending),
                ],
              ),
              const SizedBox(height: 8),
              leftOrOver(
                context,
                y.income - y.spending,
                currency,
                left: 'Saved',
                over: 'Overspent',
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: BarChart(
          income: [for (final b in bars) b.incomeMinor],
          spending: [for (final b in bars) b.spendingMinor],
          months: [for (final b in bars) month(b.yearMonth, 'MMM')],
          topLabel: m,
          label:
              'Income and spending by month: '
              '${[for (final b in bars) '${month(b.yearMonth, 'MMM y')} income ${m(b.incomeMinor)}, spending ${m(b.spendingMinor)}'].join('; ')}',
        ),
      ),
      for (final b in bars.reversed)
        ListTile(
          title: Text(month(b.yearMonth, 'MMMM y')),
          subtitle: moneyInOut(
            currency,
            income: b.incomeMinor,
            spending: b.spendingMinor,
          ),
        ),
    ];
  }

  /// No transaction at all: nothing to switch between or filter.
  Widget _nothingYet() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.insights_outlined,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(
            'No transactions yet',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          const Text(
            'Charts appear here once you record income or spending.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: () => showEntrySheet(context),
            child: const Text('Add a transaction'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<_Data>(
    stream: _stream,
    builder: (context, snap) {
      final d = snap.data;
      final c = d?.currency;
      final empty = d != null && (!d.anyTransaction || c == null);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Insights'),
          // Scrolls sideways when the labels do not fit (large text).
          bottom: d == null || empty
              ? null
              : TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: const [
                    Tab(text: 'By category'),
                    Tab(text: 'By name'),
                    Tab(text: 'Income and spending'),
                  ],
                ),
        ),
        body: d == null
            ? const SizedBox.shrink()
            : empty
            ? _nothingYet()
            : ListView(
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  if (d.currencies.length > 1)
                    _chips(
                      {for (final x in d.currencies) x: x},
                      c,
                      (x) => _change(() => _currency = x),
                    ),
                  if (_view != _View.months)
                    _chips(
                      periodLabels,
                      _period,
                      (p) => _change(() => _period = p),
                    ),
                  ...switch (_view) {
                    _View.category => _byCategory(c!, d.slices),
                    _View.name => _byName(c!, d.names),
                    _View.months => _months(c!, d.bars),
                  },
                ],
              ),
      );
    },
  );
}
