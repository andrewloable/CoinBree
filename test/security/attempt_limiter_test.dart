import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/security/attempt_limiter.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late SettingsStore settings;
  var now = 0;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = SettingsStore(db);
    now = 1000000;
  });
  tearDown(() => db.close());

  AttemptLimiter limiter() => AttemptLimiter(settings, nowMs: () => now);

  test('delayAfter', () {
    const s = Duration(seconds: 1);
    expect(
      [
        for (final n in [0, 1, 2]) delayAfter(n),
      ],
      [Duration.zero, Duration.zero, Duration.zero],
    );
    expect(delayAfter(3), s * 5);
    expect(delayAfter(4), s * 15);
    expect(delayAfter(5), s * 30);
    expect(delayAfter(6), s * 60);
    expect(delayAfter(7), const Duration(minutes: 5));
    expect(delayAfter(20), const Duration(minutes: 5));
  });

  test('no delay at first', () async {
    expect(await limiter().remaining(), Duration.zero);
  });

  test('two failures give no delay; the third gives 5 seconds', () async {
    final l = limiter();
    await l.recordFailure();
    await l.recordFailure();
    expect(await l.remaining(), Duration.zero);
    await l.recordFailure();
    expect(await l.remaining(), const Duration(seconds: 5));
  });

  test('the delay counts down with the clock', () async {
    final l = limiter();
    for (var i = 0; i < 3; i++) {
      await l.recordFailure();
    }
    now += 2000;
    expect(await l.remaining(), const Duration(seconds: 3));
    now += 3000;
    expect(await l.remaining(), Duration.zero);
  });

  test('the delay grows with each further failure', () async {
    final l = limiter();
    for (var i = 0; i < 4; i++) {
      await l.recordFailure();
    }
    expect(await l.remaining(), const Duration(seconds: 15));
    await l.recordFailure();
    expect(await l.remaining(), const Duration(seconds: 30));
  });

  test('the count and the delay survive a restart', () async {
    for (var i = 0; i < 3; i++) {
      await limiter().recordFailure();
    }
    now += 1000;
    expect(await limiter().remaining(), const Duration(seconds: 4));
  });

  test('a success clears both', () async {
    final l = limiter();
    for (var i = 0; i < 3; i++) {
      await l.recordFailure();
    }
    await l.recordSuccess();
    expect(await l.remaining(), Duration.zero);
    await l.recordFailure();
    expect(await l.remaining(), Duration.zero, reason: 'counted as the first');
  });

  test('the values are in the local setting table only', () async {
    final l = limiter();
    for (var i = 0; i < 3; i++) {
      await l.recordFailure();
    }
    for (final t in [...rowColumns.keys, 'outbox']) {
      expect(await db.customSelect('SELECT * FROM $t').get(), isEmpty);
    }
    expect(await settings.get('lock_failures'), '3');
  });
}
