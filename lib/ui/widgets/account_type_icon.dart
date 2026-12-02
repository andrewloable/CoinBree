import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';

/// The icon shown beside an account of [type].
IconData accountTypeIcon(AccountType type) => switch (type) {
  AccountType.cash => Icons.payments_outlined,
  AccountType.bank => Icons.account_balance_outlined,
  AccountType.savings => Icons.savings_outlined,
  AccountType.card => Icons.credit_card,
  AccountType.asset => Icons.home_work_outlined,
  AccountType.other => Icons.account_balance_wallet_outlined,
};
