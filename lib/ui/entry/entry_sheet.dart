import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../data/app_database.dart';
import '../../data/entry_draft.dart';
import '../../data/name_suggestions.dart';
import '../../data/txn_repository.dart';
import '../app_scope.dart';
import '../shell/app_shell.dart' show railWidth;
import 'number_pad.dart';
import 'pickers.dart';

/// What the sheet did when it closed.
typedef SheetResult = ({String id, bool deleted});

/// Opens the entry sheet: a new expense, income or transfer, or with
/// [editing] the same sheet filled in. All rules live in [EntryDraft]; the
/// sheet only shows it.
Future<void> showEntrySheet(BuildContext context, {TxnRow? editing}) async {
  final s = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final accounts = await s.accounts.watchAll().first;
  final categories = await s.categories.watchAll().first;
  final draft = editing != null
      ? EntryDraft.edit(editing, accounts: accounts)
      : EntryDraft.fresh(
          today: todayIso(),
          lastAccountId: await s.settings.lastAccountId(),
          accounts: accounts,
        );
  if (!context.mounted) return;
  Widget sheet(BuildContext _) => AppScope(
    services: s,
    child: EntrySheet(draft: draft, accounts: accounts, categories: categories),
  );
  // Wide windows get a small dialog driven from the keyboard.
  final result = MediaQuery.sizeOf(context).width >= railWidth
      ? await showDialog<SheetResult>(
          context: context,
          builder: (c) => Dialog(child: SizedBox(width: 420, child: sheet(c))),
        )
      : await showModalBottomSheet<SheetResult>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: sheet,
        );
  if (result == null) return;
  final id = result.id;
  if (result.deleted) {
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Deleted'),
        duration: const Duration(seconds: 5),
        // A bar with an action stays open unless told otherwise; the Undo
        // window is five seconds.
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => s.txns.restore(id),
        ),
      ),
    );
  } else if (editing != null) {
    messenger.showSnackBar(const SnackBar(content: Text('Changes saved')));
  } else {
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Saved'),
        duration: const Duration(seconds: 5),
        // A bar with an action stays open unless told otherwise; the Undo
        // window is five seconds.
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => s.txns.delete(id),
        ),
      ),
    );
  }
}

class EntrySheet extends StatefulWidget {
  const EntrySheet({
    super.key,
    required this.draft,
    required this.accounts,
    required this.categories,
  });

  final EntryDraft draft;
  final List<AccountView> accounts;
  final List<CategoryRow> categories;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late final _name = TextEditingController(text: widget.draft.name);
  late final _amount = TextEditingController(text: widget.draft.amountText);
  var _suggestions = <NameSuggestion>[];
  late final _toAmount = TextEditingController(text: widget.draft.toAmountText);
  final _nameFocus = FocusNode();
  var _saving = false;

  /// On narrow windows: whether the pad changes the second amount.
  var _second = false;

  EntryDraft get draft => widget.draft;

  @override
  void initState() {
    super.initState();
    draft.addListener(_changed);
    _nameFocus.addListener(() => setState(() {}));
    // AppScope cannot be read during initState.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    draft.removeListener(_changed);
    _name.dispose();
    _amount.dispose();
    _toAmount.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _changed() {
    if (_name.text != draft.name) _name.text = draft.name;
    if (_amount.text != draft.amountText) _amount.text = draft.amountText;
    if (_toAmount.text != draft.toAmountText) {
      _toAmount.text = draft.toAmountText;
    }
    setState(() {});
  }

  Future<void> _refresh() async {
    final list = await AppScope.of(context).suggestions
        .top(filter: _name.text.trim(), limit: 8, today: todayIso());
    if (mounted) setState(() => _suggestions = list);
  }

  AccountView? _account(String? id) =>
      widget.accounts.where((a) => a.id == id).firstOrNull;

  String _dateLabel(String date) => date == todayIso()
      ? 'Today'
      : DateFormat.yMMMd().format(DateTime.parse(date));

  String _categoryLabel() =>
      widget.categories
          .where((c) => c.id == draft.categoryId)
          .firstOrNull
          ?.name ??
      'No category';

  Future<void> _save() async {
    setState(() => _saving = true);
    final s = AppScope.of(context);
    final id = await draft.save(s.txns, s.settings, widget.accounts);
    if (mounted) Navigator.pop<SheetResult>(context, (id: id, deleted: false));
  }

  /// Enter in the Name field: accept the best match, or save when the name
  /// already is it or there is none.
  void _enter() {
    final editing = draft.editingId != null;
    final best = editing || draft.kind == TxnKind.transfer
        ? null
        : _suggestions.firstOrNull;
    if (best != null && best.name != draft.name) {
      draft.applySuggestion(best);
      _nameFocus.requestFocus();
      return;
    }
    if (draft.problem(widget.accounts) == null && !_saving) {
      _save();
    } else {
      _nameFocus.requestFocus();
    }
  }

  Future<void> _delete() async {
    final id = draft.editingId!;
    await AppScope.of(context).txns.delete(id);
    if (mounted) Navigator.pop<SheetResult>(context, (id: id, deleted: true));
  }

  String _symbol(String? accountId) {
    final c = _account(accountId)?.currency;
    return c == null ? '' : NumberFormat.simpleCurrency(name: c).currencySymbol;
  }

  /// One amount: a tappable display on narrow windows, a field on wide ones.
  Widget _amountView({
    required bool narrow,
    required bool second,
    required String? label,
    required bool active,
  }) {
    final big = Theme.of(context).textTheme.displaySmall;
    final accountId = second ? draft.toAccountId : draft.accountId;
    final text = second ? draft.toAmountText : draft.amountText;
    final symbol = _symbol(accountId);
    final key = second ? 'amount-to' : 'amount';
    final Widget value = narrow
        ? Text(
            '$symbol${text.isEmpty ? '0' : text}',
            key: Key(key),
            style: big,
            textAlign: TextAlign.center,
          )
        : TextField(
            key: Key('$key-field'),
            controller: second ? _toAmount : _amount,
            autofocus: !second,
            style: big,
            textAlign: TextAlign.center,
            decoration: InputDecoration(prefixText: symbol, hintText: '0'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_AmountFormatter()],
            onChanged: (v) =>
                second ? draft.toAmountText = v : draft.amountText = v,
          );
    final column = Column(children: [if (label != null) Text(label), value]);
    if (!narrow || label == null) return column;
    return InkWell(
      key: Key('$key-tap'),
      onTap: () => setState(() => _second = second),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          border: Border.all(
            color: active
                ? Theme.of(context).colorScheme.primary
                : const Color(0x00000000),
            width: 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: column,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < railWidth;
    final problem = draft.problem(widget.accounts);
    final transfer = draft.kind == TxnKind.transfer;
    final two = draft.needsSecondAmount(widget.accounts);
    final second = two && _second;
    final usable = widget.accounts.where((a) => !a.shownArchived).length;
    final from = _account(draft.accountId)?.name ?? '';
    final to = _account(draft.toAccountId)?.name;
    final editing = draft.editingId != null;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
        left: 16,
        right: 16,
        top: 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (editing)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Edit',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
            SegmentedButton<TxnKind>(
              segments: [
                const ButtonSegment(
                  value: TxnKind.expense,
                  label: Text('Expense'),
                ),
                const ButtonSegment(
                  value: TxnKind.income,
                  label: Text('Income'),
                ),
                ButtonSegment(
                  value: TxnKind.transfer,
                  label: const Text('Transfer'),
                  enabled: usable >= 2,
                  tooltip: usable >= 2
                      ? null
                      : 'Add a second account to make transfers',
                ),
              ],
              selected: {draft.kind},
              onSelectionChanged: (k) => draft.kind = k.single,
            ),
            const SizedBox(height: 16),
            _amountView(
              narrow: narrow,
              second: false,
              label: two ? 'Left $from' : null,
              active: !second,
            ),
            if (two)
              _amountView(
                narrow: narrow,
                second: true,
                label: 'Arrived in ${to ?? ''}',
                active: second,
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              focusNode: _nameFocus,
              decoration: const InputDecoration(labelText: 'Name'),
              onChanged: (v) {
                draft.name = v;
                _refresh();
              },
              // Keep the focus here: Enter first accepts a name, then saves.
              onEditingComplete: () {},
              onSubmitted: (_) => _enter(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (!transfer && !editing)
                  for (final (i, sug) in _suggestions.indexed)
                    ActionChip(
                      label: Text(sug.name),
                      // The first chip is what Enter will accept.
                      backgroundColor: i == 0 && _nameFocus.hasFocus
                          ? Theme.of(context).colorScheme.secondaryContainer
                          : null,
                      onPressed: () => draft.applySuggestion(sug),
                    ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('pick-account'),
                    onPressed: () async {
                      final id = await pickAccount(
                        context,
                        widget.accounts,
                        draft.accountId,
                      );
                      if (id != null) draft.accountId = id;
                    },
                    child: Text(
                      transfer
                          ? 'From $from'
                          : (_account(draft.accountId)?.name ?? 'Account'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (transfer) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('pick-to'),
                      onPressed: () async {
                        final id = await pickAccount(
                          context,
                          widget.accounts
                              .where((a) => a.id != draft.accountId)
                              .toList(),
                          draft.toAccountId,
                        );
                        if (id != null) draft.toAccountId = id;
                      },
                      child: Text(
                        to == null ? 'To' : 'To $to',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: const Key('pick-date'),
                    onPressed: () async {
                      final d = await pickDate(context, draft.date);
                      if (d != null) draft.date = d;
                    },
                    child: Text(_dateLabel(draft.date)),
                  ),
                ),
                if (!transfer) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('pick-category'),
                      onPressed: () async {
                        final c = await pickCategory(
                          context,
                          widget.categories,
                          draft.categoryId,
                        );
                        if (c != null) draft.categoryId = c.id;
                      },
                      child: Text(
                        _categoryLabel(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            if (problem != null && problem != 'Enter an amount')
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  problem,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton(
              onPressed: problem == null && !_saving ? _save : null,
              child: Text(editing ? 'Save changes' : 'Save'),
            ),
            if (editing)
              TextButton(
                onPressed: _saving ? null : _delete,
                child: const Text('Delete'),
              ),
            if (narrow) ...[
              const SizedBox(height: 8),
              NumberPad(
                onKey: (k) =>
                    second ? draft.toAmountText += k : draft.amountText += k,
                onBackspace: () {
                  final t = second ? draft.toAmountText : draft.amountText;
                  if (t.isEmpty) return;
                  final cut = t.substring(0, t.length - 1);
                  second ? draft.toAmountText = cut : draft.amountText = cut;
                },
              ),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// Digits and at most one . or ,.
class _AmountFormatter extends TextInputFormatter {
  static final _ok = RegExp(r'^\d*[.,]?\d*$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) =>
      _ok.hasMatch(v.text) ? v : old;
}
