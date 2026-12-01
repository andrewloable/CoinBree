// Invented rows for tests, in the JSON form of an operation's row.

Map<String, Object?> accountRow({String name = 'Wallet'}) => {
  'name': name,
  'type': 'cash',
  'currency': 'PHP',
  'opening_balance_minor': 0,
  'in_total': 1,
  'archived': 0,
  'note': '',
  'sort': 0,
};

Map<String, Object?> categoryRow({String name = 'Food'}) => {
  'name': name,
  'colour': '#0E9C9A',
  'archived': 0,
  'sort': 0,
};

Map<String, Object?> txnRow({
  String kind = 'expense',
  int amount = 25000,
  String name = 'Groceries',
  String? to,
  int? toAmount,
  String account = 'acc-1',
}) => {
  'kind': kind,
  'amount_minor': amount,
  'name': name,
  'account_id': account,
  'to_account_id': to,
  'to_amount_minor': toAmount,
  'category_id': null,
  'date': '2026-11-28',
  'created_at': 1795852800000,
};

Map<String, Object?> currencyRow({String rate = '56.25', int main = 0}) => {
  'rate': rate,
  'main': main,
};

Map<String, Object?> deviceRow({String name = 'Phone'}) => {
  'name': name,
  'platform': 'android',
};
