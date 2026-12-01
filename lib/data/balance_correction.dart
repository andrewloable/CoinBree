import 'account_repository.dart';
import 'txn_repository.dart';

/// Brings an account's recorded balance in line with what it really holds,
/// with one ordinary transaction for the difference: balances are never
/// stored, so history is never rewritten.
final class BalanceCorrection {
  BalanceCorrection(this.accounts, this.txns, {required this.today});

  final AccountRepository accounts;
  final TxnRepository txns;

  /// Today as YYYY-MM-DD.
  final String Function() today;

  /// The new transaction's ID, or null when the balance was already right.
  Future<String?> correct(String accountId, int actualMinor) async {
    final a = await accounts.byId(accountId);
    // A deleted account still listed for its transactions is shown archived
    // without being archived.
    if (a == null || (a.shownArchived && !a.archived)) {
      throw StateError('no account $accountId');
    }
    final difference = actualMinor - a.balanceMinor;
    if (difference == 0) return null;
    return txns.addEntry(
      kind: difference > 0 ? TxnKind.income : TxnKind.expense,
      amountMinor: difference.abs(),
      accountId: accountId,
      name: 'Balance adjustment',
      date: today(),
    );
  }
}
