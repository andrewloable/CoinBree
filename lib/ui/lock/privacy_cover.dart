import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../security/lock_controller.dart';

const privacyCoverKey = Key('privacy-cover');

/// Covers the app the moment it stops being active, so the app switcher's
/// snapshot and a desktop window preview show only the mark, and tells the
/// lock controller when the app left and came back. Nothing is covered
/// with the lock off.
class PrivacyCover extends StatefulWidget {
  const PrivacyCover({super.key, required this.lock, required this.child});

  final LockController lock;
  final Widget child;

  @override
  State<PrivacyCover> createState() => _PrivacyCoverState();
}

class _PrivacyCoverState extends State<PrivacyCover>
    with WidgetsBindingObserver {
  var _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_back());
      return;
    }
    if (widget.lock.mode == LockMode.off) return;
    widget.lock.onBackground();
    if (_covered) return;
    setState(() => _covered = true);
    // Frames are off once hidden or paused: draw the cover anyway, for the
    // snapshot the system takes.
    SchedulerBinding.instance.scheduleForcedFrame();
  }

  /// The controller decides first, so a lock is in place before the cover
  /// goes.
  Future<void> _back() async {
    await widget.lock.onForeground();
    if (mounted && _covered) setState(() => _covered = false);
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_covered)
        ColoredBox(
          key: privacyCoverKey,
          color: Theme.of(context).colorScheme.surface,
          child: const Center(
            child: Image(
              image: AssetImage('branding/png/mark.png'),
              height: 96,
              excludeFromSemantics: true,
            ),
          ),
        ),
    ],
  );
}
