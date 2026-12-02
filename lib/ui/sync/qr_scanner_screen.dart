import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../sync/qr_decode.dart';
import '../../sync/qr_payload.dart';
import 'camera_frames.dart';

/// One camera frame as brightness, one byte per pixel.
final class ScanFrame {
  const ScanFrame(this.luminance, this.width, this.height);
  final Uint8List luminance;
  final int width;
  final int height;
}

Future<String?> _decodeFrame(ScanFrame f) async =>
    decodeQr(luminance: f.luminance, width: f.width, height: f.height);

/// Scans a CoinBree QR code and returns its payload, or null when the user
/// chose to enter the key as text. [frames] and [decode] replace the camera
/// and the decoder in tests.
Future<QrPayload?> showQrScanner(
  BuildContext context, {
  required String title,
  required String hint,
  Stream<ScanFrame> Function()? frames,
  Future<String?> Function(ScanFrame)? decode,
  Duration minInterval = const Duration(milliseconds: 200),
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => QrScannerScreen(
      title: title,
      hint: hint,
      frames: frames,
      decode: decode ?? _decodeFrame,
      minInterval: minInterval,
    ),
  ),
);

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({
    super.key,
    required this.title,
    required this.hint,
    required this.decode,
    required this.minInterval,
    this.frames,
  });

  final String title;
  final String hint;
  final Stream<ScanFrame> Function()? frames;
  final Future<String?> Function(ScanFrame) decode;

  /// At most one decode per interval (5 a second by default).
  final Duration minInterval;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

const _notCoinBree = 'This is not a CoinBree code.';
const _update = 'Update CoinBree on both devices.';
const _noCamera =
    'CoinBree cannot use the camera. Allow it in the system settings, or '
    'enter the key as text.';

class _QrScannerScreenState extends State<QrScannerScreen>
    with WidgetsBindingObserver {
  CameraFrames? _camera;
  late final Stream<ScanFrame> Function() _frames;
  StreamSubscription<ScanFrame>? _sub;
  var _busy = false, _done = false, _unavailable = false;
  var _last = DateTime.fromMillisecondsSinceEpoch(0);
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _frames = widget.frames ?? (_camera = CameraFrames()).open;
    _listen();
  }

  void _listen() {
    _sub = _frames().listen(
      (f) => unawaited(_onFrame(f)),
      onError: (Object e) {
        // A refused permission or no camera at all.
        if (e is CameraException && mounted) {
          setState(() => _unavailable = true);
        }
      },
    );
  }

  /// Frames that arrive while one is decoded, or too soon, are dropped.
  Future<void> _onFrame(ScanFrame f) async {
    final now = DateTime.now();
    if (_busy || _done || now.difference(_last) < widget.minInterval) return;
    _busy = true;
    _last = now;
    final String? text;
    try {
      text = await widget.decode(f);
    } finally {
      _busy = false;
    }
    if (text == null || _done || !mounted) return;
    try {
      final payload = QrPayload.parse(text);
      _done = true;
      // The camera stops in the background; the screen leaves at once.
      unawaited(_sub?.cancel());
      Navigator.pop(context, payload);
    } on QrPayloadException catch (e) {
      setState(
        () => _message = e.problem == QrProblem.unknownVersion
            ? _update
            : _notCoinBree,
      );
    }
  }

  /// The camera stops in the background and starts again on return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_sub?.cancel());
      _sub = null;
    } else if (state == AppLifecycleState.resumed &&
        _sub == null &&
        !_done &&
        !_unavailable) {
      _listen();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _unavailable
                    ? Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.no_photography_outlined,
                                size: 48,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(_noCamera, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              FilledButton.tonal(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Enter the key instead'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child:
                            _camera?.preview() ??
                            const ColoredBox(color: Color(0xFF000000)),
                      ),
              ),
              const SizedBox(height: 12),
              if (!_unavailable) Text(widget.hint, textAlign: TextAlign.center),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _message!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              // Without a camera the way out sits under the message.
              if (!_unavailable) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Enter the key instead'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
