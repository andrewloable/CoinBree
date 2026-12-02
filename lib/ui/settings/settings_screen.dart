import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings_store.dart';
import '../../security/backup_exclusion.dart';
import '../../sync/sync_status.dart';
import '../../version.dart';
import '../app_scope.dart';
import '../sync/sync_screen.dart';
import 'about_screen.dart';
import 'accounts_screen.dart';
import 'categories_screen.dart';
import 'currencies_screen.dart';
import 'export_screen.dart';
import 'import_screen.dart';
import 'lock_settings_screen.dart';
import '../widgets/fit_segments.dart';

bool get _desktop => switch (defaultTargetPlatform) {
  TargetPlatform.macOS ||
  TargetPlatform.windows ||
  TargetPlatform.linux => true,
  _ => false,
};

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    // As wide as the words: the + button floats over the row's empty end.
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall!
            .copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
  );

  static void _push(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          _heading(context, 'Your data'),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Accounts'),
            onTap: () => _push(context, const AccountsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.label_outline),
            title: const Text('Categories'),
            onTap: () => _push(context, const CategoriesScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Import from PocketMoney'),
            onTap: () => _push(context, const ImportScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.currency_exchange),
            title: const Text('Currencies and rates'),
            onTap: () => _push(context, const CurrenciesScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt_outlined),
            title: const Text('Backup and export'),
            onTap: () => _push(context, const ExportScreen()),
          ),
          _heading(context, 'Sync'),
          ValueListenableBuilder<SyncStatus>(
            valueListenable: s.engine.status,
            builder: (context, status, _) => ListTile(
              leading: const Icon(Icons.devices_outlined),
              title: const Text('Your devices'),
              subtitle: Text(
                status.state == SyncState.notLinked
                    ? 'This device is not linked to any other.'
                    : statusText(status),
              ),
              onTap: () => _push(context, const SyncScreen()),
            ),
          ),
          if (_desktop)
            StreamBuilder<String?>(
              stream: s.settings.watch('keep_running'),
              builder: (context, snap) => SwitchListTile(
                secondary: const Icon(Icons.desktop_mac_outlined),
                title: const Text(
                  'Keep running in the menu bar when the window is closed',
                ),
                subtitle: const Text(
                  'Lets your other devices sync with this one while it is on.',
                ),
                value: snap.data != 'false',
                onChanged: s.settings.setKeepRunning,
              ),
            ),
          _heading(context, 'Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: StreamBuilder(
              stream: s.settings.watchTheme(),
              builder: (context, snap) => FitSegments(
                child: SegmentedButton<AppTheme>(
                  segments: const [
                    ButtonSegment(
                      value: AppTheme.system,
                      label: Text('System'),
                    ),
                    ButtonSegment(value: AppTheme.light, label: Text('Light')),
                    ButtonSegment(value: AppTheme.dark, label: Text('Dark')),
                  ],
                  selected: {snap.data ?? AppTheme.system},
                  onSelectionChanged: (t) => s.settings.setTheme(t.single),
                ),
              ),
            ),
          ),
          _heading(context, 'Privacy'),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Stored encrypted on this device'),
            subtitle: Text(
              s.secretsInFile
                  ? 'This desktop has no keyring service, so CoinBree keeps '
                        'its keys in a file beside the data, readable only by '
                        'you. The encryption then protects only against '
                        'someone who copies the database alone.'
                  : "The database is encrypted with a key kept in this "
                        "device's secure storage.",
            ),
          ),
          _BackupTile(folder: s.folder),
          ListenableBuilder(
            listenable: s.lock,
            builder: (context, _) => ListTile(
              leading: const Icon(Icons.lock_clock_outlined),
              title: const Text('App lock'),
              subtitle: Text(lockStateText(s.lock)),
              onTap: () => _push(context, const LockSettingsScreen()),
            ),
          ),
          _heading(context, 'About'),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About CoinBree'),
            subtitle: const Text(
              'Version $appVersion. Collects nothing: no analytics, no ads, '
              'no server.',
            ),
            onTap: () => _push(context, const AboutScreen()),
          ),
        ],
      ),
    );
  }
}

/// What is true about device backups here. On iOS the system is asked.
class _BackupTile extends StatelessWidget {
  const _BackupTile({required this.folder});
  final String folder;

  Future<bool> _excluded() async {
    try {
      return await isExcludedFromBackup(folder) ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    const title = Text('Kept out of device backups');
    const icon = Icon(Icons.backup_outlined);
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return const ListTile(
          leading: icon,
          title: title,
          subtitle: Text(
            "CoinBree's data is left out of Google backups and device "
            'transfers.',
          ),
        );
      case TargetPlatform.iOS:
        return FutureBuilder(
          future: _excluded(),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const ListTile(leading: icon, title: title);
            }
            return ListTile(
              leading: icon,
              title: title,
              subtitle: snap.data!
                  ? const Text(
                      "CoinBree's data is left out of iCloud and computer "
                      'backups.',
                    )
                  : Text(
                      "Warning: this device may include CoinBree's data in "
                      'backups.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
            );
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
