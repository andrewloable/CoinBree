import 'package:material_ui/material_ui.dart';

import '../../data/currency_repository.dart';
import '../../data/rates.dart';
import '../app_scope.dart';

/// The main currency and the typed-in rates that convert the others into it
/// for the one combined total.
class CurrenciesScreen extends StatelessWidget {
  const CurrenciesScreen({super.key});

  Future<void> _editRate(
    BuildContext context,
    CurrencyView c,
    String main,
  ) async {
    final repo = AppScope.read(context).currencies;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _RateDialog(code: c.code, main: main, rate: c.rate),
    );
    if (result == null) return;
    // An empty result is Remove rate.
    await (result.isEmpty
        ? repo.clearRate(c.code)
        : repo.setRate(c.code, result));
  }

  Future<void> _changeMain(BuildContext context, List<CurrencyView> all) async {
    final repo = AppScope.read(context).currencies;
    final choice = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('Main currency'),
        children: [
          for (final c in all.where((c) => c.inUse && !c.isMain))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, c.code),
              child: Text(c.code),
            ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        content: const Text(
          'Changing the main currency clears every rate, because rates are '
          'measured in the main currency. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (sure == true) await repo.setMain(choice);
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Currencies and rates')),
      body: StreamBuilder<List<CurrencyView>>(
        stream: AppScope.of(context).currencies.watchAll(),
        builder: (context, snap) {
          final all = snap.data;
          if (all == null || all.isEmpty) return const SizedBox.shrink();
          final main = all.first.code;
          if (all.where((c) => c.inUse).length <= 1) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'All your accounts use $main. Rates are needed only when you '
                'have more than one currency.',
              ),
            );
          }
          return ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  'Your total is shown in your main currency. For each other '
                  'currency, type how much one unit is worth in it.',
                ),
              ),
              for (final c in all)
                c.isMain
                    ? ListTile(
                        leading: const Icon(Icons.star_outline),
                        title: Text(c.code),
                        subtitle: const Text('Main currency'),
                      )
                    : ListTile(
                        // Lines up with the main currency's code.
                        leading: const SizedBox(width: 24),
                        title: Text(c.code),
                        subtitle: c.rate == null
                            ? Text('No rate', style: TextStyle(color: error))
                            : Text('1 ${c.code} = ${c.rate!.text} $main'),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () => _editRate(context, c, main),
                      ),
              const ListTile(
                subtitle: Text(
                  'Rates are typed in by you. CoinBree never fetches them.',
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () => _changeMain(context, all),
                    child: const Text('Change main currency'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One rate: pops the typed text, an empty string for Remove rate, or null.
class _RateDialog extends StatefulWidget {
  const _RateDialog({required this.code, required this.main, this.rate});

  final String code;
  final String main;
  final Rate? rate;

  @override
  State<_RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<_RateDialog> {
  late final _text = TextEditingController(text: widget.rate?.text ?? '');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = parseRate(_text.text) != null;
    return AlertDialog(
      title: Text(widget.code),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How many ${widget.main} is 1 ${widget.code} worth?',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Rate',
              suffixText: widget.main,
            ),
          ),
        ],
      ),
      actions: [
        if (widget.rate != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Remove rate'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: ok ? () => Navigator.pop(context, _text.text) : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
