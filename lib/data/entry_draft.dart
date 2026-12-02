import 'package:flutter/foundation.dart';

import 'account_repository.dart';
import 'app_database.dart';
import 'money.dart';
import 'name_suggestions.dart';
import 'settings_store.dart';
import 'txn_repository.dart';

/// The rules of the entry sheet, without any widget. The sheet only shows
/// this object. Nothing here saves unless [save] is called.
final class EntryDraft extends ChangeNotifier {
  EntryDraft._({
    required this._kind,
    required this._amountText,
    required this._toAmountText,
    required this._name,
    required this._accountId,
    required this._toAccountId,
    required this._categoryId,
    required this._date,
    this.editingId,
  });

  /// Expense, today, the account used last (if it can still be picked),
  /// no category, no amount.
  factory EntryDraft.fresh({
    required String today,
    String? lastAccountId,
    required List<AccountView> accounts,
  }) {
    final usable = accounts.where((a) => !a.shownArchived);
    final account = usable.any((a) => a.id == lastAccountId)
        ? lastAccountId
        : usable.firstOrNull?.id;
    return EntryDraft._(
      kind: TxnKind.expense,
      amountText: '',
      toAmountText: '',
      name: '',
      accountId: account,
      toAccountId: null,
      categoryId: null,
      date: today,
    );
  }

  /// The same sheet with a stored transaction's values filled in.
  factory EntryDraft.edit(TxnRow row, {required List<AccountView> accounts}) {
    String currencyOf(String? id) =>
        accounts.where((a) => a.id == id).firstOrNull?.currency ?? '';
    return EntryDraft._(
      kind: TxnKind.values.byName(row.kind),
      amountText: formatPlain(row.amountMinor, currencyOf(row.accountId)),
      toAmountText: row.toAmountMinor == null
          ? ''
          : formatPlain(row.toAmountMinor!, currencyOf(row.toAccountId)),
      name: row.name,
      accountId: row.accountId,
      toAccountId: row.toAccountId,
      categoryId: row.categoryId,
      date: row.date,
      editingId: row.id,
    );
  }

  final String? editingId;

  TxnKind _kind;
  TxnKind get kind => _kind;
  set kind(TxnKind v) => _set(() => _kind = v);

  String _amountText;
  String get amountText => _amountText;
  set amountText(String v) => _set(() => _amountText = v);

  String _toAmountText;
  String get toAmountText => _toAmountText;
  set toAmountText(String v) => _set(() => _toAmountText = v);

  String _name;
  String get name => _name;
  set name(String v) => _set(() => _name = v);

  String? _accountId;
  String? get accountId => _accountId;
  set accountId(String? v) => _set(() => _accountId = v);

  String? _toAccountId;
  String? get toAccountId => _toAccountId;
  set toAccountId(String? v) => _set(() => _toAccountId = v);

  String? _categoryId;
  String? get categoryId => _categoryId;
  set categoryId(String? v) => _set(() => _categoryId = v);

  /// Set once the person picks a category (No category included): a name
  /// typed after that no longer changes it.
  var _categoryChosen = false;

  /// The person's own choice of category.
  void chooseCategory(String? id) {
    _categoryChosen = true;
    categoryId = id;
  }

  /// The Name field changed. A name that is exactly one of [known] (ignoring
  /// case) brings its usual category, unless the person chose one, this
  /// edits a stored transaction, or it is a transfer.
  void nameTyped(String text, List<NameSuggestion> known) {
    _name = text;
    final match = known
        .where((k) => k.name.toLowerCase() == text.trim().toLowerCase())
        .firstOrNull;
    if (match != null &&
        !_categoryChosen &&
        editingId == null &&
        _kind != TxnKind.transfer) {
      _categoryId = match.categoryId;
    }
    notifyListeners();
  }

  String _date;
  String get date => _date;
  set date(String v) => _set(() => _date = v);

  void _set(void Function() change) {
    change();
    notifyListeners();
  }

  /// Fills in what the name remembers. Never the amount or the date, and
  /// never saves: a remembered account can be wrong.
  void applySuggestion(NameSuggestion s) {
    _name = s.name;
    _kind = s.kind;
    _categoryId = s.categoryId;
    if (s.accountId != null) _accountId = s.accountId;
    notifyListeners();
  }

  static String? _currency(List<AccountView> accounts, String? id) =>
      accounts.where((a) => a.id == id).firstOrNull?.currency;

  bool needsSecondAmount(List<AccountView> accounts) {
    if (_kind != TxnKind.transfer) return false;
    final from = _currency(accounts, _accountId);
    final to = _currency(accounts, _toAccountId);
    return from != null && to != null && from != to;
  }

  int? _parse(String text, List<AccountView> accounts, String? id) =>
      parseAmount(text, decimalsFor(_currency(accounts, id) ?? ''));

  /// Null when the draft can be saved; otherwise the text to show.
  String? problem(List<AccountView> accounts) {
    if (_accountId == null) return 'Choose an account';
    final amount = _parse(_amountText, accounts, _accountId);
    if (amount == null || (amount == 0 && editingId == null)) {
      return 'Enter an amount';
    }
    if (_kind != TxnKind.transfer) return null;
    if (_toAccountId == null) return 'Choose the account it goes to';
    if (_toAccountId == _accountId) return 'Choose two different accounts';
    if (needsSecondAmount(accounts)) {
      final to = _parse(_toAmountText, accounts, _toAccountId);
      if (to == null || to == 0) return 'Enter the amount that arrived';
    }
    return null;
  }

  /// Adds or updates the transaction, remembers the account, returns the ID.
  Future<String> save(
    TxnRepository txns,
    SettingsStore settings,
    List<AccountView> accounts,
  ) async {
    final p = problem(accounts);
    if (p != null) throw StateError(p);
    final amount = _parse(_amountText, accounts, _accountId)!;
    final transfer = _kind == TxnKind.transfer;
    final toAmount = needsSecondAmount(accounts)
        ? _parse(_toAmountText, accounts, _toAccountId)
        : null;
    final String id;
    if (editingId != null) {
      id = editingId!;
      await txns.update(
        id,
        kind: _kind,
        amountMinor: amount,
        name: _name,
        accountId: _accountId,
        toAccountId: transfer ? _toAccountId : null,
        toAmountMinor: toAmount,
        categoryId: transfer ? null : _categoryId,
        clearCategory: transfer || _categoryId == null,
        date: _date,
      );
    } else if (transfer) {
      id = await txns.addTransfer(
        amountMinor: amount,
        fromAccountId: _accountId!,
        toAccountId: _toAccountId!,
        toAmountMinor: toAmount,
        name: _name,
        date: _date,
      );
    } else {
      id = await txns.addEntry(
        kind: _kind,
        amountMinor: amount,
        accountId: _accountId!,
        name: _name,
        categoryId: _categoryId,
        date: _date,
      );
    }
    await settings.setLastAccountId(_accountId!);
    return id;
  }
}
