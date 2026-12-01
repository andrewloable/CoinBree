import '../data/settings_store.dart';

/// The wait after [failuresInARow] wrong attempts.
Duration delayAfter(int failuresInARow) => switch (failuresInARow) {
  < 3 => Duration.zero,
  3 => const Duration(seconds: 5),
  4 => const Duration(seconds: 15),
  5 => const Duration(seconds: 30),
  6 => const Duration(seconds: 60),
  _ => const Duration(minutes: 5),
};

/// Slows wrong unlock attempts with a growing delay, kept in the local
/// setting table so a restart does not reset it.
final class AttemptLimiter {
  AttemptLimiter(this.settings, {required this.nowMs});

  final SettingsStore settings;
  final int Function() nowMs;

  Future<int> _failures() async =>
      int.tryParse(await settings.get('lock_failures') ?? '') ?? 0;

  /// How long until the next attempt is allowed; zero when it is.
  Future<Duration> remaining() async {
    final until = int.tryParse(await settings.get('lock_blocked_until') ?? '');
    if (until == null) return Duration.zero;
    final left = until - nowMs();
    return left > 0 ? Duration(milliseconds: left) : Duration.zero;
  }

  Future<void> recordFailure() async {
    final count = await _failures() + 1;
    await settings.set('lock_failures', '$count');
    await settings.set(
      'lock_blocked_until',
      '${nowMs() + delayAfter(count).inMilliseconds}',
    );
  }

  Future<void> recordSuccess() async {
    await settings.set('lock_failures', null);
    await settings.set('lock_blocked_until', null);
  }
}
