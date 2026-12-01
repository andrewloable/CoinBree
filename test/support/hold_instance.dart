// Run as a second process by test/sync/single_instance_test.dart:
// (see the import below for how it is started; the argument is the lock path)
import 'dart:io';

// A relative import with no packages: started as
// dart --packages=test/support/no_packages.json test/support/hold_instance.dart
// so that no dependency's build hook runs and it starts in about a second.
// ignore: avoid_relative_lib_imports
import '../../lib/sync/single_instance.dart';

Future<void> main(List<String> args) async {
  final file = await claimSingleInstance(args[0]);
  stdout.writeln(file == null ? 'refused' : 'held');
  await stdin.drain<void>();
  exit(0);
}
