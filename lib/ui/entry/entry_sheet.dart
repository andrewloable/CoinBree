import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../data/app_database.dart';
import '../../data/entry_draft.dart';
import '../../data/money.dart';
import '../../data/name_suggestions.dart';
import '../../data/txn_repository.dart';
import '../app.dart';
import '../app_scope.dart';
import '../settings/categories_screen.dart' show colourOf;
import '../shell/app_shell.dart' show railWidth;
import '../widgets/fit_segments.dart';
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
          showDragHandle: true,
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
    if (!mounted) return;
    setState(() => _suggestions = list);
    // A name typed in full brings its usual category (EntryDraft.nameTyped).
    if (_name.text.trim().isNotEmpty) draft.nameTyped(_name.text, list);
  }

  AccountView? _account(String? id) =>
      widget.accounts.where((a) => a.id == id).firstOrNull;

  String _dateLabel(String date) => date == todayIso()
      ? 'Today'
      : DateFormat.yMMMd().format(DateTime.parse(date));

  /// The chosen category's colour, or null for No category.
  Color? _categoryColour() {
    final c = widget.categories
        .where((c) => c.id == draft.categoryId)
        .firstOrNull;
    return c == null ? null : colourOf(c.colour);
  }

  String _categoryLabel() =>
      widget.categories
          .where((c) => c.id == draft.categoryId)
          .firstOrNull
          ?.name ??
      'No category';

  /// One detail of the entry as a chip: [what] it sets (tooltip and
  /// screen reader) and its [value].
  Widget _detail({
    required Key key,
    required String what,
    required Widget avatar,
    required String value,
    required VoidCallback onTap,
  }) => Tooltip(
    message: what,
    child: Semantics(
      label: '$what: $value',
      button: true,
      excludeSemantics: true,
      // An input chip: it shows a value of the entry; the name
      // suggestions above are action chips.
      child: InputChip(
        key: key,
        avatar: avatar,
        label: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
        onPressed: onTap,
      ),
    ),
  );

  Future<void> _save() async {
    setState(() => _saving = true);
    final s = AppScope.of(context);
    final id = await draft.save(s.txns, s.settings, widget.accounts);
    if (mounted) Navigator.pop<SheetResult>(context, (id: id, deleted: false));
  }

  /// On a phone the pad types the amount, so naming gives the screen back to
  /// it: the keyboard closes instead of keeping the focus.
  bool get _phone => MediaQuery.sizeOf(context).width < railWidth;

  /// Keeps typing in the Name field on a keyboard; closes the on-screen one.
  void _keepOrClose() =>
      _phone ? _nameFocus.unfocus() : _nameFocus.requestFocus();

  /// Enter in the Name field: accept the best match, or save when the name
  /// already is it or there is none.
  void _enter() {
    final editing = draft.editingId != null;
    final best = editing || draft.kind == TxnKind.transfer
        ? null
        : _suggestions.firstOrNull;
    if (best != null && best.name != draft.name) {
      draft.applySuggestion(best);
      _keepOrClose();
      return;
    }
    if (draft.problem(widget.accounts) == null && !_saving) {
      _save();
    } else {
      _keepOrClose();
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
    final big = Theme.of(context).textTheme.displaySmall!.copyWith(
      color: draft.kind == TxnKind.income ? incomeColour(context) : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final accountId = second ? draft.toAccountId : draft.accountId;
    final text = second ? draft.toAmountText : draft.amountText;
    final symbol = _symbol(accountId);
    final key = second ? 'amount-to' : 'amount';
    final Widget value = narrow
        ? Text(
            '$symbol${text.isEmpty ? '0' : groupTyped(text)}',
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
            // A visible way out; swiping down and Back still work too.
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Text(
                      editing ? 'Edit transaction' : 'New transaction',
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            FitSegments(
              child: SegmentedButton<TxnKind>(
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
            ),
            const SizedBox(height: 24),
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
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              focusNode: _nameFocus,
              textInputAction: narrow ? TextInputAction.done : null,
              onTapOutside: narrow ? (_) => _nameFocus.unfocus() : null,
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
            // At most six names, in one row that scrolls sideways.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  if (!transfer && !editing)
                    for (final (i, sug) in _suggestions.take(6).indexed)
                      ActionChip(
                        label: Text(sug.name),
                        // The first chip is what Enter will accept.
                        backgroundColor: i == 0 && _nameFocus.hasFocus
                            ? Theme.of(context).colorScheme.secondaryContainer
                            : null,
                        onPressed: () {
                          draft.applySuggestion(sug);
                          if (narrow) _nameFocus.unfocus();
                        },
                      ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Account, date and category in one row of chips; each says
            // what it sets in its tooltip and to a screen reader.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _detail(
                  key: const Key('pick-account'),
                  what: transfer ? 'From' : 'Account',
                  avatar: const Icon(Icons.account_balance_wallet_outlined),
                  value: transfer
                      ? 'From ${_account(draft.accountId)?.name ?? ''}'
                      : _account(draft.accountId)?.name ?? 'Account',
                  onTap: () async {
                    final id = await pickAccount(
                      context,
                      widget.accounts,
                      draft.accountId,
                    );
                    if (id != null) draft.accountId = id;
                  },
                ),
                if (transfer)
                  _detail(
                    key: const Key('pick-to'),
                    what: 'To',
                    avatar: const Icon(Icons.account_balance_wallet_outlined),
                    value: to == null ? 'To' : 'To $to',
                    onTap: () async {
                      final id = await pickAccount(
                        context,
                        widget.accounts
                            .where((a) => a.id != draft.accountId)
                            .toList(),
                        draft.toAccountId,
                      );
                      if (id != null) draft.toAccountId = id;
                    },
                  ),
                _detail(
                  key: const Key('pick-date'),
                  what: 'Date',
                  avatar: const Icon(Icons.event_outlined),
                  value: _dateLabel(draft.date),
                  onTap: () async {
                    final d = await pickDate(context, draft.date);
                    if (d != null) draft.date = d;
                  },
                ),
                if (!transfer)
                  _detail(
                    key: const Key('pick-category'),
                    what: 'Category',
                    avatar: switch (_categoryColour()) {
                      final colour? => CircleAvatar(
                        radius: 6,
                        backgroundColor: colour,
                      ),
                      null => const Icon(Icons.sell_outlined),
                    },
                    value: _categoryLabel(),
                    onTap: () async {
                      final c = await pickCategory(
                        context,
                        widget.categories,
                        draft.categoryId,
                      );
                      if (c != null) draft.chooseCategory(c.id);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (problem != null && problem != 'Enter an amount')
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                // What is still missing is a hint; two accounts the same is
                // a real conflict and shows as an error.
                child: Builder(
                  builder: (context) {
                    final scheme = Theme.of(context).colorScheme;
                    final conflict = problem == 'Choose two different accounts';
                    final colour = conflict
                        ? scheme.error
                        : scheme.onSurfaceVariant;
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          conflict ? Icons.error_outline : Icons.info_outline,
                          size: 16,
                          color: colour,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            problem,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall!
                                .copyWith(color: colour),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            FilledButton(
              onPressed: problem == null && !_saving ? _save : null,
              child: Text(editing ? 'Save changes' : 'Save'),
            ),
            if (editing) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _saving ? null : _delete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
            ],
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
