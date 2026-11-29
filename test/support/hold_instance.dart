// Run as a second process by test/sync/single_instance_test.dart:
// dart run test/support/hold_instance.dart <lock path>
import 'dart:io';

import 'package:coinbree/sync/single_instance.dart';

Future<void> main(List<String> args) async {
  final file = await claimSingleInstance(args[0]);
  stdout.writeln(file == null ? 'refused' : 'held');
  await stdin.drain<void>();
  exit(0);
}
