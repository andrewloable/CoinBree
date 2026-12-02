import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:coinbree/sync/qr_payload.dart';
import 'package:coinbree/ui/sync/qr_scanner_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// [text] as a brightness frame, as in test/sync/qr_decode_test.dart.
ScanFrame qrFrame(String text, {int scale = 4}) {
  final image = QrImage(
    QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.L),
  );
  final size = (image.moduleCount + 8) * scale;
  final luma = Uint8List(size * size)..fillRange(0, size * size, 255);
  for (var y = 0; y < image.moduleCount; y++) {
    for (var x = 0; x < image.moduleCount; x++) {
      if (!image.isDark(y, x)) continue;
      for (var dy = 0; dy < scale; dy++) {
        final row = ((y + 4) * scale + dy) * size;
        luma.fillRange(row + (x + 4) * scale, row + (x + 5) * scale, 0);
      }
    }
  }
  return ScanFrame(luma, size, size);
}

ScanFrame blank() =>
    ScanFrame(Uint8List(100 * 100)..fillRange(0, 10000, 255), 100, 100);

const keyText = 'coinbree:k1:000G40R40M30E209185GR38E1W73';

void main() {
  late StreamController<ScanFrame> frames;
  late List<Object?> popped;

  setUp(() {
    frames = StreamController<ScanFrame>();
    popped = [];
  });
  // Not awaited: close() waits for a listener, and some tests never listen.
  tearDown(() => unawaited(frames.close()));

  /// A host page that opens the scanner and records what it pops with.
  Future<void> open(
    WidgetTester tester, {
    Stream<ScanFrame> Function()? source,
    Future<String?> Function(ScanFrame)? decode,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => popped.add(
              await showQrScanner(
                context,
                title: 'Scan the code',
                hint: 'Point the camera at the code on the other device.',
                frames: source ?? () => frames.stream,
                decode: decode,
                minInterval: Duration.zero,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> feed(WidgetTester tester, ScanFrame f) async {
    await tester.runAsync(() async {
      frames.add(f);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('a frame with a key code pops with the payload', (tester) async {
    await open(tester);
    await feed(tester, qrFrame(keyText));
    final p = popped.single! as KeyPayload;
    expect(p.key.bytes, List.generate(16, (i) => i));
  });

  testWidgets('a frame with a link code pops with the payload', (tester) async {
    await open(tester);
    final text = LinkPayload(
      Uint8List.fromList(List.generate(16, (i) => i)),
      Uint8List.fromList(List.generate(32, (i) => 255 - i)),
    ).encode();
    await feed(tester, qrFrame(text));
    expect(popped.single, isA<LinkPayload>());
  });

  testWidgets('frames without a code keep scanning, and the hint is shown', (
    tester,
  ) async {
    await open(tester);
    for (var i = 0; i < 10; i++) {
      await feed(tester, blank());
    }
    expect(find.text('Scan the code'), findsOneWidget);
    expect(
      find.text('Point the camera at the code on the other device.'),
      findsOneWidget,
    );
    expect(popped, isEmpty);
  });

  testWidgets("a QR code that is not CoinBree's shows the message and keeps "
      'scanning', (tester) async {
    await open(tester);
    await feed(tester, qrFrame('https://example.com'));
    expect(find.text('This is not a CoinBree code.'), findsOneWidget);
    expect(popped, isEmpty);
    await feed(tester, qrFrame(keyText));
    expect(popped.single, isA<KeyPayload>());
  });

  testWidgets('an unknown version shows the update message', (tester) async {
    await open(tester);
    await feed(tester, qrFrame('coinbree:k9:x'));
    expect(find.text('Update CoinBree on both devices.'), findsOneWidget);
    expect(popped, isEmpty);
  });

  testWidgets('Enter the key instead pops with null', (tester) async {
    await open(tester);
    await tester.tap(find.text('Enter the key instead'));
    await tester.pumpAndSettle();
    expect(popped, [null]);
  });

  testWidgets('a refused permission shows the explanation and the button', (
    tester,
  ) async {
    await open(
      tester,
      source: () => Stream.error(CameraException('CameraAccessDenied', null)),
    );
    expect(
      find.text(
        'CoinBree cannot use the camera. Allow it in the system settings, or '
        'enter the key as text.',
      ),
      findsOneWidget,
    );
    expect(find.text('Enter the key instead'), findsOneWidget);
  });

  testWidgets('frames are not decoded two at once', (tester) async {
    var inFlight = 0, most = 0;
    final release = Completer<void>();
    await open(
      tester,
      decode: (f) async {
        inFlight++;
        if (inFlight > most) most = inFlight;
        await release.future;
        inFlight--;
        return null;
      },
    );
    for (var i = 0; i < 5; i++) {
      await feed(tester, blank());
    }
    release.complete();
    await tester.pumpAndSettle();
    expect(most, 1);
  });

  testWidgets('scanning stops in the background and starts again on return', (
    tester,
  ) async {
    var starts = 0;
    final live = StreamController<ScanFrame>.broadcast();
    addTearDown(live.close);
    await open(
      tester,
      source: () {
        starts++;
        return live.stream;
      },
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(starts, 2);
  });

  testWidgets('no camera offers the key next to the message', (tester) async {
    await open(
      tester,
      source: () => Stream.error(CameraException('CameraAccessDenied', null)),
    );
    expect(find.byIcon(Icons.no_photography_outlined), findsOneWidget);
    final message = tester.getRect(
      find.textContaining('cannot use the camera'),
    );
    final button = tester.getRect(find.text('Enter the key instead'));
    expect(button.top - message.bottom, lessThan(120));
    expect(
      find.widgetWithText(FilledButton, 'Enter the key instead'),
      findsOneWidget,
    );
  });
}
