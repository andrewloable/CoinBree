import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../security/erase.dart';
import '../../security/local_password.dart';
import '../../security/lock_controller.dart';
import '../app_scope.dart';

/// What a locked app shows: the mark, the name and the way in that the
/// controller's mode says. Never a hint about the data.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.lock, required this.onErased});

  final LockController lock;

  /// Called once this device has been erased.
  final VoidCallback onErased;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  var _obscure = true;
  var _busy = false;
  String? _error;
  var _wait = 0;
  Timer? _timer;

  LockController get lock => widget.lock;

  @override
  void initState() {
    super.initState();
    switch (lock.mode) {
      case LockMode.device:
        // Asks once by itself; the button tries again.
        WidgetsBinding.instance.addPostFrameCallback((_) => _device());
      case LockMode.password:
        // A wait from before a restart still holds.
        unawaited(lock.waitRemaining().then(_startWait));
      case _:
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _device() async {
    setState(() => _busy = true);
    await lock.unlockWithDevice();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _unlock() async {
    setState(() => _busy = true);
    final r = await lock.unlockWithPassword(_password.text);
    if (r == PasswordResult.ok || !mounted) return;
    final left = await lock.waitRemaining();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r == PasswordResult.wrong ? 'Wrong password.' : null;
      _password.clear();
    });
    _startWait(left);
  }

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

  Future<void> _setUp() async {
    setState(() => _busy = true);
    await lock.finishSetup(_password.text);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forgot() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: const Text(
          'The password cannot be recovered. You can erase CoinBree on this '
          'device and link it again from another device. Everything on your '
          'other devices stays.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Erase this device'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => const _ConfirmErase(),
    );
    if (sure != true || !mounted) return;
    try {
      await eraseThisDevice(AppScope.read(context));
    } on Object {
      // Every step was still tried, and the keys go last: with them gone,
      // whatever file is left cannot be read, and the next start says so.
    }
    widget.onErased();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: ListenableBuilder(
              listenable: lock,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Image(
                    image: AssetImage('branding/png/mark.png'),
                    height: 96,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'CoinBree',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 24),
                  ...switch (lock.mode) {
                    LockMode.device => _deviceControls(),
                    LockMode.password => _passwordControls(),
                    LockMode.setupNeeded => _setupControls(),
                    LockMode.off => const <Widget>[],
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _deviceControls() => [
    FilledButton(
      onPressed: _busy ? null : _device,
      child: const Text('Unlock'),
    ),
  ];

  Widget _passwordField(
    TextEditingController c,
    String label, {
    String? error,
    ValueChanged<String>? onSubmitted,
  }) => TextField(
    controller: c,
    obscureText: _obscure,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: (_) => setState(() {}),
    onSubmitted: onSubmitted,
    decoration: InputDecoration(
      labelText: label,
      errorText: error,
      suffixIcon: IconButton(
        tooltip: _obscure ? 'Show password' : 'Hide password',
        icon: Icon(
          _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        onPressed: () => setState(() => _obscure = !_obscure),
      ),
    ),
  );

  List<Widget> _passwordControls() {
    final canTry = !_busy && _wait <= 0;
    return [
      _passwordField(
        _password,
        'Password',
        error: _error,
        onSubmitted: canTry ? (_) => _unlock() : null,
      ),
      if (_wait > 0) ...[
        const SizedBox(height: 8),
        Text(
          'Try again in $_wait ${_wait == 1 ? 'second' : 'seconds'}.',
          textAlign: TextAlign.center,
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: canTry ? _unlock : null,
        child: const Text('Unlock'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _busy ? null : _forgot,
        child: const Text('Forgot your password?'),
      ),
    ];
  }

  List<Widget> _setupControls() {
    final a = _password.text, b = _again.text;
    final problem = a.isEmpty ? null : LocalPassword.problem(a);
    final differ = b.isNotEmpty && a != b;
    final ok = a.isNotEmpty && problem == null && a == b && !_busy;
    return [
      const Text(
        'Choose a password for CoinBree on this device. It stays on this '
        'device and cannot be recovered.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      _passwordField(_password, 'Password', error: problem),
      const SizedBox(height: 8),
      _passwordField(
        _again,
        'Password again',
        error: differ && problem == null ? 'The passwords differ.' : null,
        onSubmitted: ok ? (_) => _setUp() : null,
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: ok ? _setUp : null,
        child: const Text('Set password'),
      ),
    ];
  }
}

/// The last step before erasing: the user types ERASE.
class _ConfirmErase extends StatefulWidget {
  const _ConfirmErase();

  @override
  State<_ConfirmErase> createState() => _ConfirmEraseState();
}

class _ConfirmEraseState extends State<_ConfirmErase> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Erase this device'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Everything CoinBree keeps on this device is deleted. Type ERASE '
          'to confirm.',
        ),
        TextField(
          controller: _text,
          autocorrect: false,
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _text.text == 'ERASE'
            ? () => Navigator.pop(context, true)
            : null,
        child: const Text('Erase'),
      ),
    ],
  );
}
