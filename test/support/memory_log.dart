import 'dart:async';
import 'dart:typed_data';

import 'package:coinbree/sync/log_reader.dart';

/// A log held in memory, for tests. A get of an index in [unavailable] never
/// completes, as a read does when no connected peer holds the entry.
final class MemoryLog implements LogSource {
  MemoryLog([List<Uint8List>? entries]) : entries = entries ?? [];

  final List<Uint8List> entries;
  final unavailable = <int>{};
  final requested = <int>[];
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  int get length => entries.length;

  @override
  Future<Uint8List> get(int index) async {
    requested.add(index);
    if (unavailable.contains(index)) return Completer<Uint8List>().future;
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(Duration.zero);
    inFlight--;
    return entries[index];
  }
}
