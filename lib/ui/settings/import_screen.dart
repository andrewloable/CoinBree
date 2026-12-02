import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../importing/import_copy.dart';
import '../../importing/importer.dart';
import '../../importing/pmdb_reader.dart';
import '../app_scope.dart';

typedef ChooseFile = Future<XFile?> Function();

/// No type filter: .pmdb is not a registered type on every platform.
Future<XFile?> _openAnyFile() => openFile();

/// Choose a PocketMoney library, see what it holds, confirm.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, this.choose = _openAnyFile});

  final ChooseFile choose;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

enum _Step { choose, working, summary, done }

class _ImportScreenState extends State<ImportScreen> {
  var _step = _Step.choose;
  XFile? _file;
  ImportSummary? _summary;
  String? _message;

  Future<T> _withCopy<T>(Future<T> Function(String path) body) =>
      withImportCopy(AppScope.of(context).folder, _file!.openRead(), body);

  Future<void> _choose() async {
    final file = await widget.choose();
    if (file == null || !mounted) return;
    _file = file;
    setState(() {
      _step = _Step.working;
      _message = null;
    });
    final importer = AppScope.of(context).importer;
    try {
      final s = await _withCopy(importer.preview);
      if (mounted) {
        setState(() {
          _summary = s;
          _step = _Step.summary;
        });
      }
    } on PmdbFormatError catch (e) {
      if (mounted) {
        setState(() {
          _message = '$e';
          _step = _Step.choose;
        });
      }
    } catch (e) {
      _failed(e);
    }
  }

  Future<void> _import() async {
    setState(() => _step = _Step.working);
    final importer = AppScope.of(context).importer;
    try {
      final s = await _withCopy(importer.run);
      if (mounted) {
        setState(() {
          _summary = s;
          _step = _Step.done;
        });
      }
    } catch (e) {
      _failed(e);
    }
  }

  void _failed(Object e) {
    if (!mounted) return;
    setState(() {
      _message =
          'The import failed and nothing was changed. (${e.runtimeType})';
      _step = _Step.choose;
    });
  }

  static List<String> leftOut(ImportSummary s) => [
    if (s.accountsSkipped > 0)
      'Accounts with a currency that could not be read: ${s.accountsSkipped}',
    if (s.skippedNoAccount > 0)
      'Transactions in an account that was left out: ${s.skippedNoAccount}',
    if (s.skippedOrphanSplits > 0)
      'Parts that belong to no transaction: ${s.skippedOrphanSplits}',
    if (s.skippedNoSplit > 0) 'Transactions with no parts: ${s.skippedNoSplit}',
    if (s.skippedBadAmount > 0)
      'Amounts that could not be read: ${s.skippedBadAmount}',
    if (s.skippedBadDate > 0)
      'Dates that could not be read: ${s.skippedBadDate}',
    if (s.rowsWithoutId > 0) 'Rows with no ID: ${s.rowsWithoutId}',
    if (s.rounded > 0)
      "Amounts rounded to the currency's decimals: ${s.rounded}",
    if (s.brokenTransfers > 0)
      'Transfers whose other side was missing, imported as ordinary '
          'transactions: ${s.brokenTransfers}',
    if (s.ratesSkipped > 0)
      'Rates that could not be read, left empty: ${s.ratesSkipped}',
    if (s.multiSplit > 0)
      'Transactions that had several parts, imported as one transaction per '
          'part: ${s.multiSplit}',
  ];

  String _date(String iso) => DateFormat.yMMMd().format(DateTime.parse(iso));

  Widget _summaryView(ImportSummary s) {
    final notes = leftOut(s);
    final title = Theme.of(context).textTheme.titleSmall;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Accounts: ${s.accounts}'),
        Text(
          'Categories: ${s.categoriesNew} new, '
          '${s.categoriesMatched} already here',
        ),
        Text(
          'Transactions: ${s.expenses} expenses, ${s.incomes} incomes, '
          '${s.transfers} transfers',
        ),
        Text('Rates: ${s.currenciesWithRate}'),
        if (s.firstDate != null)
          Text('From ${_date(s.firstDate!)} to ${_date(s.lastDate!)}'),
        const SizedBox(height: 16),
        Text('This will add or update ${s.willChange} rows.'),
        Text('${s.unchanged} rows are already up to date.'),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Left out or changed', style: title),
          for (final n in notes) Text(n),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: s.willChange == 0 ? null : _import,
          child: Text(s.willChange == 0 ? 'Nothing to import' : 'Import'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import from PocketMoney')),
    body: switch (_step) {
      _Step.working => const Center(child: CircularProgressIndicator()),
      _Step.summary => _summaryView(_summary!),
      _Step.done => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Imported. ${_summary!.willChange} rows added or updated.'),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Done'),
          ),
        ],
      ),
      _Step.choose => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Icon(
            Icons.download_outlined,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          const Text('Brings in your accounts, categories and transactions.'),
          const SizedBox(height: 4),
          const Text('Running it again later adds only what is new.'),
          const SizedBox(height: 16),
          const Text(
            'Choose your PocketMoney library file. It usually ends in .pmdb. '
            'CoinBree only reads it.',
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _choose, child: const Text('Choose file')),
        ],
      ),
    },
  );
}
