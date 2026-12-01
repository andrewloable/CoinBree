import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../data/currency_repository.dart';
import '../../data/money.dart';
import '../../data/txn_queries.dart';
import '../app_scope.dart';
import '../entry/entry_sheet.dart';
import '../entry/pickers.dart';
import '../first_run/first_run_screen.dart' show typeLabel;
import '../settings/currencies_screen.dart';
import '../sync/sync_status_line.dart';
import 'backup_reminder_line.dart';
import '../widgets/txn_tile.dart';

/// Where do I stand: totals per currency, accounts, this month, latest.
/// Every figure comes from a query; Home calculates nothing.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  static Widget _account(AccountView a) => ListTile(
    title: Text(a.name),
    subtitle: Text(
      a.inTotal ? typeLabel(a.type) : '${typeLabel(a.type)} · Not in total',
    ),
    trailing: Text(formatAmount(a.balanceMinor, a.currency)),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final month = todayIso().substring(0, 7);
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          SyncStatusLine(status: s.engine.status),
          const BackupReminderLine(),
          _heading(context, 'Total'),
          // One total in the main currency; a currency with no rate is
          // listed under it with its own amount, never counted at 1.
          StreamBuilder<CombinedTotal?>(
            stream: s.currencies.watchCombinedTotal(),
            builder: (context, snap) {
              final t = snap.data;
              if (t == null) {
                return const ListTile(title: Text('No accounts in the total'));
              }
              return Column(
                children: [
                  ListTile(
                    title: Text(
                      formatAmount(t.totalMinor, t.mainCurrency),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  for (final w in t.withoutRate)
                    ListTile(
                      title: Text(formatAmount(w.totalMinor, w.currency)),
                      subtitle: const Text('no rate'),
                    ),
                  if (t.withoutRate.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const CurrenciesScreen(),
                            ),
                          ),
                          child: const Text('Add rates'),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          _heading(context, 'This month'),
          StreamBuilder(
            stream: s.queries.watchMonth(month),
            builder: (context, snap) {
              final m = snap.data ?? const <MonthSummary>[];
              if (m.isEmpty) {
                return const ListTile(
                  title: Text('Nothing recorded this month'),
                );
              }
              return Column(
                children: [
                  for (final x in m)
                    ListTile(
                      title: Text(
                        'Income ${formatAmount(x.incomeMinor, x.currency)}',
                      ),
                      subtitle: Text(
                        'Spending ${formatAmount(x.spendingMinor, x.currency)}',
                      ),
                    ),
                ],
              );
            },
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
                  for (final a in shown) _account(a),
                  if (more.isNotEmpty)
                    ExpansionTile(
                      title: const Text('More accounts'),
                      children: [for (final a in more) _account(a)],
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
                return const ListTile(
                  title: Text('No transactions yet. Tap + to add one.'),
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
