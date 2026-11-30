import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../startup.dart';
import 'app.dart';
import 'start_failure_screen.dart';

/// Draws something at once while start-up opens the keychain and the
/// database, then shows the app or the failure screen.
class StartGate extends StatefulWidget {
  const StartGate({super.key, required this.start});

  final Future<AppServices> start;

  @override
  State<StartGate> createState() => _StartGateState();
}

class _StartGateState extends State<StartGate> {
  AppServices? _services;
  StartProblem? _problem;
  var _slow = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // A keychain prompt can hold start-up until it is answered.
    _timer = Timer(
      const Duration(seconds: 5),
      () => setState(() => _slow = true),
    );
    widget.start.then(
      (s) => _done(() => _services = s),
      onError: (Object e) {
        if (e is StartFailure) {
          _done(() => _problem = e.problem);
        } else {
          throw e;
        }
      },
    );
  }

  void _done(void Function() set) {
    _timer?.cancel();
    if (mounted) setState(set);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _services;
    if (s != null) return CoinBreeApp(services: s);
    final p = _problem;
    return MaterialApp(
      title: 'CoinBree',
      theme: lightTheme,
      darkTheme: darkTheme,
      home: p != null
          ? StartFailureScreen(problem: p)
          : Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Image(
                        image: AssetImage('branding/png/mark.png'),
                        height: 96,
                      ),
                      const SizedBox(height: 16),
                      const Text('Opening CoinBree...'),
                      if (_slow) ...[
                        const SizedBox(height: 16),
                        const Text(
                          'If your computer asks whether CoinBree may use its '
                          'key, allow it.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
