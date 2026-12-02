import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../version.dart';

/// Shown as text only: no link, so the app itself still contacts nothing.
const repositoryAddress = 'https://github.com/andrewloable/CoinBree';

/// The version, what CoinBree does with data, and the licences of what it
/// ships (Flutter gathers those of every bundled package).
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  Future<void> _licences(BuildContext context) async {
    final mit = await rootBundle.loadString('LICENSE');
    if (!context.mounted) return;
    showLicensePage(
      context: context,
      applicationName: 'CoinBree',
      applicationVersion: appVersion,
      applicationLegalese: mit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Image(
            image: AssetImage('branding/png/mark.png'),
            height: 96,
            excludeFromSemantics: true,
          ),
          const SizedBox(height: 16),
          Text(
            'CoinBree',
            textAlign: TextAlign.center,
            style: text.headlineSmall,
          ),
          Text('Version $appVersion', textAlign: TextAlign.center),
          const SizedBox(height: 24),
          const Text(
            'CoinBree collects nothing. There is no analytics, no telemetry, '
            'no update check and no server. Your records are encrypted on each '
            'device and travel only between your own devices.',
          ),
          const SizedBox(height: 24),
          Center(
            child: OutlinedButton(
              onPressed: () => _licences(context),
              child: const Text('Open source licences'),
            ),
          ),
          const SizedBox(height: 24),
          // Tall enough to press on to select, with a button that copies
          // it. Nothing here opens it: the app contacts nothing.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: const SelectableText(
                    repositoryAddress,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy address',
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(
                    const ClipboardData(text: repositoryAddress),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Address copied')),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
