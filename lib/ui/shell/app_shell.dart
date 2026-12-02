import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../security/lock_controller.dart';
import '../app_scope.dart';
import '../entry/entry_sheet.dart';
import '../home/home_screen.dart';
import '../insights/insights_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/transactions_screen.dart';

/// Below this width the destinations sit in a bottom bar, above it in a rail.
const railWidth = 600.0;

const _destinations = [
  (label: 'Home', icon: Icons.home_outlined),
  (label: 'Transactions', icon: Icons.receipt_long_outlined),
  (label: 'Insights', icon: Icons.insights_outlined),
  (label: 'Settings', icon: Icons.settings_outlined),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _NewEntryIntent extends Intent {
  const _NewEntryIntent();
}

class _AppShellState extends State<AppShell> {
  var _index = 0;
  var _entryOpen = false;

  /// Hidden while the user scrolls down a list, back when they scroll up.
  var _addShown = true;
  final _keys = FocusNode(debugLabel: 'shell keys');
  late final LockController _lock;

  @override
  void initState() {
    super.initState();
    _lock = AppScope.read(context).lock;
    _lock.addListener(_lockChanged);
  }

  @override
  void dispose() {
    _lock.removeListener(_lockChanged);
    _keys.dispose();
    super.dispose();
  }

  /// A shell built while the app was locked could not take the focus its
  /// shortcuts need: it takes it when the lock opens, unless a sheet or a
  /// dialog is in front or something in the shell has it already.
  void _lockChanged() {
    if (_lock.locked) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lock.locked || _keys.hasFocus) return;
      if (ModalRoute.of(context)?.isCurrent ?? true) _keys.requestFocus();
    });
  }

  Future<void> _newEntry(BuildContext context) async {
    if (_entryOpen) return;
    _entryOpen = true;
    try {
      await showEntrySheet(context);
    } finally {
      _entryOpen = false;
    }
  }

  void _go(int i) => setState(() {
    _index = i;
    _addShown = true;
  });

  bool _scrolled(UserScrollNotification n) {
    final shown = switch (n.direction) {
      ScrollDirection.reverse => false,
      ScrollDirection.forward => true,
      ScrollDirection.idle =>
        n.metrics.pixels <= n.metrics.minScrollExtent ? true : _addShown,
    };
    if (shown != _addShown) setState(() => _addShown = shown);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    // Ctrl+N, or Cmd+N on macOS, opens the entry sheet. Keys pressed inside
    // an open sheet or dialog never reach these shortcuts.
    return Shortcuts(
      shortcuts: {
        SingleActivator(LogicalKeyboardKey.keyN, meta: mac, control: !mac):
            const _NewEntryIntent(),
      },
      child: Actions(
        actions: {
          _NewEntryIntent: CallbackAction<_NewEntryIntent>(
            onInvoke: (_) => _newEntry(context),
          ),
        },
        child: Focus(
          focusNode: _keys,
          autofocus: true,
          child: _layout(context),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context) {
    final stack = IndexedStack(
      index: _index,
      children: const [
        HomeScreen(),
        TransactionsScreen(),
        InsightsScreen(),
        SettingsScreen(),
      ],
    );
    final body = NotificationListener<UserScrollNotification>(
      onNotification: _scrolled,
      child: stack,
    );
    // Only where transactions are listed: on Insights and Settings it
    // covered content. Ctrl+N (Cmd+N) still opens the sheet anywhere.
    final add = _index > 1
        ? null
        : AnimatedScale(
            scale: _addShown ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: FloatingActionButton(
              tooltip: 'Add',
              onPressed: () => _newEntry(context),
              child: const Icon(Icons.add),
            ),
          );
    if (MediaQuery.sizeOf(context).width < railWidth) {
      return Scaffold(
        body: body,
        floatingActionButton: add,
        // Four labels share a phone's width: with a large system text size
        // "Transactions" wrapped onto two lines and pushed its item out of
        // line. The bar's labels keep their normal size (there is no room to
        // grow on a phone, and the icons carry the meaning); everything else
        // on screen follows the text size in full.
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.0,
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _go,
            destinations: [
              for (final d in _destinations)
                NavigationDestination(icon: Icon(d.icon), label: d.label),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      floatingActionButton: add,
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: _go,
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final d in _destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  label: Text(d.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ],
      ),
    );
  }
}
