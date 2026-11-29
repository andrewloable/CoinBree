import 'package:material_ui/material_ui.dart';

import '../startup.dart';

/// Says in plain words why CoinBree could not start. Offers no action that
/// changes or deletes anything.
class StartFailureScreen extends StatelessWidget {
  const StartFailureScreen({super.key, required this.problem});

  final StartProblem problem;

  static String message(StartProblem p) => switch (p) {
    StartProblem.notEncrypted =>
      'This copy of CoinBree was built without encryption and will not store '
          'data. Install an official build.',
    StartProblem.keyMissing =>
      "CoinBree's data on this device can no longer be opened because its "
          "key is gone. Erase CoinBree's data on this device and link it again "
          'from another device.',
    StartProblem.keyWrong =>
      "CoinBree's data on this device could not be opened with the stored "
          'key. Nothing has been changed.',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('CoinBree', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            Text(message(problem), textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
