import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../sync/link_host.dart';
import '../../sync/qr_payload.dart';
import '../../sync/sync_key.dart';
import '../app_scope.dart';
import 'qr_scanner_screen.dart';

/// Scans a code for linking; the camera scanner by default.
typedef ScanForLink = Future<QrPayload?> Function(BuildContext context);

Future<QrPayload?> _scanWithCamera(BuildContext context) => showQrScanner(
  context,
  title: 'Scan the code',
  hint: 'Scan the code shown on your other device.',
);

const _private =
    'Keep this code private. Anyone who scans it can read and change your '
    'data.';

/// Shows this device's sync key for a new device: as a QR code to scan, or
/// as text. A phone can also scan a desktop's code and hand the key over.
/// The key is created quietly the first time.
class AddDeviceScreen extends StatefulWidget {
  const AddDeviceScreen({super.key, this.scan});

  final ScanForLink? scan;

  @override
  State<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

class _AddDeviceScreenState extends State<AddDeviceScreen> {
  late final Future<SyncKey> _key;
  LinkHost? _host;
  var _showText = false;
  var _linking = false;
  String? _result;

  @override
  void initState() {
    super.initState();
    _key = AppScope.read(context).engine.keyForAddingDevice();
  }

  bool get _canScan =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _scanDesktop() async {
    final s = AppScope.of(context);
    final payload = await (widget.scan ?? _scanWithCamera)(context);
    if (!mounted || payload == null) return;
    if (payload is KeyPayload) {
      setState(
        () => _result =
            'That is a sync key code, not a link code. On the other device '
            'choose "Show a code".',
      );
      return;
    }
    final link = payload as LinkPayload;
    final engine = s.engine;
    final port = engine.port, id = engine.deviceId;
    if (port == null || id == null) return;
    final host = _host ??= LinkHost(
      keys: s.syncKeys,
      port: port,
      deviceId: id,
      deviceName: engine.deviceName,
    );
    final remote = PearKey(Uint8List.fromList(link.publicKey));
    setState(() {
      _linking = true;
      _result = null;
    });
    final GiveOutcome out;
    try {
      out = await host.give(link, claimed: engine.claimConnectionsFrom(remote));
    } finally {
      engine.releaseClaim(remote);
    }
    if (!mounted) return;
    setState(() {
      _linking = false;
      _result = switch (out.result) {
        GiveResult.sent => 'Linked ${out.deviceName}.',
        GiveResult.timedOut =>
          'That device did not answer in time. Show a new code on it and try '
              'again.',
        GiveResult.alreadyUsed =>
          'That code was already used. Show a new code on the other device.',
        GiveResult.noKeyHere =>
          'That device is new too. Set up one of them first, then link the '
              'other.',
      };
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add a device')),
    body: FutureBuilder<SyncKey>(
      future: _key,
      builder: (context, snap) {
        final key = snap.data;
        if (key == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  // The payload as the key, so a test can read what is shown.
                  key: ValueKey(KeyPayload(key).encode()),
                  data: KeyPayload(key).encode(),
                  size: 260,
                  backgroundColor: const Color(0xFFFFFFFF),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'On your other device choose "Link to my other device" and '
              'scan this code.',
            ),
            const SizedBox(height: 8),
            // Boxed with a lock, so it is not read past.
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
                    Icons.lock_outline,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _private,
                      style: TextStyle(
                        color: Theme.of(context)
                            .colorScheme
                            .onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_canScan)
              FilledButton.tonal(
                onPressed: _linking ? null : _scanDesktop,
                child: const Text('The other device cannot scan'),
              ),
            if (_linking)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Linking...'),
              ),
            if (_result != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_result!),
              ),
            TextButton(
              onPressed: () => setState(() => _showText = true),
              child: const Text('Show the key as text'),
            ),
            if (_showText)
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      key.text,
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy the key',
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: key.text)),
                  ),
                ],
              ),
          ],
        );
      },
    ),
  );
}
