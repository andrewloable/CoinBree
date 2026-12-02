import 'package:material_ui/material_ui.dart';

import '../../security/local_password.dart';
import '../../security/lock_controller.dart';
import '../app_scope.dart';
import '../lock/confirm_unlock.dart';

/// The App lock tile's subtitle.
String lockStateText(LockController lock) => switch (lock.mode) {
  LockMode.off when lock.needsPasswordToTurnOn =>
    'Set a password to turn it on',
  LockMode.off => 'Off',
  _ => 'On',
};

String _timeoutLabel(int seconds) => switch (seconds) {
  0 => 'At once',
  60 => '1 minute',
  _ => '${seconds ~/ 60} minutes',
};

/// The lock's settings, which are this device's own.
class LockSettingsScreen extends StatelessWidget {
  const LockSettingsScreen({super.key});

  Future<void> _toggle(BuildContext context, bool on) async {
    final lock = AppScope.read(context).lock;
    if (on) {
      // Where nothing can unlock yet, the lock screen asks for a password.
      await lock.setEnabled(true);
      return;
    }
    if (await confirmUnlock(context, reason: 'Turn off the app lock')) {
      await lock.setEnabled(false);
    }
  }

  Future<void> _changePassword(BuildContext context) async {
    final lock = AppScope.read(context).lock;
    if (!await askLocalPassword(context, lock, title: 'Change password') ||
        !context.mounted) {
      return;
    }
    final next = await showDialog<String>(
      context: context,
      builder: (_) => const _NewPasswordDialog(),
    );
    if (next != null) await lock.changePassword(next);
  }

  @override
  Widget build(BuildContext context) {
    final lock = AppScope.of(context).lock;
    return Scaffold(
      appBar: AppBar(title: const Text('App lock')),
      body: ListenableBuilder(
        listenable: lock,
        builder: (context, _) {
          final on = lock.mode != LockMode.off;
          return ListView(
            children: [
              SwitchListTile(
                title: const Text('Lock CoinBree'),
                value: on,
                onChanged: (v) => _toggle(context, v),
              ),
              if (lock.mode == LockMode.device)
                const ListTile(
                  title: Text(
                    "Unlocks with this device's biometrics or screen lock.",
                  ),
                ),
              if (lock.mode == LockMode.password)
                const ListTile(
                  title: Text(
                    'Unlocks with a password kept only on this device.',
                  ),
                ),
              if (on) ...[
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Lock after'),
                  trailing: DropdownButton<int>(
                    value: lock.timeoutSeconds,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final t in lockTimeouts)
                        DropdownMenuItem(
                          value: t,
                          child: Text(_timeoutLabel(t)),
                        ),
                    ],
                    onChanged: (t) {
                      if (t != null) lock.setTimeout(t);
                    },
                  ),
                ),
              ],
              if (lock.mode == LockMode.password)
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('Change password'),
                  onTap: () => _changePassword(context),
                ),
              const ListTile(
                subtitle: Text(
                  'The lock and its settings stay on this device. Your other '
                  'devices have their own.',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A new local password, typed twice.
class _NewPasswordDialog extends StatefulWidget {
  const _NewPasswordDialog();

  @override
  State<_NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<_NewPasswordDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _a.text, b = _b.text;
    final problem = a.isEmpty ? null : LocalPassword.problem(a);
    final ok = a.isNotEmpty && problem == null && a == b;
    TextField field(TextEditingController c, String label, String? error) =>
        TextField(
          controller: c,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label, errorText: error),
        );
    return AlertDialog(
      title: const Text('Change password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          field(_a, 'New password', problem),
          field(
            _b,
            'New password again',
            b.isNotEmpty && a != b && problem == null
                ? 'The passwords differ.'
                : null,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: ok ? () => Navigator.pop(context, a) : null,
          child: const Text('Change'),
        ),
      ],
    );
  }
}
