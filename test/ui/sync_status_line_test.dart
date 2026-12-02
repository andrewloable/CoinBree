import 'dart:math';

import 'package:coinbree/startup.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:coinbree/ui/app_scope.dart';
import 'package:coinbree/ui/sync/sync_status_line.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_app.dart';

SyncStatus status(
  SyncState state, {
  int devices = 0,
  int applied = 0,
  int total = 0,
  bool clockWarning = false,
}) => SyncStatus(
  state: state,
  devices: devices,
  applied: applied,
  total: total,
  clockWarning: clockWarning,
  undecryptable: 0,
);

void main() {
  late ValueNotifier<SyncStatus> live;

  setUp(() => live = ValueNotifier(status(SyncState.notLinked)));

  Future<void> show(WidgetTester tester, SyncStatus s) async {
    live.value = s;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SyncStatusLine(status: live),
              const Text('Total'),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('an unlinked device shows nothing', (tester) async {
    await show(tester, status(SyncState.notLinked));
    expect(tester.getSize(find.byType(SyncStatusLine)).height, 0);
    expect(
      find.descendant(
        of: find.byType(SyncStatusLine),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
  });

  testWidgets('in sync, searching and offline', (tester) async {
    await show(tester, status(SyncState.inSync, devices: 2));
    expect(find.text('In sync with 2 devices'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    await show(tester, status(SyncState.searching));
    expect(find.text('Looking for your devices'), findsOneWidget);
    await show(tester, status(SyncState.offline));
    expect(
      find.text('Offline. Changes are saved here and will sync later.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
  });

  testWidgets('receiving shows the numbers and a progress bar', (tester) async {
    await show(
      tester,
      status(SyncState.receiving, devices: 1, applied: 1240, total: 5000),
    );
    expect(find.text('Receiving 1,240 of 5,000'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(0.248, 1e-9));
  });

  testWidgets('update needed is shown as a problem', (tester) async {
    await show(tester, status(SyncState.updateNeeded));
    expect(
      find.text('Update CoinBree on this device to keep syncing.'),
      findsOneWidget,
    );
    final icon = tester.widget<Icon>(find.byIcon(Icons.warning_amber_outlined));
    final context = tester.element(find.byType(SyncStatusLine));
    expect(icon.color, Theme.of(context).colorScheme.error);
  });

  testWidgets('a clock warning is shown under the line', (tester) async {
    await show(
      tester,
      status(SyncState.inSync, devices: 1, clockWarning: true),
    );
    expect(
      find.text(
        'One of your devices has its clock set far ahead. Its changes may '
        'replace newer ones.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the line changes when the status changes', (tester) async {
    await show(tester, status(SyncState.searching));
    live.value = status(SyncState.inSync, devices: 1);
    await tester.pump();
    expect(find.text('In sync with 1 device'), findsOneWidget);
    expect(find.text('Looking for your devices'), findsNothing);
  });

  testWidgets('the line has the semantic label of its text', (tester) async {
    await show(tester, status(SyncState.inSync, devices: 2));
    expect(find.bySemanticsLabel('In sync with 2 devices'), findsOneWidget);
  });

  group('in the app', () {
    late AppServices s;

    Future<void> linked(WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      s = (await tester.runAsync(testServices))!;
      await tester.runAsync(() => s.engine.link(SyncKey.generate(Random(1))));
    }

    Future<void> close(WidgetTester tester) async {
      await tester.runAsync(() => s.engine.stop());
      await settle(tester);
      await closeApp(tester, s);
    }

    testWidgets('tapping it opens the Sync screen', (tester) async {
      await linked(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: AppScope(
            services: s,
            child: Scaffold(body: SyncStatusLine(status: s.engine.status)),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.byType(SyncStatusLine));
      await settle(tester);
      expect(find.widgetWithText(AppBar, 'Sync'), findsOneWidget);
      await close(tester);
    });

    testWidgets('Home shows the line above Total on a linked device', (
      tester,
    ) async {
      await linked(tester);
      await tester.pumpWidget(testApp(s));
      await settle(tester);
      expect(find.text('Looking for your devices'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Looking for your devices')).dy,
        lessThan(tester.getTopLeft(find.textContaining('Total ·')).dy),
      );
      await close(tester);
    });
  });
}
