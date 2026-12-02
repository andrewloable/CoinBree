import 'package:material_ui/material_ui.dart';

import '../../data/money.dart';
import '../app.dart';

/// Money in, money out, or neither (a balance, a transfer).
enum MoneyTone { plain, income, spending }

/// An amount, the same way everywhere: figures of equal width so columns
/// line up, + before income in green, - before spending.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.minor,
    this.currency, {
    super.key,
    this.tone = MoneyTone.plain,
    this.style,
  });

  final int minor;
  final String currency;
  final MoneyTone tone;
  final TextStyle? style;

  /// The style of an amount in [tone], for text that is not one amount
  /// (a transfer between currencies: "A → B").
  static TextStyle styleOf(BuildContext context, MoneyTone tone) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyLarge!.copyWith(
      fontWeight: FontWeight.w500,
      color: tone == MoneyTone.income
          ? incomeColour(context)
          : theme.colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sign = minor == 0
        ? ''
        : switch (tone) {
            MoneyTone.income => '+',
            MoneyTone.spending => '-',
            MoneyTone.plain => '',
          };
    return Text(
      '$sign${formatAmount(minor, currency)}',
      style: styleOf(context, tone).merge(style),
    );
  }
}

/// "Income +$5.00", "Spending -$3.00" side by side, wrapping when narrow.
Widget moneyInOut(
  String currency, {
  required int income,
  required int spending,
}) => Wrap(
  spacing: 16,
  runSpacing: 4,
  children: [
    for (final (label, minor, tone) in [
      ('Income', income, MoneyTone.income),
      ('Spending', spending, MoneyTone.spending),
    ])
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label '),
          MoneyText(minor, currency, tone: tone),
        ],
      ),
  ],
);

/// "Left this month" and the amount in the income colour, or, when
/// [netMinor] is below zero, a warning: "Over by" and the amount in the error
/// colour. [left] and [over] change the words (Insights: "Saved",
/// "Overspent").
Widget leftOrOver(
  BuildContext context,
  int netMinor,
  String currency, {
  String left = 'Left this month',
  String over = 'Over by',
}) {
  final theme = Theme.of(context);
  final overspent = netMinor < 0;
  final colour = overspent ? theme.colorScheme.error : incomeColour(context);
  return Wrap(
    spacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (overspent) Icon(Icons.warning_amber_rounded, size: 18, color: colour),
      Text(
        overspent ? over : left,
        style: theme.textTheme.labelLarge!.copyWith(color: colour),
      ),
      MoneyText(
        netMinor.abs(),
        currency,
        style: theme.textTheme.labelLarge!.copyWith(color: colour),
      ),
    ],
  );
}
