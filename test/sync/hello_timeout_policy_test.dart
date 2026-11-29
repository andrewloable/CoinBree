import 'package:coinbree/sync/hello_timeout_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late HelloTimeoutPolicy policy;

  setUp(() {
    now = DateTime.utc(2026, 1, 1);
    policy = HelloTimeoutPolicy(now: () => now);
  });

  test('a new key may be attempted', () {
    expect(policy.shouldAttempt('x'), isTrue);
  });

  test('one timeout still allows an attempt', () {
    policy.recordTimeout('x');
    expect(policy.shouldAttempt('x'), isTrue);
  });

  test('two timeouts in a row block the key', () {
    policy
      ..recordTimeout('x')
      ..recordTimeout('x');
    expect(policy.shouldAttempt('x'), isFalse);
  });

  test('the block ends after the backoff', () {
    policy
      ..recordTimeout('x')
      ..recordTimeout('x');
    now = now.add(const Duration(seconds: 29));
    expect(policy.shouldAttempt('x'), isFalse);
    now = now.add(const Duration(seconds: 1));
    expect(policy.shouldAttempt('x'), isTrue);
    policy.recordTimeout('x');
    expect(policy.shouldAttempt('x'), isTrue);
  });

  test('a success between timeouts resets the count', () {
    policy
      ..recordTimeout('x')
      ..recordSuccess('x')
      ..recordTimeout('x');
    expect(policy.shouldAttempt('x'), isTrue);
  });

  test('keys are counted separately', () {
    policy
      ..recordTimeout('x')
      ..recordTimeout('x');
    expect(policy.shouldAttempt('y'), isTrue);
  });
}
