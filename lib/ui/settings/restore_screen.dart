import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backup_file.dart';
import '../../data/backup_restore.dart';
import '../app_scope.dart';
import 'import_screen.dart' show ChooseFile;

/// No type filter: .json is not offered the same way on every platform.
Future<XFile?> _openAnyFile() => openFile();

/// A personal history is a few megabytes; anything this large is not ours.
const _maxBytes = 200 * 1024 * 1024;

/// Choose a backup file, see what it holds and what would change, confirm.
/// Pops with true once restored.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key, this.choose = _openAnyFile});

  final ChooseFile choose;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

enum _Step { choose, working, preview, done }

class _RestoreScreenState extends State<RestoreScreen> {
  var _step = _Step.choose;
  Uint8List? _bytes;
  RestoreSummary? _summary;
  String? _message;

  void _show(_Step step, {RestoreSummary? summary, String? message}) {
    if (!mounted) return;
    setState(() {
      _step = step;
      _summary = summary ?? _summary;
      _message = message;
    });
  }

  String _problem(Object e) => switch (e) {
    BackupFormatError(problem: BackupProblem.newerVersion) =>
      'That backup was made by a newer CoinBree. Update the app, then try '
          'again.',
    BackupFormatError() => 'That file is not a CoinBree backup.',
    _ => 'The restore failed and nothing was changed. (${e.runtimeType})',
  };

  Future<void> _choose() async {
    final file = await widget.choose();
    if (file == null || !mounted) return;
    final restore = AppScope.of(context).restore;
    _show(_Step.working);
    try {
      if (await file.length() > _maxBytes) {
        _show(
          _Step.choose,
          message: 'That file is too large to be a CoinBree backup.',
        );
        return;
      }
      final bytes = _bytes = await file.readAsBytes();
      _show(_Step.preview, summary: await restore.preview(bytes));
    } on Object catch (e) {
      _show(_Step.choose, message: _problem(e));
    }
  }

  Future<void> _restore() async {
    final restore = AppScope.of(context).restore;
    _show(_Step.working);
    try {
      _show(_Step.done, summary: await restore.run(_bytes!));
    } on Object catch (e) {
      _show(_Step.choose, message: _problem(e));
    }
  }

  Widget _previewView(RestoreSummary s) {
    final created = s.created;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          created == null
              ? 'Backup with no date'
              : 'Backup from ${DateFormat.yMMMd().format(created.toLocal())}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Card.outlined(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text('Accounts: ${s.accounts}'),
                Text('Categories: ${s.categories}'),
                Text('Transactions: ${s.transactions}'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (s.willChange == 0)
          const Text('Everything in this backup is already here.')
        else ...[
          Text('This will add or update ${s.willChange} rows.'),
          Text('${s.unchanged} rows are already up to date.'),
        ],
        if (s.skipped > 0)
          Text('${s.skipped} rows could not be read and will be left out.'),
        const SizedBox(height: 16),
        const Text('Restoring never replaces anything newer than the backup.'),
        const SizedBox(height: 24),
        if (s.willChange > 0)
          FilledButton(onPressed: _restore, child: const Text('Restore')),
        // With nothing to restore, leaving is not cancelling anything.
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.willChange > 0 ? 'Cancel' : 'Done'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Restore from a backup file')),
    body: switch (_step) {
      _Step.working => const Center(child: CircularProgressIndicator()),
      _Step.preview => _previewView(_summary!),
      _Step.done => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Restored. ${_summary!.willChange} rows added or updated.'),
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
          for (final line in const [
            'A backup file holds your accounts, categories and transactions.',
            'Restoring adds what is missing and updates what is older. It '
                'never replaces anything newer than the backup.',
            'You will see what changes before anything is restored.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(line),
            ),
          const SizedBox(height: 8),
          const Text(
            'Choose a CoinBree backup file. It usually ends in .json.',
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
