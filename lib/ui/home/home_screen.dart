import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../data/currency_repository.dart';
import '../../data/txn_queries.dart';
import '../app_scope.dart';
import '../entry/entry_sheet.dart';
import '../entry/pickers.dart';
import '../first_run/first_run_screen.dart' show typeLabel;
import '../settings/currencies_screen.dart';
import '../sync/sync_status_line.dart';
import '../widgets/account_type_icon.dart';
import '../widgets/money_text.dart';
import '../widgets/txn_tile.dart';
import 'backup_reminder_line.dart';

/// Where do I stand: totals per currency, accounts, this month, latest.
/// Every figure comes from a query; Home calculates nothing.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  // As wide as the words: the + button floats over the row's empty end.
  static Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  static Widget _account(BuildContext context, AccountView a) => ListTile(
    leading: CircleAvatar(child: Icon(accountTypeIcon(a.type))),
    title: Text(a.name),
    subtitle: Text(
      a.inTotal ? typeLabel(a.type) : '${typeLabel(a.type)} · Not in total',
    ),
    trailing: MoneyText(
      a.balanceMinor,
      a.currency,
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );

  /// The total in the main currency, and any currency left out of it for
  /// want of a rate (never counted at 1).
  static Widget _total(BuildContext context, CombinedTotal? t) {
    final theme = Theme.of(context);
    final faint = theme.textTheme.labelLarge!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (t == null) return const Text('No accounts in the total');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Total · ${t.mainCurrency}', style: faint),
        const SizedBox(height: 4),
        MoneyText(
          t.totalMinor,
          t.mainCurrency,
          style: theme.textTheme.displaySmall,
        ),
        if (t.withoutRate.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const Text('Not in the total, no rate:'),
              for (final w in t.withoutRate)
                MoneyText(w.totalMinor, w.currency),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const CurrenciesScreen(),
                  ),
                ),
                child: const Text('Add rates'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// Money in and out this month, per currency; side by side, one under
  /// the other when the text is large.
  static Widget _month(BuildContext context, List<MonthSummary> m) {
    final theme = Theme.of(context);
    final faint = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (m.isEmpty) return const Text('Nothing recorded this month');
    Widget figure(String label, int minor, String currency, MoneyTone tone) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: faint),
            MoneyText(
              minor,
              currency,
              tone: tone,
              style: theme.textTheme.titleLarge,
            ),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final x in m)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 32,
                  runSpacing: 8,
                  children: [
                    figure(
                      'Money in',
                      x.incomeMinor,
                      x.currency,
                      MoneyTone.income,
                    ),
                    figure(
                      'Money out',
                      x.spendingMinor,
                      x.currency,
                      MoneyTone.spending,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                leftOrOver(context, x.netMinor, x.currency),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final theme = Theme.of(context);
    final month = todayIso().substring(0, 7);
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          SyncStatusLine(status: s.engine.status),
          const BackupReminderLine(),
          Card.filled(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StreamBuilder<CombinedTotal?>(
                    stream: s.currencies.watchCombinedTotal(),
                    builder: (context, snap) => _total(context, snap.data),
                  ),
                  const Divider(height: 32),
                  Text(
                    'This month',
                    style: theme.textTheme.labelLarge!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder(
                    stream: s.queries.watchMonth(month),
                    builder: (context, snap) =>
                        _month(context, snap.data ?? const <MonthSummary>[]),
                  ),
                ],
              ),
            ),
          ),
          StreamBuilder(
            stream: s.accounts.watchAll(),
            builder: (context, snap) {
              final all = snap.data ?? const <AccountView>[];
              final shown = all.where((a) => !a.shownArchived).toList();
              final more = all.where((a) => a.shownArchived).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _heading(context, 'Accounts'),
                  for (final a in shown) _account(context, a),
                  if (more.isNotEmpty)
                    ExpansionTile(
                      title: const Text('More accounts'),
                      children: [for (final a in more) _account(context, a)],
                    ),
                ],
              );
            },
          ),
          _heading(context, 'Latest'),
          StreamBuilder(
            stream: s.queries.watchLatest(10),
            builder: (context, snap) {
              final items = snap.data ?? const <TxnItem>[];
              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 48,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No transactions yet',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        onPressed: () => showEntrySheet(context),
                        child: const Text('Add a transaction'),
                      ),
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  for (final i in items)
                    TxnTile(
                      i,
                      onTap: () => showEntrySheet(context, editing: i.row),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
