import 'dart:convert';
import 'dart:typed_data';

import 'package:coinbree/sync/frame_codec.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List raw(int length, List<int> body) => Uint8List.fromList([
  (length >> 24) & 0xff,
  (length >> 16) & 0xff,
  (length >> 8) & 0xff,
  length & 0xff,
  ...body,
]);

Matcher throwsProblem(FrameProblem p) =>
    throwsA(isA<FrameException>().having((e) => e.problem, 'problem', p));

void main() {
  test('round trip', () {
    expect(FrameDecoder().add(encodeFrame({'t': 'hello', 'n': 1})), [
      {'t': 'hello', 'n': 1},
    ]);
  });

  test('frame layout', () {
    expect(encodeFrame({}), [0, 0, 0, 2, 0x7b, 0x7d]);
  });

  test('a message split byte by byte', () {
    final frame = encodeFrame({'t': 'hello'});
    final d = FrameDecoder();
    for (var i = 0; i < frame.length - 1; i++) {
      expect(d.add(Uint8List.fromList([frame[i]])), isEmpty);
    }
    expect(d.add(Uint8List.fromList([frame.last])), [
      {'t': 'hello'},
    ]);
  });

  test('two messages in one chunk', () {
    final both = Uint8List.fromList([
      ...encodeFrame({'n': 1}),
      ...encodeFrame({'n': 2}),
    ]);
    expect(FrameDecoder().add(both), [
      {'n': 1},
      {'n': 2},
    ]);
  });

  test('a chunk ending inside the length prefix', () {
    final frame = encodeFrame({'n': 1});
    final d = FrameDecoder();
    expect(d.add(frame.sublist(0, 2)), isEmpty);
    expect(d.add(frame.sublist(2)), [
      {'n': 1},
    ]);
  });

  test('one and a half messages', () {
    final a = encodeFrame({'n': 'a'});
    final b = encodeFrame({'n': 'b'});
    final half = b.length ~/ 2;
    final d = FrameDecoder();
    expect(d.add(Uint8List.fromList([...a, ...b.sublist(0, half)])), [
      {'n': 'a'},
    ]);
    expect(d.add(b.sublist(half)), [
      {'n': 'b'},
    ]);
  });

  test('an oversize length is rejected before the body arrives', () {
    expect(
      () => FrameDecoder().add(Uint8List.fromList([0, 1, 0, 1])),
      throwsProblem(FrameProblem.tooLarge),
    );
  });

  test('the limit itself is accepted', () {
    expect(FrameDecoder(maxBytes: 8).add(raw(8, utf8.encode('{"a":12}'))), [
      {'a': 12},
    ]);
    expect(
      () => FrameDecoder(maxBytes: 8).add(raw(9, utf8.encode('{"a":123}'))),
      throwsProblem(FrameProblem.tooLarge),
    );
  });

  test('invalid JSON is rejected', () {
    expect(
      () => FrameDecoder().add(raw(3, utf8.encode('abc'))),
      throwsProblem(FrameProblem.notJson),
    );
  });

  test('invalid UTF-8 is rejected', () {
    expect(
      () => FrameDecoder().add(raw(2, [0xff, 0xfe])),
      throwsProblem(FrameProblem.notJson),
    );
  });

  test('a JSON array is rejected', () {
    expect(
      () => FrameDecoder().add(raw(3, utf8.encode('[1]'))),
      throwsProblem(FrameProblem.notAnObject),
    );
  });

  test('a dead decoder stays dead', () {
    final d = FrameDecoder();
    expect(
      () => d.add(Uint8List.fromList([0, 1, 0, 1])),
      throwsProblem(FrameProblem.tooLarge),
    );
    expect(() => d.add(encodeFrame({'n': 1})), throwsStateError);
  });

  test('encodeFrame rejects an oversize message', () {
    expect(
      () => encodeFrame({'s': 'x' * 70000}),
      throwsProblem(FrameProblem.tooLarge),
    );
  });

  test('non-ASCII text survives', () {
    expect(FrameDecoder().add(encodeFrame({'name': 'Café ₱'})), [
      {'name': 'Café ₱'},
    ]);
  });
}
