// Fails when a gated file under lib/ is not 100% line-covered.
// Run from the repository root after flutter test --coverage.
import 'dart:io';

/// Reads tool/coverage_exclusions.txt: one `<path> # <reason>` per line.
Map<String, String> parseExclusions(String text) {
  final result = <String, String>{};
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final hash = line.indexOf('#');
    if (hash < 0) {
      throw FormatException('coverage exclusion has no "# reason": $line');
    }
    final path = line.substring(0, hash).trim();
    final reason = line.substring(hash + 1).trim();
    if (reason.length < 10) {
      throw FormatException('coverage exclusion reason is too short: $line');
    }
    result[path] = reason;
  }
  return result;
}

String _norm(String p) => p.replaceAll(r'\', '/');

bool _gated(String p) =>
    p.startsWith('lib/') &&
    p.endsWith('.dart') &&
    !p.endsWith('.g.dart') &&
    !p.startsWith('lib/ui/') &&
    !p.startsWith('lib/spike/');

/// One message per problem, sorted.
List<String> coverageFailures({
  required String lcov,
  required Iterable<String> libFiles,
  required Map<String, String> exclusions,
}) {
  final uncovered = <String, List<int>>{};
  String? current;
  for (final raw in lcov.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('SF:')) {
      current = _norm(line.substring(3));
      uncovered.putIfAbsent(current, () => []);
    } else if (line.startsWith('DA:') && current != null) {
      final parts = line.substring(3).split(',');
      if (int.parse(parts[1]) == 0) {
        uncovered[current]!.add(int.parse(parts[0]));
      }
    } else if (line == 'end_of_record') {
      current = null;
    }
  }

  final files = libFiles.map(_norm).toSet();
  final excluded = exclusions.keys.map(_norm).toSet();
  final failures = <String>[];
  for (final f in files) {
    if (!_gated(f) || excluded.contains(f)) continue;
    final lines = uncovered[f];
    if (lines == null) {
      failures.add('$f: no coverage data (no test loads this file)');
    } else if (lines.isNotEmpty) {
      failures.add('$f: lines ${(lines..sort()).join(', ')} not covered');
    }
  }
  for (final e in excluded) {
    if (!files.contains(e)) {
      failures.add('$e: excluded but the file does not exist');
    }
  }
  return failures..sort();
}

void main() {
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => _norm(f.path))
      .where((p) => p.endsWith('.dart'))
      .toList();
  final exclusions = parseExclusions(
    File('tool/coverage_exclusions.txt').readAsStringSync(),
  );
  final failures = coverageFailures(
    lcov: File('coverage/lcov.info').readAsStringSync(),
    libFiles: libFiles,
    exclusions: exclusions,
  );
  if (failures.isNotEmpty) {
    failures.forEach(stdout.writeln);
    exitCode = 1;
    return;
  }
  final gated = libFiles
      .where((p) => _gated(p) && !exclusions.containsKey(p))
      .length;
  stdout.writeln('coverage gate: $gated files at 100%');
}
