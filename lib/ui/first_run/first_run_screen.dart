import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/account_repository.dart';
import '../../sync/sync_status.dart';
import '../app_scope.dart';
import '../settings/import_screen.dart';
import '../settings/restore_screen.dart';
import '../sync/add_device_screen.dart';
import '../sync/link_device_screen.dart';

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

/// First run asks whether CoinBree is already used on another device: link
/// this one, start fresh (a currency and a first account), import from
/// PocketMoney, or restore a backup file. First run is over as soon as an account exists; nothing else
/// records it. Linking, importing and restoring bring their own data and no starter
/// list; only a fresh start makes no network connection at all.
class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({
    super.key,
    this.scan,
    this.chooseImport,
    this.chooseRestore,
  });

  /// Replace the camera scanner and the file choosers in tests.
  final ScanForLink? scan;
  final ChooseFile? chooseImport;
  final ChooseFile? chooseRestore;

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

enum _Step { question, form, receiving }

class _FirstRunScreenState extends State<FirstRunScreen> {
  var _step = _Step.question;
  String? _message;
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

  Future<void> _link() async {
    final s = AppScope.of(context);
    final linked = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AppScope(
          services: s,
          child: LinkDeviceScreen(scan: widget.scan),
        ),
      ),
    );
    if (linked == true && mounted) setState(() => _step = _Step.receiving);
  }

  Future<void> _import() async {
    final s = AppScope.of(context);
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AppScope(
          services: s,
          child: widget.chooseImport == null
              ? const ImportScreen()
              : ImportScreen(choose: widget.chooseImport!),
        ),
      ),
    );
    // With accounts the shell appears by itself; this screen is gone.
    if (done == true && mounted) {
      setState(
        () => _message =
            'That library has no accounts. Choose "No, this is my first" to '
            'add one.',
      );
    }
  }

  /// Like importing: the backup brings its own data and no starter list.
  Future<void> _restore() async {
    final s = AppScope.of(context);
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AppScope(
          services: s,
          child: widget.chooseRestore == null
              ? const RestoreScreen()
              : RestoreScreen(choose: widget.chooseRestore!),
        ),
      ),
    );
    // With accounts the shell appears by itself; this screen is gone.
    if (done == true && mounted) {
      setState(() => _message = 'That backup has no accounts.');
    }
  }

  List<Widget> _question() => [
    Text(
      'Do you already use CoinBree on another device?',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleSmall,
    ),
    const SizedBox(height: 16),
    FilledButton(onPressed: _link, child: const Text('Yes, link this device')),
    _explain('Copy your records from a phone or computer that has CoinBree.'),
    FilledButton.tonal(
      onPressed: () => setState(() {
        _step = _Step.form;
        _message = null;
      }),
      child: const Text('No, this is my first'),
    ),
    _explain('Start with an empty book and one account.'),
    OutlinedButton(
      onPressed: _import,
      child: const Text('Import from PocketMoney'),
    ),
    _explain('Bring in your PocketMoney history.'),
    OutlinedButton(
      onPressed: _restore,
      child: const Text('Restore from a backup file'),
    ),
    _explain('Use a CoinBree backup file you saved.'),
    if (_message != null)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(_message!, textAlign: TextAlign.center),
      ),
  ];

  /// One line under a choice saying what it does.
  Widget _explain(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  List<Widget> _receiving() => [
    const Text('Receiving your data', textAlign: TextAlign.center),
    const SizedBox(height: 8),
    ValueListenableBuilder<SyncStatus>(
      valueListenable: AppScope.of(context).engine.status,
      builder: (_, status, _) =>
          Text(statusText(status), textAlign: TextAlign.center),
    ),
    const SizedBox(height: 8),
    const Text(
      'Keep CoinBree open on your other device.',
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 16),
    // The device stays linked.
    TextButton(
      onPressed: () => setState(() => _step = _Step.question),
      child: const Text('Back'),
    ),
  ];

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
              if (_step == _Step.question) ..._question(),
              if (_step == _Step.receiving) ..._receiving(),
              if (_step == _Step.form) ...[
                Row(
                  children: [
                    BackButton(
                      onPressed: () => setState(() => _step = _Step.question),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        'Set up your first account',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _currency,
                  decoration: const InputDecoration(
                    labelText: 'Currency',
                    helperText:
                        'The three-letter code, such as PHP, USD or EUR.',
                    helperMaxLines: 2,
                    counterText: '',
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
                DropdownButtonFormField<AccountType>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Account type'),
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
