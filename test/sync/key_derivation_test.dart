import 'dart:typed_data';

import 'package:coinbree/sync/key_derivation.dart';
import 'package:flutter_test/flutter_test.dart';

String hexOf(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

final secret = Uint8List.fromList(List.generate(16, (i) => i));
Uint8List filled(int v) => Uint8List.fromList(List.filled(32, v));

void main() {
  test('deriveTopic', () {
    expect(
      hexOf(deriveTopic(secret)),
      '8503c40e4178a634a44bcf01d3a4c6ca2a92a5090ed8659bc9f8627c3176811d',
    );
  });

  test('deriveAuthKey', () {
    expect(
      hexOf(deriveAuthKey(secret)),
      '2459197d49098e41fcb890631bf474cbc712d7c1cf12516907090b41608e8e73',
    );
  });

  test('deriveDataKey', () {
    expect(
      hexOf(deriveDataKey(secret)),
      '2c973430150bdff703965f242dfe50c5441b995af8b2de8cda4e8a487142cea3',
    );
  });

  test('deriveLogName', () {
    expect(deriveLogName(secret), 'coinbree-log-20c19df4');
  });

  test('helloProof', () {
    expect(
      hexOf(
        helloProof(
          authKey: deriveAuthKey(secret),
          ownPublicKey: filled(0x11),
          remotePublicKey: filled(0x22),
        ),
      ),
      '8894fe15fe30bc60b794a2f6a0f306a455f1ec73f200fa2593f9e4b5484e208f',
    );
  });

  test('helloProof depends on the order of the keys', () {
    expect(
      hexOf(
        helloProof(
          authKey: deriveAuthKey(secret),
          ownPublicKey: filled(0x22),
          remotePublicKey: filled(0x11),
        ),
      ),
      '861aa9f762a9c5c9f4bd97b7aed9c06aa40301f68330da33b8d3285dc28971a3',
    );
  });

  test('a different secret gives a different topic', () {
    expect(
      hexOf(deriveTopic(Uint8List(16))),
      isNot(hexOf(deriveTopic(secret))),
    );
  });

  test('constantTimeEquals', () {
    Uint8List b(List<int> x) => Uint8List.fromList(x);
    expect(constantTimeEquals(b([1, 2, 3]), b([1, 2, 3])), isTrue);
    expect(constantTimeEquals(b([9, 2, 3]), b([1, 2, 3])), isFalse);
    expect(constantTimeEquals(b([1, 9, 3]), b([1, 2, 3])), isFalse);
    expect(constantTimeEquals(b([1, 2, 9]), b([1, 2, 3])), isFalse);
    expect(constantTimeEquals(b([1, 2]), b([1, 2, 3])), isFalse);
    expect(constantTimeEquals(b([]), b([])), isTrue);
  });
}
