import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../app_scope.dart';

final _code = RegExp(r'^[A-Z]{3}$');

/// The device locale's currency, or USD.
String defaultCurrency() {
  try {
    final c = NumberFormat.simpleCurrency(
      locale: PlatformDispatcher.instance.locale.toString(),
    ).currencyName;
    if (c != null && _code.hasMatch(c)) return c;
  } on ArgumentError {
    // An unknown locale.
  }
  return 'USD';
}

String typeLabel(AccountType t) =>
    '${t.name[0].toUpperCase()}${t.name.substring(1)}';

/// The first device: a currency and a first account, then Home. First run
/// is over as soon as an account exists; nothing else records it.
class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key});

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  final _currency = TextEditingController(text: defaultCurrency());
  final _name = TextEditingController(text: 'Cash');
  var _type = AccountType.cash;
  var _busy = false;

  bool get _ok =>
      _code.hasMatch(_currency.text) && _name.text.trim().isNotEmpty;

  Future<void> _start() async {
    setState(() => _busy = true);
    final s = AppScope.of(context);
    await s.accounts.create(
      name: _name.text,
      type: _type,
      currency: _currency.text,
    );
    await s.categories.seedStarter();
  }

  @override
  void dispose() {
    _currency.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Image(
                image: AssetImage('branding/png/mark.png'),
                height: 120,
              ),
              const SizedBox(height: 16),
              Text(
                "Money tracking that's a breeze.",
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 32),
              TextField(
                controller: _currency,
                decoration: const InputDecoration(
                  labelText: 'Currency',
                  helperText: 'The three-letter code, such as PHP, USD or EUR.',
                ),
                maxLength: 3,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [_UpperCase()],
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'First account'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              DropdownButton<AccountType>(
                value: _type,
                isExpanded: true,
                items: [
                  for (final t in AccountType.values)
                    DropdownMenuItem(value: t, child: Text(typeLabel(t))),
                ],
                onChanged: (t) => setState(() => _type = t!),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _ok && !_busy ? _start : null,
                child: const Text('Start'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue _, TextEditingValue v) =>
      v.copyWith(text: v.text.toUpperCase());
}
