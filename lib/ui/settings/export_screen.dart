import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/backup_file.dart';
import '../../data/csv_export.dart';
import '../../data/temp_file.dart';
import '../app_scope.dart';
import 'restore_screen.dart';

/// Puts [bytes] where the user wants them, named [name]. True when saved or
/// shared, false when the user cancelled; throws when it could not be saved.
/// [context] is the button's, for where a share sheet points from.
typedef SaveExport = Future<bool> Function(
  BuildContext context,
  String name,
  Uint8List bytes,
  String mimeType,
);

/// Hands a file to the system's share sheet; false when dismissed.
typedef ShareFile = Future<bool> Function(
  String path,
  String mimeType,
  Rect? origin,
);

Future<bool> _shareWithSystem(
  String path,
  String mimeType,
  Rect? origin,
) async {
  final r = await SharePlus.instance.share(
    ShareParams(
      files: [XFile(path, mimeType: mimeType)],
      sharePositionOrigin: origin,
    ),
  );
  return r.status != ShareResultStatus.dismissed;
}

/// A phone has no save dialog: the file is written to the export folder,
/// shared, and deleted as soon as the share sheet closes.
SaveExport phoneSaver({ShareFile share = _shareWithSystem}) =>
    (context, name, bytes, mimeType) {
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      return withTempFile(
        AppScope.read(context).folder,
        name,
        bytes,
        (path) => share(path, mimeType, origin),
      );
    };

/// A desktop asks where to save, with the name suggested.
Future<bool> _desktopSave(
  BuildContext context,
  String name,
  Uint8List bytes,
  String mimeType,
) async {
  final where = await getSaveLocation(suggestedName: name);
  if (where == null) return false;
  await File(where.path).writeAsBytes(bytes, flush: true);
  return true;
}

SaveExport _defaultSaver() => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => phoneSaver(),
  _ => _desktopSave,
};

const _warning =
    'This file is not encrypted. Anyone who has it can read your records. '
    'Keep it somewhere safe.';

/// A full backup file, or the transactions as CSV, saved where the user
/// wants them.
class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, this.save});

  /// Replaces the save dialog or share sheet in tests.
  final SaveExport? save;

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  var _busy = false;

  String _today() => DateFormat(
    'yyyy-MM-dd',
  ).format(DateTime.fromMillisecondsSinceEpoch(AppScope.read(context).nowMs()));

  Future<void> _export(BuildContext button, {required bool backup}) async {
    final s = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String message;
    try {
      final now = s.nowMs();
      final bytes = backup
          ? await buildBackup(
              s.store,
              now: DateTime.fromMillisecondsSinceEpoch(now),
            )
          : await buildTransactionsCsv(s.db);
      final name = backup
          ? 'coinbree-backup-${_today()}.json'
          : 'coinbree-transactions-${_today()}.csv';
      if (!button.mounted) return;
      final done = await (widget.save ?? _defaultSaver())(
        button,
        name,
        bytes,
        backup ? 'application/json' : 'text/csv',
      );
      if (!done) return;
      // Recorded only once the file is where the user put it.
      if (backup) await s.reminder.recordBackup();
      message = backup ? 'Backup saved.' : 'CSV saved.';
    } on Object {
      message = 'The file could not be saved.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required String about,
    required String button,
    required bool backup,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(about),
        const SizedBox(height: 8),
        // A caution, not an error: in a tonal box with an info icon.
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 20,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _warning,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Builder(
          builder: (b) => SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : () => _export(b, backup: backup),
              child: Text(button),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and export')),
      body: ListView(
        children: [
          _section(
            context,
            title: 'Back up everything',
            about:
                'Saves every account, category and transaction in one file. '
                'Restore it on any device with CoinBree.',
            button: 'Save backup file',
            backup: true,
          ),
          StreamBuilder<String?>(
            stream: s.settings.watch('last_backup_at'),
            builder: (context, snap) {
              final ms = int.tryParse(snap.data ?? '');
              return ListTile(
                leading: const Icon(Icons.history),
                title: Text(
                  ms == null
                      ? 'No backup made yet.'
                      : 'Last backup: ${DateFormat.yMMMd().format(DateTime.fromMillisecondsSinceEpoch(ms))}',
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute<bool>(
                          builder: (_) => const RestoreScreen(),
                        ),
                      ),
                child: const Text('Restore from a backup file'),
              ),
            ),
          ),
          const Divider(),
          _section(
            context,
            title: 'Export transactions as CSV',
            about: 'For spreadsheets. It cannot be restored into CoinBree.',
            button: 'Save CSV file',
            backup: false,
          ),
        ],
      ),
    );
  }
}
