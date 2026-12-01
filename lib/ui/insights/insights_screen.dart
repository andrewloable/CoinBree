import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/money.dart';
import '../../data/reports.dart';
import '../../data/txn_queries.dart';
import '../app_scope.dart';
import '../entry/pickers.dart' show todayIso;
import '../settings/categories_screen.dart' show colourOf;
import '../transactions/transactions_screen.dart';
import 'bar_chart.dart';
import 'donut_chart.dart';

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

class _InsightsScreenState extends State<InsightsScreen> {
  var _view = _View.category;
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final MapEntry(:key, :value) in options.entries)
              ChoiceChip(
                label: Text(value),
                selected: key == selected,
                onSelected: (_) => pick(key),
              ),
          ],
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
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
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
      ListTile(
        title: const Text('Total'),
        trailing: Text(formatAmount(total, currency)),
      ),
      for (var i = 0; i < slices.length; i++)
        ListTile(
          leading: CircleAvatar(
            radius: 8,
            backgroundColor: colourOf(slices[i].colour),
          ),
          title: Text(slices[i].name),
          subtitle: Text('${percentOf(slices[i].totalMinor, total)}%'),
          trailing: Text(money[i]),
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
          trailing: Text(formatAmount(n.totalMinor, currency)),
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

  List<Widget> _months(String currency, List<MonthBar> bars) {
    String month(String ym, String pattern) =>
        DateFormat(pattern).format(DateTime.parse('$ym-01'));
    String m(int v) => formatAmount(v, currency);
    return [
      Padding(
        padding: const EdgeInsets.all(16),
        child: BarChart(
          income: [for (final b in bars) b.incomeMinor],
          spending: [for (final b in bars) b.spendingMinor],
          months: [for (final b in bars) month(b.yearMonth, 'MMMMM')],
          topLabel: m,
          label:
              'Income and spending by month: '
              '${[for (final b in bars) '${month(b.yearMonth, 'MMM y')} income ${m(b.incomeMinor)}, spending ${m(b.spendingMinor)}'].join('; ')}',
        ),
      ),
      for (final b in bars.reversed)
        ListTile(
          title: Text(month(b.yearMonth, 'MMMM y')),
          subtitle: Text(
            'Income ${m(b.incomeMinor)} · Spending ${m(b.spendingMinor)}',
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Insights')),
    body: StreamBuilder<_Data>(
      stream: _stream,
      builder: (context, snap) {
        final d = snap.data;
        if (d == null) return const SizedBox.shrink();
        final c = d.currency;
        return ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SegmentedButton<_View>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _View.category,
                    label: Text('By category'),
                  ),
                  ButtonSegment(value: _View.name, label: Text('By name')),
                  ButtonSegment(
                    value: _View.months,
                    label: Text('Income and spending'),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (v) => _change(() => _view = v.single),
              ),
            ),
            if (d.currencies.length > 1)
              _chips(
                {for (final x in d.currencies) x: x},
                c,
                (x) => _change(() => _currency = x),
              ),
            if (_view != _View.months)
              _chips(periodLabels, _period, (p) => _change(() => _period = p)),
            if (!d.anyTransaction || c == null)
              _empty('No transactions yet.')
            else
              ...switch (_view) {
                _View.category => _byCategory(c, d.slices),
                _View.name => _byName(c, d.names),
                _View.months => _months(c, d.bars),
              },
          ],
        );
      },
    ),
  );
}
