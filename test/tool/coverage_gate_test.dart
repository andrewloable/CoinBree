import 'package:flutter_test/flutter_test.dart';

import '../../tool/coverage_gate.dart';

String lcov(String path, List<String> da) =>
    'SF:$path\n${da.map((d) => 'DA:$d\n').join()}end_of_record\n';

void main() {
  group('coverageFailures', () {
    test('fully covered file passes', () {
      expect(
        coverageFailures(
          lcov: lcov('lib/a.dart', ['1,1', '2,3']),
          libFiles: ['lib/a.dart'],
          exclusions: {},
        ),
        isEmpty,
      );
    });

    test('uncovered line fails', () {
      expect(
        coverageFailures(
          lcov: lcov('lib/a.dart', ['1,1', '2,0']),
          libFiles: ['lib/a.dart'],
          exclusions: {},
        ),
        ['lib/a.dart: lines 2 not covered'],
      );
    });

    test('two uncovered lines are listed together', () {
      expect(
        coverageFailures(
          lcov: lcov('lib/a.dart', ['1,1', '2,0', '5,0']),
          libFiles: ['lib/a.dart'],
          exclusions: {},
        ),
        ['lib/a.dart: lines 2, 5 not covered'],
      );
    });

    test('file missing from lcov fails', () {
      expect(
        coverageFailures(
          lcov: lcov('lib/a.dart', ['1,1']),
          libFiles: ['lib/a.dart', 'lib/b.dart'],
          exclusions: {},
        ),
        ['lib/b.dart: no coverage data (no test loads this file)'],
      );
    });

    test('ui and generated files are not gated', () {
      expect(
        coverageFailures(
          lcov: '',
          libFiles: ['lib/ui/x.dart', 'lib/data/z.g.dart'],
          exclusions: {},
        ),
        isEmpty,
      );
    });

    test('the spike folder has no exception any more', () {
      expect(
        coverageFailures(
          lcov: '',
          libFiles: ['lib/spike/y.dart'],
          exclusions: {},
        ),
        isNotEmpty,
      );
    });

    test('excluded file is not gated', () {
      expect(
        coverageFailures(
          lcov: '',
          libFiles: ['lib/main.dart'],
          exclusions: {'lib/main.dart': 'entry point only'},
        ),
        isEmpty,
      );
    });

    test('stale exclusion fails', () {
      expect(
        coverageFailures(
          lcov: '',
          libFiles: [],
          exclusions: {'lib/gone.dart': 'some long reason'},
        ),
        ['lib/gone.dart: excluded but the file does not exist'],
      );
    });

    test('backslash paths are normalised', () {
      expect(
        coverageFailures(
          lcov: lcov(r'lib\a.dart', ['1,1']),
          libFiles: ['lib/a.dart'],
          exclusions: {},
        ),
        isEmpty,
      );
    });
  });

  group('parseExclusions', () {
    test('reads a line', () {
      expect(parseExclusions('lib/a.dart # delegates to a real device'), {
        'lib/a.dart': 'delegates to a real device',
      });
    });

    test('ignores comments and blank lines', () {
      expect(parseExclusions('# note\n\n'), isEmpty);
    });

    test('rejects a short reason', () {
      expect(
        () => parseExclusions('lib/a.dart # short'),
        throwsFormatException,
      );
    });

    test('rejects a missing reason', () {
      expect(() => parseExclusions('lib/a.dart'), throwsFormatException);
    });
  });
}
