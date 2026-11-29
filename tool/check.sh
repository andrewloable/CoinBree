#!/usr/bin/env bash
# The one command that proves a change is acceptable.
# Run it from the repository root.
set -euo pipefail
flutter analyze
flutter test --coverage
dart run tool/coverage_gate.dart
