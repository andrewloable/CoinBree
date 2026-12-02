import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../sync/link_guest.dart';
import '../../sync/qr_payload.dart';
import '../../sync/sync_engine.dart';
import '../../sync/sync_key.dart';
import '../app_scope.dart';
import '../lock/confirm_unlock.dart';
import 'add_device_screen.dart';
import 'qr_scanner_screen.dart';

const _newToo =
    'That device is new too. Set up one of them first, then link the other.';
const _invalid = 'That key is not valid. Check it for typing mistakes.';

Future<QrPayload?> _scanWithCamera(BuildContext context) => showQrScanner(
  context,
  title: 'Scan the code',
  hint:
      'On your other device open Sync, choose "Add a device", and scan the '
      'code it shows.',
);

enum _View { choose, show, type }

/// Links this device to the user's others: scan their code, show a code for
/// them to scan, or type the key. Pops with true once linked.
class LinkDeviceScreen extends StatefulWidget {
  const LinkDeviceScreen({super.key, this.scan, this.guestLifetime});

  final ScanForLink? scan;

  /// Replaces the two-minute life of a shown code in tests.
  final Duration? guestLifetime;

  @override
  State<LinkDeviceScreen> createState() => _LinkDeviceScreenState();
}

class _LinkDeviceScreenState extends State<LinkDeviceScreen> {
  var _view = _View.choose;
  String? _message;

  // Show a code.
  LinkGuest? _guest;
  StreamSubscription<GuestEvent>? _events;
  GuestEvent? _guestState;
  Timer? _tick;
  var _linkedByGuest = false;

  /// False when the code is shown on the engine's own running port.
  var _ownsGuestPort = false;

  // Type the key.
  final _typed = TextEditingController();
  SyncKey? _parsed;

  bool get _canScan =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// One way to link: a card that is tapped as a whole.
  Widget _choice(
    IconData icon,
    String title,
    String line,
    VoidCallback onTap,
  ) => Card.outlined(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(line),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );

  @override
  void dispose() {
    unawaited(_stopGuest());
    _typed.dispose();
    super.dispose();
  }

  /// Leaving the view cancels the code; an unused runtime is let go.
  Future<void> _stopGuest() async {
    _tick?.cancel();
    await _events?.cancel();
    final g = _guest;
    _guest = null;
    if (g == null) return;
    await g.cancel();
    if (_ownsGuestPort && !_linkedByGuest) await g.port?.dispose();
  }

  /// Links with [key], asking before a move. True when the device is now on
  /// that key.
  Future<bool> _linkFromGuest(SyncKey key) async {
    final ok = await _confirmAndLink(key);
    if (ok == LinkResult.alreadyLinked && mounted) {
      setState(() => _message = 'This device already uses that key.');
    }
    return ok == LinkResult.linked;
  }

  Future<void> _link(SyncKey key) async {
    final r = await _confirmAndLink(key);
    if (!mounted || r == null) return;
    if (r == LinkResult.alreadyLinked) {
      setState(() => _message = 'This device already uses that key.');
      return;
    }
    Navigator.pop(context, true);
  }

  /// engine.link, with the move question on needsConfirmation. Null when the
  /// user did not confirm the move.
  Future<LinkResult?> _confirmAndLink(SyncKey key) async {
    final engine = AppScope.of(context).engine;
    var r = await engine.link(key);
    if (!mounted) return null;
    if (r == LinkResult.needsConfirmation) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          content: const Text(
            'This device is already linked to other devices. Linking it here '
            'moves it: its entries are kept and added to the new set, and it '
            'stops syncing with the old one. Move it?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Move it'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return null;
      r = await engine.link(key, confirmMove: true);
    }
    return r;
  }

  Future<void> _scan() async {
    final payload = await (widget.scan ?? _scanWithCamera)(context);
    if (!mounted) return;
    switch (payload) {
      case KeyPayload(:final key):
        await _link(key);
      case LinkPayload():
        setState(() => _message = _newToo);
      case null:
        setState(() => _view = _View.type);
    }
  }

  /// Showing a code lets another device link this one: it asks for an
  /// unlock first.
  Future<void> _showCode() async {
    if (!await confirmUnlock(context, reason: 'Link this device') || !mounted) {
      return;
    }
    _startCode();
  }

  void _startCode() {
    final s = AppScope.of(context);
    // A device that already syncs shows its code on the running runtime.
    final running = s.engine.port;
    _ownsGuestPort = running == null;
    final g = _guest = LinkGuest(
      portFactory: running == null ? s.portFactory : () async => running,
      deviceName: s.engine.deviceName,
      lifetime: widget.guestLifetime ?? const Duration(minutes: 2),
    );
    setState(() {
      _view = _View.show;
      _message = null;
      _guestState = null;
    });
    _events = g.start().listen((e) async {
      if (!mounted) return;
      if (e is GuestShowing) {
        _tick = Timer.periodic(
          const Duration(seconds: 1),
          (_) => mounted ? setState(() {}) : null,
        );
      } else {
        _tick?.cancel();
      }
      if (e is GuestLinked) {
        // The runtime the code was shown on carries on as sync's: it is the
        // engine's own when the device already syncs.
        _linkedByGuest = true;
        if (running == null) s.engine.adoptPort(g.port!);
        // Linked first, then said; a move to another set asks first.
        if (!await _linkFromGuest(e.key) || !mounted) return;
      }
      setState(() => _guestState = e);
    });
  }

  void _onTyped(String text) {
    SyncKey? k;
    try {
      k = SyncKey.parse(text);
    } on FormatException {
      k = null;
    }
    setState(() => _parsed = k);
  }

  Widget _guestView(BuildContext context) => switch (_guestState) {
    null || GuestPreparing() => const Column(
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('Getting ready'),
        SizedBox(height: 8),
        Text(
          'The first time, this downloads what CoinBree needs to connect. It '
          'can take a minute.',
          textAlign: TextAlign.center,
        ),
      ],
    ),
    GuestShowing(:final payload, :final expiresAt) => Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFFFF),
            border: Border.all(color: Theme.of(context).colorScheme.outline),
            borderRadius: BorderRadius.circular(12),
          ),
          child: QrImageView(
            // The payload as the key, so a test can read what is shown.
            key: ValueKey(payload.encode()),
            data: payload.encode(),
            size: 260,
            backgroundColor: const Color(0xFFFFFFFF),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'On a device that is already set up, open Sync, choose "Add a '
          'device", then "The other device cannot scan", and scan this code.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(_expires(expiresAt)),
      ],
    ),
    GuestLinked(:final linkedBy) => Column(
      children: [
        Text('Linked by $linkedBy.'),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Done'),
        ),
      ],
    ),
    GuestExpired() => Column(
      children: [
        const Text('That code has expired.'),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () async {
            await _stopGuest();
            if (mounted) _startCode();
          },
          child: const Text('Show a new code'),
        ),
      ],
    ),
    GuestFailed() => const Text(
      'CoinBree could not get ready to connect. Check the internet '
      'connection and try again.',
      textAlign: TextAlign.center,
    ),
  };

  static String _expires(DateTime at) {
    final left = at.difference(DateTime.now());
    final secs = left.isNegative ? 0 : left.inSeconds;
    return 'Expires in ${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final compact = _typed.text.replaceAll(RegExp(r'[\s-]'), '');
    return Scaffold(
      appBar: AppBar(title: const Text('Link this device')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_view == _View.choose) ...[
            Text(
              'Link to my other device',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text('Choose whichever suits the device you have at hand.'),
            const SizedBox(height: 16),
            if (_canScan)
              _choice(
                Icons.qr_code_scanner,
                'Scan a code',
                "Point this device's camera at the code on your other device.",
                _scan,
              ),
            _choice(
              Icons.qr_code_2,
              'Show a code',
              'Show a code here and scan it with your other device.',
              _showCode,
            ),
            _choice(
              Icons.keyboard_outlined,
              'Type the key',
              'Type the 28-character key shown on your other device.',
              () => setState(() => _view = _View.type),
            ),
          ],
          if (_view == _View.show) _guestView(context),
          if (_view == _View.type) ...[
            TextField(
              controller: _typed,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [_UpperCase()],
              decoration: InputDecoration(
                labelText: 'Sync key',
                errorText: compact.length >= 28 && _parsed == null
                    ? _invalid
                    : null,
                suffixIcon: IconButton(
                  tooltip: 'Paste',
                  icon: const Icon(Icons.content_paste_outlined),
                  onPressed: () async {
                    final data = await Clipboard.getData('text/plain');
                    final text = (data?.text ?? '').toUpperCase();
                    _typed.text = text;
                    _onTyped(text);
                  },
                ),
              ),
              onChanged: _onTyped,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _parsed == null ? null : () => _link(_parsed!),
              child: const Text('Link'),
            ),
          ],
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(_message!),
            ),
        ],
      ),
    );
  }
}

/// Upper-cases the key as it is typed.
final class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
