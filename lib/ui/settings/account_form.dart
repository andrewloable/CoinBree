import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../data/balance_correction.dart';
import '../../data/money.dart';
import '../app_scope.dart';
import '../entry/pickers.dart' show todayIso;
import '../first_run/first_run_screen.dart' show typeLabel;

final _code = RegExp(r'^[A-Z]{3}$');

/// Adds an account, or edits [account]. The rules are AccountRepository's;
/// the form only keeps the user from saving what it would refuse.
class AccountForm extends StatefulWidget {
  const AccountForm({super.key, this.account});

  final AccountView? account;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final _a = widget.account;
  late final _name = TextEditingController(text: _a?.name ?? '');
  late final _currency = TextEditingController(text: _a?.currency ?? '');
  late final _opening = TextEditingController(
    text: _a == null ? '0' : formatPlain(_a.openingBalanceMinor, _a.currency),
  );
  late final _note = TextEditingController(text: _a?.note ?? '');
  late var _type = _a?.type ?? AccountType.cash;
  late var _inTotal = _a?.inTotal ?? true;
  var _used = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = _a;
    if (a != null) {
      AppScope.of(context).accounts.hasTransactions(a.id).then((u) {
        if (mounted) setState(() => _used = u);
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _currency, _opening, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Minor units of the opening balance; a leading - makes it negative.
  int? get _openingMinor {
    final t = _opening.text.trim();
    final negative = t.startsWith('-');
    final v = parseAmount(
      negative ? t.substring(1) : t,
      decimalsFor(_currency.text),
    );
    return v == null ? null : (negative ? -v : v);
  }

  bool get _ok =>
      _name.text.trim().isNotEmpty &&
      _code.hasMatch(_currency.text) &&
      _openingMinor != null;

  Future<void> _save() async {
    final repo = AppScope.of(context).accounts;
    final a = _a;
    if (a == null) {
      await repo.create(
        name: _name.text,
        type: _type,
        currency: _currency.text,
        openingBalanceMinor: _openingMinor!,
        inTotal: _inTotal,
        note: _note.text,
      );
    } else {
      await repo.update(
        a.id,
        name: _name.text,
        type: _type,
        currency: _used ? null : _currency.text,
        openingBalanceMinor: _openingMinor,
        inTotal: _inTotal,
        note: _note.text,
      );
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _archive() async {
    await AppScope.of(context).accounts.setArchived(_a!.id, !_a.archived);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this account?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await AppScope.of(context).accounts.delete(_a!.id);
    if (mounted) Navigator.pop(context);
  }

  /// The user enters what the account really holds; one transaction for the
  /// difference makes the recorded balance agree.
  Future<void> _correct(AccountView a) async {
    final s = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final recorded = (await s.accounts.byId(a.id))?.balanceMinor ?? 0;
    if (!mounted) return;
    final actual = await showDialog<int>(
      context: context,
      builder: (_) => _CorrectDialog(currency: a.currency, recorded: recorded),
    );
    if (actual == null) return;
    final id = await BalanceCorrection(
      s.accounts,
      s.txns,
      today: todayIso,
    ).correct(a.id, actual);
    messenger.showSnackBar(
      id == null
          ? const SnackBar(content: Text('The balance was already right.'))
          : SnackBar(
              content: Text(
                'Added a balance adjustment of '
                '${formatAmount(actual - recorded, a.currency)}.',
              ),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => s.txns.delete(id),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    void changed(String _) => setState(() {});
    return Scaffold(
      appBar: AppBar(title: Text(a == null ? 'Add account' : 'Edit account')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: changed,
          ),
          DropdownButton<AccountType>(
            value: _type,
            isExpanded: true,
            items: [
              for (final t in AccountType.values)
                DropdownMenuItem(value: t, child: Text(typeLabel(t))),
            ],
            onChanged: (t) => setState(() => _type = t!),
          ),
          TextField(
            controller: _currency,
            readOnly: _used,
            maxLength: 3,
            decoration: InputDecoration(
              labelText: 'Currency',
              helperText: _used
                  ? 'The currency cannot change once the account has '
                        'transactions.'
                  : null,
            ),
            inputFormatters: [_UpperCase()],
            onChanged: changed,
          ),
          TextField(
            controller: _opening,
            decoration: const InputDecoration(labelText: 'Opening balance'),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: changed,
          ),
          SwitchListTile(
            title: const Text('Include in total'),
            value: _inTotal,
            onChanged: (v) => setState(() => _inTotal = v),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _ok ? _save : null,
            child: const Text('Save'),
          ),
          if (a != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => _correct(a),
              child: const Text('Correct the balance'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _archive,
              child: Text(a.archived ? 'Unarchive' : 'Archive'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _used ? null : _delete,
              child: const Text('Delete'),
            ),
            if (_used)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'This account has transactions. Archive it instead.',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue _, TextEditingValue v) =>
      v.copyWith(text: v.text.toUpperCase());
}

/// Minor units for text with an optional leading minus, or null.
int? _signedMinor(String text, String currency) {
  final t = text.trim();
  final negative = t.startsWith('-');
  final v = parseAmount(negative ? t.substring(1) : t, decimalsFor(currency));
  return v == null ? null : (negative ? -v : v);
}

class _CorrectDialog extends StatefulWidget {
  const _CorrectDialog({required this.currency, required this.recorded});

  final String currency;
  final int recorded;

  @override
  State<_CorrectDialog> createState() => _CorrectDialogState();
}

class _CorrectDialogState extends State<_CorrectDialog> {
  final _actual = TextEditingController();

  @override
  void dispose() {
    _actual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _signedMinor(_actual.text, widget.currency);
    return AlertDialog(
      title: const Text('Correct the balance'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Recorded: ${formatAmount(widget.recorded, widget.currency)}'),
          TextField(
            controller: _actual,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Actual balance'),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: value == null ? null : () => Navigator.pop(context, value),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
