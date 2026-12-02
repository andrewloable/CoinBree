import 'package:material_ui/material_ui.dart';

import '../../data/money.dart';
import '../../data/txn_queries.dart';
import 'money_text.dart';

/// One transaction row, used by Home and Transactions.
class TxnTile extends StatelessWidget {
  const TxnTile(this.item, {super.key, this.onTap});

  final TxnItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = item.row;
    final faint = Theme.of(context).colorScheme.onSurfaceVariant;
    final String second;
    final Widget amount;
    if (r.kind == 'transfer') {
      second = '${item.accountName} → ${item.toAccountName ?? ''}';
      final to = item.toCurrency;
      amount = to != null && to != item.currency && r.toAmountMinor != null
          ? Text(
              '${formatAmount(r.amountMinor, item.currency)} → '
              '${formatAmount(r.toAmountMinor!, to)}',
              style: MoneyText.styleOf(context, MoneyTone.plain),
            )
          : MoneyText(r.amountMinor, item.currency);
    } else {
      second = '${item.categoryName ?? 'No category'} · ${item.accountName}';
      amount = MoneyText(
        r.amountMinor,
        item.currency,
        tone: r.kind == 'expense' ? MoneyTone.spending : MoneyTone.income,
      );
    }
    return ListTile(
      onTap: onTap,
      title: r.name.isEmpty
          ? Text('No name', style: TextStyle(color: faint))
          : Text(r.name),
      subtitle: Text(second),
      trailing: amount,
    );
  }
}
