import 'package:material_ui/material_ui.dart';

import '../../security/lock_controller.dart';
import 'lock_screen.dart';

/// Hides the whole app while it is locked. The app stays mounted underneath,
/// so a half-typed entry survives, but nothing of it is painted, touchable,
/// focusable or in the accessibility tree. It sits in MaterialApp.builder, so
/// dialogs and sheets are covered as well.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.lock, required this.child});

  final LockController lock;
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  var _erased = false;
  var _wasLocked = false;
  FocusNode? _focusBefore;

  @override
  void initState() {
    super.initState();
    _wasLocked = widget.lock.locked;
    widget.lock.addListener(_lockChanged);
  }

  @override
  void didUpdateWidget(LockGate old) {
    super.didUpdateWidget(old);
    if (old.lock != widget.lock) {
      old.lock.removeListener(_lockChanged);
      widget.lock.addListener(_lockChanged);
    }
  }

  @override
  void dispose() {
    widget.lock.removeListener(_lockChanged);
    super.dispose();
  }

  /// ExcludeFocus drops the app's focus while locked; it goes back where it
  /// was once the lock opens. Called before the rebuild, so the focus is
  /// still the app's.
  void _lockChanged() {
    final locked = widget.lock.locked;
    if (locked == _wasLocked) return;
    _wasLocked = locked;
    if (locked) {
      _focusBefore = FocusManager.instance.primaryFocus;
      return;
    }
    final node = _focusBefore;
    _focusBefore = null;
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (node.context?.mounted ?? false) node.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_erased) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'CoinBree was erased on this device. Close it and open it again.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: widget.lock,
      builder: (context, app) {
        final locked = widget.lock.locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: locked,
              child: TickerMode(
                enabled: !locked,
                child: ExcludeSemantics(
                  excluding: locked,
                  child: IgnorePointer(
                    ignoring: locked,
                    child: ExcludeFocus(excluding: locked, child: app!),
                  ),
                ),
              ),
            ),
            // Its own navigator, for the forgot-password dialogs: the app's
            // navigator is the hidden one.
            if (locked)
              HeroControllerScope.none(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => LockScreen(
                      lock: widget.lock,
                      onErased: () => setState(() => _erased = true),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      child: widget.child,
    );
  }
}
