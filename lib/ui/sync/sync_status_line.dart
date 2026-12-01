import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../sync/sync_status.dart';
import '../app_scope.dart';
import 'sync_screen.dart';

/// Whether this device's devices are in step, on Home. A device that is not
/// linked shows nothing: there is no sync switch to draw attention to.
class SyncStatusLine extends StatelessWidget {
  const SyncStatusLine({super.key, required this.status});

  final ValueListenable<SyncStatus> status;

  static IconData _icon(SyncState s) => switch (s) {
    SyncState.inSync => Icons.check_circle_outline,
    SyncState.searching || SyncState.starting => Icons.search,
    SyncState.offline => Icons.cloud_off_outlined,
    SyncState.receiving => Icons.download_outlined,
    SyncState.updateNeeded => Icons.warning_amber_outlined,
    SyncState.notLinked => Icons.sync_disabled,
  };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SyncStatus>(
    valueListenable: status,
    builder: (context, s, _) {
      if (s.state == SyncState.notLinked) return const SizedBox.shrink();
      final error = Theme.of(context).colorScheme.error;
      final text = statusText(s);
      final warning = warningText(s);
      return Semantics(
        button: true,
        label: text,
        excludeSemantics: true,
        child: InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => AppScope(
                services: AppScope.of(context),
                child: const SyncScreen(),
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      _icon(s.state),
                      size: 20,
                      color: s.state == SyncState.updateNeeded ? error : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(text)),
                  ],
                ),
                if (s.state == SyncState.receiving && s.total > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(
                      value: s.applied / s.total,
                      minHeight: 2,
                    ),
                  ),
                if (warning != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(warning, style: TextStyle(color: error)),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
