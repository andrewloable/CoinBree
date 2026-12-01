import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/settings_store.dart';
import 'attempt_limiter.dart';
import 'device_auth.dart';
import 'local_password.dart';

enum LockMode { device, password, setupNeeded, off }

enum PasswordResult { ok, wrong, wait }

/// The choices of how long the app may sit in the background before it locks,
/// in seconds: at once, 1 minute, 5 minutes, 15 minutes.
const lockTimeouts = [0, 60, 300, 900];

/// How long a trip away that began while the system's unlock prompt was
/// open may last before it counts (see LockController._ask).
const promptGrace = Duration(seconds: 10);

/// Decides everything about the app lock; the screens only show what it says.
/// The device's own unlock when it has one, otherwise CoinBree's password.
/// The settings are this device's own, in the local setting table.
final class LockController extends ChangeNotifier {
  LockController({
    required this.settings,
    required this.auth,
    required this.password,
    required this.limiter,
    required this.nowMs,
  });

  final SettingsStore settings;
  final DeviceAuth auth;
  final LocalPassword password;
  final AttemptLimiter limiter;
  final int Function() nowMs;

  var _mode = LockMode.off;
  var _locked = false;
  var _timeout = 60;
  var _confirmNeedsPassword = false;
  var _needsPasswordToTurnOn = false;
  int? _backgroundSince;
  var _prompting = false;
  var _tripFromPrompt = false;

  LockMode get mode => _mode;
  bool get locked => _locked;
  int get timeoutSeconds => _timeout;

  /// Device auth is not available and a local password is set: a sensitive
  /// action asks for the password (confirmWithPassword).
  bool get confirmNeedsPassword => _confirmNeedsPassword;

  /// Nothing can unlock this device yet: neither its own unlock nor a
  /// password, so turning the lock on starts with choosing a password.
  bool get needsPasswordToTurnOn => _needsPasswordToTurnOn;

  void _set({LockMode? mode, bool? locked, int? timeout}) {
    final m = mode ?? _mode, l = locked ?? _locked, t = timeout ?? _timeout;
    if (m == _mode && l == _locked && t == _timeout) return;
    _mode = m;
    _locked = l;
    _timeout = t;
    notifyListeners();
  }

  Future<void> init() async {
    final stored = int.tryParse(await settings.get('lock_timeout') ?? '');
    _timeout = lockTimeouts.contains(stored) ? stored! : 60;
    final mode = await _workOutMode();
    _set(mode: mode, locked: mode != LockMode.off);
  }

  Future<LockMode> _workOutMode() async {
    final hasDevice = await auth.available();
    final hasPassword = await password.isSet();
    _confirmNeedsPassword = !hasDevice && hasPassword;
    _needsPasswordToTurnOn = !hasDevice && !hasPassword;
    if (await settings.get('lock_enabled') == 'false') return LockMode.off;
    if (hasDevice) return LockMode.device;
    return hasPassword ? LockMode.password : LockMode.setupNeeded;
  }

  /// The system's prompt makes the app inactive and then resumed: that trip
  /// is not the user leaving, or a short timeout would lock again at once.
  /// A trip that starts during a prompt therefore counts only after
  /// [promptGrace], in case the user really left.
  Future<bool> _ask(String reason) async {
    _prompting = true;
    try {
      return await auth.authenticate(reason);
    } finally {
      _prompting = false;
    }
  }

  Future<bool> unlockWithDevice() async {
    if (_mode != LockMode.device) return false;
    final ok = await _ask('Unlock CoinBree');
    if (ok) _set(locked: false);
    return ok;
  }

  Future<PasswordResult> _checkPassword(String text) async {
    if (await limiter.remaining() > Duration.zero) return PasswordResult.wait;
    if (await password.verify(text)) {
      await limiter.recordSuccess();
      return PasswordResult.ok;
    }
    await limiter.recordFailure();
    return PasswordResult.wrong;
  }

  Future<PasswordResult> unlockWithPassword(String text) async {
    if (_mode != LockMode.password) return PasswordResult.wrong;
    final r = await _checkPassword(text);
    if (r == PasswordResult.ok) _set(locked: false);
    return r;
  }

  Future<Duration> waitRemaining() => limiter.remaining();

  Future<void> finishSetup(String newPassword) async {
    if (_mode != LockMode.setupNeeded) return;
    await password.set(newPassword);
    _confirmNeedsPassword = !await auth.available();
    _needsPasswordToTurnOn = false;
    _set(mode: LockMode.password, locked: false);
  }

  /// Remembers when the app went to the background, once per trip.
  void onBackground() {
    if (_backgroundSince != null) return;
    _backgroundSince = nowMs();
    _tripFromPrompt = _prompting;
  }

  Future<void> onForeground() async {
    final since = _backgroundSince;
    _backgroundSince = null;
    if (since == null || _mode == LockMode.off) return;
    var limit = _timeout * 1000;
    if (_tripFromPrompt) limit = max(limit, promptGrace.inMilliseconds);
    if (nowMs() - since >= limit) _set(locked: true);
  }

  void lockNow() {
    if (_mode != LockMode.off) _set(locked: true);
  }

  /// For a sensitive action (showing the sync key or a link code), asked
  /// even when the app is unlocked, and even with the lock off.
  Future<bool> confirm(String reason) async {
    if (await auth.available()) return _ask(reason);
    if (await password.isSet()) return false;
    return true;
  }

  /// Like unlockWithPassword, without changing whether the app is locked.
  Future<PasswordResult> confirmWithPassword(String text) =>
      _checkPassword(text);

  Future<void> setEnabled(bool on) async {
    await settings.set('lock_enabled', on ? 'true' : 'false');
    final mode = await _workOutMode();
    _set(
      mode: mode,
      locked: switch (mode) {
        LockMode.off => false,
        LockMode.setupNeeded => true,
        _ => null,
      },
    );
  }

  Future<void> setTimeout(int seconds) async {
    if (!lockTimeouts.contains(seconds)) {
      throw ArgumentError.value(seconds, 'seconds', 'not one of the choices');
    }
    await settings.set('lock_timeout', '$seconds');
    _set(timeout: seconds);
  }

  Future<void> changePassword(String newPassword) async {
    await password.set(newPassword);
    _confirmNeedsPassword = !await auth.available();
  }
}
