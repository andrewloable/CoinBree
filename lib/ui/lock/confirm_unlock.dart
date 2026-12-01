import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../security/lock_controller.dart';
import '../app_scope.dart';

/// Asks for an unlock before a sensitive action (showing the sync key, a
/// link code), even when the app is already unlocked: the device's own
/// unlock, or CoinBree's password where that is all there is. True when
/// there is nothing to ask.
Future<bool> confirmUnlock(
  BuildContext context, {
  required String reason,
}) async {
  final lock = AppScope.read(context).lock;
  if (await lock.confirm(reason)) return true;
  if (!lock.confirmNeedsPassword || !context.mounted) return false;
  return askLocalPassword(context, lock, title: reason);
}

/// The local password in a dialog, checked with the same wait after wrong
/// attempts as the lock screen. False on Cancel.
Future<bool> askLocalPassword(
  BuildContext context,
  LockController lock, {
  required String title,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _PasswordDialog(lock: lock, title: title),
    ) ??
    false;

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.lock, required this.title});

  final LockController lock;
  final String title;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  var _busy = false;
  String? _error;
  var _wait = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(widget.lock.waitRemaining().then(_startWait));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _password.dispose();
    super.dispose();
  }

  // ponytail: the same countdown as the lock screen's; share it if a third
  // place needs one.
  void _startWait(Duration left) {
    if (!mounted) return;
    _timer?.cancel();
    setState(() => _wait = (left.inMilliseconds / 1000).ceil());
    if (_wait <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    final r = await widget.lock.confirmWithPassword(_password.text);
    if (!mounted) return;
    if (r == PasswordResult.ok) {
      Navigator.pop(context, true);
      return;
    }
    final left = await widget.lock.waitRemaining();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r == PasswordResult.wrong ? 'Wrong password.' : null;
      _password.clear();
    });
    _startWait(left);
  }

  @override
  Widget build(BuildContext context) {
    final canTry = !_busy && _wait <= 0;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: canTry ? (_) => _check() : null,
            decoration: InputDecoration(
              labelText: 'Password',
              errorText: _error,
            ),
          ),
          if (_wait > 0) ...[
            const SizedBox(height: 8),
            Text('Try again in $_wait ${_wait == 1 ? 'second' : 'seconds'}.'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: canTry ? _check : null,
          child: const Text('Continue'),
        ),
      ],
    );
  }
}
