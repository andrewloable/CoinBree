// ponytail: the 0.5.x-compatible bridge of window_manager 0.7.1 and
// tray_manager 0.9.0 (their legacy.dart), deprecated but working; move to the
// nativeapi Window and TrayIcon API when a release removes the bridge.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

import '../../data/close_behaviour.dart';
import '../../startup.dart';
import '../../sync/sync_status.dart';
import '../app_scope.dart';

/// On a Mac, a linked CoinBree keeps running in the menu bar when its window
/// is closed, so the user's other devices can sync with it. Elsewhere, and on
/// an unlinked Mac, closing quits as usual. Proven by hand on a Mac: the
/// window and tray plugins do not run in unit tests.
class HomeBase extends StatefulWidget {
  const HomeBase({super.key, required this.child});
  final Widget child;

  /// Off in widget tests (flutter test sets FLUTTER_TEST), where the window
  /// and tray plugins do not exist.
  static bool get active =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.macOS &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<HomeBase> createState() => _HomeBaseState();
}

class _HomeBaseState extends State<HomeBase> with WindowListener, TrayListener {
  late AppServices _s;
  StreamSubscription<String?>? _keepRunning;
  var _trayShown = false;
  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!HomeBase.active || _started) return;
    _started = true;
    _s = AppScope.of(context);
    unawaited(_start());
  }

  Future<void> _start() async {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    trayManager.addListener(this);
    _s.engine.status.addListener(_refreshTray);
    _keepRunning = _s.settings
        .watch('keep_running')
        .listen((_) => _refreshTray());
    _refreshTray();
  }

  bool get _linked => _s.engine.status.value.state != SyncState.notLinked;

  /// The icon is there only while closing could hide the window.
  Future<void> _refreshTray() async {
    final show = _linked && await _s.settings.keepRunning();
    if (show && !_trayShown) {
      _trayShown = true;
      await trayManager.setIcon('branding/png/mark.png');
      await trayManager.setToolTip('CoinBree');
    } else if (!show && _trayShown) {
      _trayShown = false;
      await trayManager.destroy();
      return;
    }
    if (_trayShown) {
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'open', label: 'Open CoinBree'),
            MenuItem(
              key: 'status',
              label: statusText(_s.engine.status.value),
              disabled: true,
            ),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: 'Quit CoinBree'),
          ],
        ),
      );
    }
  }

  Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _quit() async {
    await _s.engine.stop();
    if (_trayShown) await trayManager.destroy();
    await windowManager.destroy();
    exit(0);
  }

  @override
  void onWindowClose() => unawaited(_onClose());

  Future<void> _onClose() async {
    final action = decideOnClose(
      isDesktop: true,
      linked: _linked,
      keepRunning: await _s.settings.keepRunning(),
      explained: await _s.settings.closeExplained(),
      // ponytail: macOS only today; Windows and Linux are wired in Phase 7
      // with desktopHasTray.
      hasTray: true,
    );
    switch (action) {
      case CloseAction.quit:
        await _quit();
      case CloseAction.hide:
        await windowManager.hide();
      case CloseAction.hideAndSay:
        if (!mounted) return;
        // No tray to find it in: said every time, before the window goes.
        await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
            content: const Text(
              'CoinBree is still running. Open it again to see it.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(d),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        await windowManager.hide();
      case CloseAction.explainThenHide:
        if (!mounted) return;
        final quit = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('CoinBree keeps running'),
            content: const Text(
              'Closing the window keeps CoinBree in the menu bar so your '
              'other devices can sync with this one. Quit it from the menu '
              'bar icon, or turn this off in Settings.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(d, true),
                child: const Text('Quit instead'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        await _s.settings.setCloseExplained();
        if (quit == true) {
          await _quit();
        } else {
          await windowManager.hide();
        }
    }
  }

  @override
  void onTrayIconMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        unawaited(_show());
      case 'quit':
        unawaited(_quit());
    }
  }

  @override
  void dispose() {
    if (_started) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
      _s.engine.status.removeListener(_refreshTray);
      unawaited(_keepRunning?.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
