import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../app_scope.dart';
import '../first_run/first_run_screen.dart' show typeLabel;
import 'account_form.dart';
import '../widgets/account_type_icon.dart';
import '../widgets/money_text.dart';

/// Every account; archived ones under their own heading.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  static void _open(BuildContext context, [AccountView? account]) =>
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => AccountForm(account: account)),
      );

  Widget _row(BuildContext context, AccountView a) {
    final faint = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      leading: CircleAvatar(child: Icon(accountTypeIcon(a.type))),
      title: Text(
        a.name,
        style: a.shownArchived ? TextStyle(color: faint) : null,
      ),
      subtitle: Text(
        a.shownArchived
            ? '${typeLabel(a.type)} · ${a.currency} · Archived'
            : '${typeLabel(a.type)} · ${a.currency}',
      ),
      trailing: MoneyText(
        a.balanceMinor,
        a.currency,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      onTap: () => _open(context, a),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Accounts')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _open(context),
      icon: const Icon(Icons.add),
      label: const Text('Add account'),
    ),
    body: StreamBuilder(
      stream: AppScope.of(context).accounts.watchAll(),
      builder: (context, snap) {
        final all = snap.data ?? const <AccountView>[];
        final archived = all.where((a) => a.shownArchived).toList();
        return ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            for (final a in all.where((a) => !a.shownArchived))
              _row(context, a),
            if (archived.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Text(
                  'Archived',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              for (final a in archived) _row(context, a),
            ],
          ],
        );
      },
    ),
  );
}
