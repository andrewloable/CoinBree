import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../sync/device_registry.dart';
import '../../sync/sync_status.dart';
import '../app_scope.dart';
import '../lock/confirm_unlock.dart';
import 'add_device_screen.dart';
import 'link_device_screen.dart';

const howSyncWorks = [
  'Two devices sync only while both have CoinBree open and are online.',
  'Anyone who has your sync key can read and change your data.',
  'Your other devices are your backup: if you lose every device, the data '
      'is gone.',
];

/// When a device was last seen, in words.
String seenText(int? seenMs, int nowMs) {
  if (seenMs == null) return 'Not seen yet';
  final ago = Duration(milliseconds: nowMs - seenMs);
  if (ago.inMinutes < 1) return 'Seen just now';
  if (ago.inMinutes < 60) {
    return 'Seen ${ago.inMinutes} minute${ago.inMinutes == 1 ? '' : 's'} ago';
  }
  if (ago.inHours < 24) {
    return 'Seen ${ago.inHours} hour${ago.inHours == 1 ? '' : 's'} ago';
  }
  if (ago.inHours < 48) return 'Seen yesterday';
  final d = DateTime.fromMillisecondsSinceEpoch(seenMs);
  return 'Seen ${DateFormat.yMMMd().format(d)}';
}

String _platformName(String p) => switch (p) {
  'android' => 'Android',
  'ios' => 'iPhone or iPad',
  'macos' => 'Mac',
  'windows' => 'Windows',
  'linux' => 'Linux',
  _ => '',
};

/// Whether this device is in step with the others, the devices it knows,
/// adding a device, and a new key for a lost one. There is no way to remove
/// a device: dropping its log could drop the only copy of what it wrote.
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key, this.scan, this.nowMs});

  /// Replaces the camera scanner in tests.
  final ScanForLink? scan;
  final int Function()? nowMs;

  /// Showing the sync key asks for an unlock first.
  Future<void> _addDevice(BuildContext context) async {
    if (!await confirmUnlock(context, reason: 'Show your sync key') ||
        !context.mounted) {
      return;
    }
    _openAddDevice(context);
  }

  void _openAddDevice(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AppScope(
        services: AppScope.of(context),
        child: AddDeviceScreen(scan: scan),
      ),
    ),
  );

  void _linkDevice(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<bool>(
      builder: (_) => AppScope(
        services: AppScope.of(context),
        child: LinkDeviceScreen(scan: scan),
      ),
    ),
  );

  Future<void> _newKey(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        content: const Text(
          'This cuts off every other device. You will have to link each of '
          'them again. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Create a new key'),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    if (!await confirmUnlock(context, reason: 'Create a new sync key') ||
        !context.mounted) {
      return;
    }
    await AppScope.of(context).engine.createNewKey();
    if (context.mounted) _openAddDevice(context);
  }

  static Widget _hint(String text) => Builder(
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Sync')),
      body: ValueListenableBuilder<SyncStatus>(
        valueListenable: s.engine.status,
        builder: (context, status, _) {
          if (status.state == SyncState.notLinked) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Icon(
                  Icons.devices_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 8),
                Text(
                  'Use CoinBree on more than one device',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'This device is not linked to any other.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                for (final line in howSyncWorks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2, right: 8),
                          child: Icon(Icons.info_outline, size: 18),
                        ),
                        Expanded(child: Text(line)),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => _addDevice(context),
                  child: const Text('Add a device'),
                ),
                _hint('Use this on the device that already has your records.'),
                OutlinedButton(
                  onPressed: () => _linkDevice(context),
                  child: const Text('Link this device to another'),
                ),
                _hint('Use this on a new device.'),
              ],
            );
          }
          final warning = warningText(status);
          final heading = Theme.of(context).textTheme.titleSmall;
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              ListTile(title: Text(statusText(status))),
              if (warning != null)
                ListTile(
                  leading: const Icon(Icons.warning_amber_outlined),
                  title: Text(warning),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text('Your devices', style: heading),
              ),
              _DeviceList(
                selfId: s.engine.deviceId,
                nowMs: nowMs ?? () => DateTime.now().millisecondsSinceEpoch,
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: () => _addDevice(context),
                  child: const Text('Add a device'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text('How sync works', style: heading),
              ),
              for (final line in howSyncWorks)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(line),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text('Lost a device?', style: heading),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: TextButton(
                    onPressed: () => _newKey(context),
                    child: const Text('Create a new sync key'),
                  ),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: TextButton(
                    onPressed: () => _linkDevice(context),
                    child: const Text('Link this device to another set'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DeviceList extends StatelessWidget {
  const _DeviceList({required this.selfId, required this.nowMs});
  final String? selfId;
  final int Function() nowMs;

  Future<void> _rename(BuildContext context, String id, String name) async {
    final controller = TextEditingController(text: name);
    final devices = AppScope.of(context).devices;
    final newName = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Name this device'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName == null || newName.trim().isEmpty) return;
    await devices.renameSelf(id, newName);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<DeviceView>>(
    stream: AppScope.of(context).devices.watch(selfId: selfId),
    builder: (context, snap) => Column(
      children: [
        for (final d in snap.data ?? const <DeviceView>[])
          d.isThisDevice
              ? ListTile(
                  title: Text(d.name),
                  subtitle: const Text('This device'),
                  trailing: IconButton(
                    tooltip: 'Rename this device',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _rename(context, d.id, d.name),
                  ),
                )
              : ListTile(
                  title: Text(d.name),
                  subtitle: Text(
                    [
                      if (_platformName(d.platform).isNotEmpty)
                        _platformName(d.platform),
                      seenText(d.lastSeenMs, nowMs()),
                    ].join(' · '),
                  ),
                ),
      ],
    ),
  );
}
