import 'package:coinbree/sync/log_book.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';

void main() {
  late RpcP2pPort port;
  late RpcP2pPort other;
  late LogBook book;

  setUp(() {
    final hub = FakeSwarmHub();
    port = RpcP2pPort(FakeBareWorklet(hub: hub));
    other = RpcP2pPort(FakeBareWorklet(hub: hub));
    book = LogBook(port);
  });
  tearDown(() async {
    await book.close();
    await port.dispose();
    await other.dispose();
  });

  Future<String> otherId() async =>
      (await other.openLog(name: 'theirs')).key.hex;

  test('openOwn opens the log by name and gives its ID', () async {
    final own = await book.openOwn('mine');
    expect(book.ownId, own.key.hex);
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(book.ownId), isTrue);
    expect(identical(await book.openOwn('mine'), own), isTrue);
  });

  test('ownId before openOwn throws', () {
    expect(() => book.ownId, throwsStateError);
  });

  test('open returns the own log for the own ID', () async {
    final own = await book.openOwn('mine');
    expect(identical(await book.open(book.ownId), own), isTrue);
  });

  test('open opens another log once', () async {
    await book.openOwn('mine');
    final id = await otherId();
    final a = await book.open(id);
    expect(identical(await book.open(id), a), isTrue);
    expect(a.key.hex, id);
  });

  test('two calls at once open it once', () async {
    await book.openOwn('mine');
    final id = await otherId();
    final both = await Future.wait([book.open(id), book.open(id)]);
    expect(identical(both[0], both[1]), isTrue);
    expect(book.all.length, 2);
  });

  test('close closes every log', () async {
    await book.openOwn('mine');
    await book.open(await otherId());
    await book.close();
    expect(book.all, isEmpty);
  });
}
