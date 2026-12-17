#!/usr/bin/env bash
# The definition of done (docs/DESIGN.md §9), in CI order:
#   pub get → gen-l10n → format → analyze → house rules → tests → summary.
# CI (.github/workflows/ci.yaml) runs exactly this, so a green run here is a
# green run there. Stops at the first failing step.
set -euo pipefail

cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$1"; }

step 'flutter pub get'
flutter pub get

step 'flutter gen-l10n'
flutter gen-l10n

step 'dart format --set-exit-if-changed lib test'
dart format --output=none --set-exit-if-changed lib test

step 'flutter analyze --fatal-infos'
flutter analyze --fatal-infos

step 'house rules (test/house_rules_test.dart)'
flutter test test/house_rules_test.dart

step 'flutter test'
flutter test

printf '\n== DoD green: format, analyze, house rules and tests all passed.\n'
