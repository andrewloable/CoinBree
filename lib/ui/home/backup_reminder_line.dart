import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../settings/export_screen.dart';

/// One quiet line on Home when a backup is due: Back up now, or Later. It
/// asks when built and whenever the backup or snooze time changes, and takes
/// no room when nothing is due.
class BackupReminderLine extends StatefulWidget {
  const BackupReminderLine({super.key});

  @override
  State<BackupReminderLine> createState() => _BackupReminderLineState();
}

class _BackupReminderLineState extends State<BackupReminderLine> {
  var _due = false;
  final _subs = <StreamSubscription<String?>>[];

  @override
  void initState() {
    super.initState();
    // Home stays mounted behind the other tabs: asking again whenever the
    // stored state changes covers a backup or a snooze made anywhere. Each
    // stream also gives its value at once, which is the first check.
    final settings = AppScope.read(context).settings;
    for (final key in ['last_backup_at', 'backup_snoozed_until']) {
      _subs.add(settings.watch(key).listen((_) => unawaited(_check())));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    super.dispose();
  }

  Future<void> _check() async {
    final due = await AppScope.read(context).reminder.due();
    if (mounted && due != _due) setState(() => _due = due);
  }

  Future<void> _backUp() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const ExportScreen()),
  );

  Future<void> _later() async {
    setState(() => _due = false);
    await AppScope.read(context).reminder.snooze();
  }

  @override
  Widget build(BuildContext context) {
    if (!_due) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.save_alt_outlined),
      title: const Text('Back up your data'),
      subtitle: Wrap(
        spacing: 8,
        children: [
          TextButton(onPressed: _backUp, child: const Text('Back up now')),
          TextButton(onPressed: _later, child: const Text('Later')),
        ],
      ),
    );
  }
}
