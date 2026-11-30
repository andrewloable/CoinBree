import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../sync/qr_payload.dart';
import 'spike_logs.dart';
import 'spike_node.dart';
import 'spike_options.dart';
import 'spike_platform.dart';
import 'spike_qr.dart';

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key});

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(title: 'CoinBree spike', home: SpikeScreen());
}

class SpikeScreen extends StatefulWidget {
  const SpikeScreen({super.key});

  @override
  State<SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<SpikeScreen> {
  final node = SpikeNode();
  final keyField = TextEditingController();
  var window = 16;
  String? readLog;

  @override
  void initState() {
    super.initState();
    node.start().then((_) {
      // --dart-define=SPIKE_SELFTEST=true runs the hand checks without
      // clicks, for a run whose output is read from the terminal.
      // SPIKE_KEY joins with that key instead of a new one, and
      // SPIKE_WRITES writes that many entries after joining.
      // SPIKE_LINK instead checks the QR codes and lets a link code expire.
      // SPIKE_SHOWLINK shows a link code on screen at once.
      if (spikeFlag('SPIKE_SHOWLINK')) {
        node.link.showLinkCode().then((code) async {
          if (code == null) return;
          // Saved for a run that hands the code to a phone without a camera
          // (SPIKE_SCAN); the file stays in the spike's own folder.
          final dir = await getApplicationSupportDirectory();
          File('${dir.path}/coinbree-spike/link_code.txt')
              .writeAsStringSync(code);
          if (mounted) _showQr('Link code', code);
        });
        return;
      }
      // SPIKE_PLATFORM runs every platform check.
      if (spikeFlag('SPIKE_PLATFORM')) {
        PlatformChecksPage(log: node.log).runAll();
      } else if (spikeFlag('SPIKE_LINK')) {
        _linkSelfTest();
      } else if (spikeFlag('SPIKE_SELFTEST')) {
        node.setKey('0000-0000-0000-0000-0000-0000-0001');
        // SPIKE_SILENT starts with the Silent switch on.
        if (spikeFlag('SPIKE_SILENT')) node.setSilent(true);
        final given = spikeOpt('SPIKE_KEY');
        given.isEmpty ? node.generateKey() : node.setKey(given);
        keyField.text = node.key!.text;
        // In a timed run the normal reader leaves other devices' logs alone,
        // so the timed read is the first to fetch their entries.
        if (spikeOpt('SPIKE_TIMED').isNotEmpty) node.readOthers = false;
        node.join().then((_) async {
          for (var i = 0; i < spikeInt('SPIKE_WRITES'); i++) {
            await node.writeEntry();
          }
          // SPIKE_SCAN=<code> acts as if that code had been scanned.
          final scan = spikeOpt('SPIKE_SCAN');
          if (scan.isNotEmpty) await node.link.onScanned(scan);
          // SPIKE_EVERY=<s> with SPIKE_COUNT=<n> writes one entry every s
          // seconds, n times.
          final every = spikeInt('SPIKE_EVERY');
          for (var i = 0; every > 0 && i < spikeInt('SPIKE_COUNT'); i++) {
            await Future<void>.delayed(Duration(seconds: every));
            await node.writeEntry();
          }
          // SPIKE_TIMED=1,16,64 waits for another device's log, then runs a
          // timed read of it with each window in turn.
          final timed = spikeOpt('SPIKE_TIMED');
          if (timed.isNotEmpty) {
            final logs = node.logs!;
            String? other;
            while ((other = logs.known
                        .where((h) => h != logs.own.key.hex)
                        .firstOrNull) ==
                    null ||
                (logs.cores[other]?.length ?? 0) == 0) {
              await Future<void>.delayed(const Duration(seconds: 1));
            }
            await Future<void>.delayed(const Duration(seconds: 3));
            for (final w in timed.split(',')) {
              await node.bench!.timedRead(
                other!,
                logs.cores[other]!,
                int.parse(w),
              );
            }
            node.log('timed reads done');
          }
          // SPIKE_BENCH writes both bulk sets, then times a read of the own
          // log (local only; the real measurement needs a second device).
          if (spikeFlag('SPIKE_BENCH')) {
            final b = node.bench!;
            await b.writeBatches();
            await b.writeSingles();
            final own = node.logs!.own;
            await b.timedRead(own.key.hex, own, 64);
          }
        });
      }
    });
  }

  Future<void> _linkSelfTest() async {
    node.generateKey();
    final keyText = KeyPayload(node.key!).encode();
    node.log(
      'key QR reads back ${await qrRoundTrip(keyText) == keyText ? 'ok' : 'WRONG'}',
    );
    final link = await node.link.showLinkCode();
    if (link == null) return;
    node.log(
      'link QR reads back ${await qrRoundTrip(link) == link ? 'ok' : 'WRONG'}',
    );
    node.key = null;
  }

  void _showQr(String title, String data) => showDialog<void>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 260, height: 260, child: qrCode(data)),
    ),
  );

  Future<void> _scan() async {
    final text = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => ScanPage(log: node.log)),
    );
    if (text != null) await node.link.onScanned(text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('CoinBree spike')),
    body: ListenableBuilder(
      listenable: node,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: keyField,
              decoration: const InputDecoration(labelText: 'Sync key'),
              onSubmitted: node.setKey,
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  onPressed: () {
                    node.generateKey();
                    keyField.text = node.key!.text;
                  },
                  child: const Text('Generate'),
                ),
                FilledButton(
                  onPressed: () {
                    if (node.key == null) node.setKey(keyField.text);
                    node.join();
                  },
                  child: const Text('Join'),
                ),
                const Text('Silent'),
                Switch(value: node.silent, onChanged: node.setSilent),
                Text('Accepted: ${node.accepted.length}'),
                OutlinedButton(
                  onPressed: node.key == null
                      ? null
                      : () => _showQr('Key', KeyPayload(node.key!).encode()),
                  child: const Text('Show key QR'),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final code = await node.link.showLinkCode();
                    if (code != null) _showQr('Link code', code);
                  },
                  child: const Text('Show link code'),
                ),
                if (Platform.isAndroid || Platform.isIOS)
                  OutlinedButton(onPressed: _scan, child: const Text('Scan')),
                OutlinedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => PlatformChecksPage(log: node.log),
                    ),
                  ),
                  child: const Text('Platform checks'),
                ),
                FilledButton(
                  onPressed: node.writeEntry,
                  child: const Text('Write entry'),
                ),
                TextButton(
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: node.lines.join('\n')),
                  ),
                  child: const Text('Copy'),
                ),
              ],
            ),
            if (node.bench case final bench?)
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: bench.writeBatches,
                    child: const Text('Write 40 x 500'),
                  ),
                  OutlinedButton(
                    onPressed: bench.writeSingles,
                    child: const Text('Write 5,000 singles'),
                  ),
                  const Text('Window'),
                  DropdownButton<int>(
                    value: window,
                    items: [
                      for (final w in const [1, 16, 64, 256])
                        DropdownMenuItem(value: w, child: Text('$w')),
                    ],
                    onChanged: (w) => setState(() => window = w!),
                  ),
                  DropdownButton<String>(
                    hint: const Text('Log to read'),
                    value: readLog,
                    items: [
                      for (final hex in node.logs!.known)
                        if (hex != node.logs!.own.key.hex)
                          DropdownMenuItem(
                            value: hex,
                            child: Text(SpikeLogs.short(hex)),
                          ),
                    ],
                    onChanged: (h) => setState(() => readLog = h),
                  ),
                  FilledButton(
                    onPressed: readLog == null
                        ? null
                        : () => bench.timedRead(
                            readLog!,
                            node.logs!.cores[readLog]!,
                            window,
                          ),
                    child: const Text('Timed read'),
                  ),
                  Text(bench.progress),
                ],
              ),
            if (node.logs case final logs?)
              for (final hex in logs.known)
                Text(
                  'log ${SpikeLogs.short(hex)}  length '
                  '${logs.cores[hex]?.length ?? '?'}  read ${logs.cursors[hex] ?? 0}',
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
            Expanded(
              child: ListView(
                children: [
                  for (final l in node.lines)
                    Text(l, style: const TextStyle(fontFamily: 'monospace')),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
