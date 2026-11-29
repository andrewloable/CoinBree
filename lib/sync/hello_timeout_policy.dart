/// Stops retrying a peer whose connections keep coming up dead.
final class HelloTimeoutPolicy {
  HelloTimeoutPolicy({
    this.maxInARow = 2,
    this.backoff = const Duration(seconds: 30),
    this.now = DateTime.now,
  });

  final int maxInARow;
  final Duration backoff;
  final DateTime Function() now;
  final _count = <String, int>{};
  final _last = <String, DateTime>{};

  bool shouldAttempt(String remoteKeyHex) {
    if ((_count[remoteKeyHex] ?? 0) < maxInARow) return true;
    if (now().difference(_last[remoteKeyHex]!) < backoff) return false;
    recordSuccess(remoteKeyHex);
    return true;
  }

  void recordTimeout(String remoteKeyHex) {
    _count[remoteKeyHex] = (_count[remoteKeyHex] ?? 0) + 1;
    _last[remoteKeyHex] = now();
  }

  void recordSuccess(String remoteKeyHex) {
    _count.remove(remoteKeyHex);
    _last.remove(remoteKeyHex);
  }
}
