import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late SettingsStore s;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    s = SettingsStore(db);
  });
  tearDown(() async {
    // Nothing here touches a synced table.
    for (final t in ['account', 'category', 'txn', 'device', 'outbox']) {
      final r = await db
          .customSelect('SELECT count(*) AS n FROM $t')
          .getSingle();
      expect(r.data['n'], 0, reason: t);
    }
    await db.close();
  });

  test('get of a missing key is null', () async {
    expect(await s.get('a'), isNull);
  });

  test('set then get', () async {
    await s.set('a', '1');
    expect(await s.get('a'), '1');
    await s.set('a', '2');
    expect(await s.get('a'), '2');
    expect(await db.select(db.settings).get(), hasLength(1));
  });

  test('set null removes the row', () async {
    await s.set('a', '1');
    await s.set('a', null);
    expect(await db.select(db.settings).get(), isEmpty);
  });

  test('watch emits the current value and each change', () async {
    final seen = <String?>[];
    final sub = s.watch('a').listen(seen.add);
    await pumpEventQueue();
    await s.set('a', '1');
    await pumpEventQueue();
    await s.set('a', '2');
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [null, '1', '2']);
  });

  test('the theme defaults to system', () async {
    expect(await s.watchTheme().first, AppTheme.system);
  });

  test('the theme is stored by name', () async {
    await s.setTheme(AppTheme.dark);
    expect(await s.get('theme'), 'dark');
    expect(await s.watchTheme().first, AppTheme.dark);
  });

  test('an unknown stored theme reads as system', () async {
    await s.set('theme', 'purple');
    expect(await s.watchTheme().first, AppTheme.system);
  });

  test('the last account round trips', () async {
    expect(await s.lastAccountId(), isNull);
    await s.setLastAccountId('acc-1');
    expect(await s.lastAccountId(), 'acc-1');
  });

  test('keep running defaults to on and round trips', () async {
    final store = SettingsStore(db);
    expect(await store.keepRunning(), isTrue);
    await store.setKeepRunning(false);
    expect(await store.keepRunning(), isFalse);
    expect(await store.get('keep_running'), 'false');
    await store.setKeepRunning(true);
    expect(await store.keepRunning(), isTrue);
  });

  test('the close note is not explained at first, then is', () async {
    final store = SettingsStore(db);
    expect(await store.closeExplained(), isFalse);
    await store.setCloseExplained();
    expect(await store.closeExplained(), isTrue);
  });
}
