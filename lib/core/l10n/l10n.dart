/// How a widget reaches a string: `context.l10n.benchRunTitle`.
///
/// The same shape as Nuvai-CRM-App `apps/mobile/lib/core/l10n/l10n.dart`: an
/// extension on `BuildContext`, mirroring `context.colours` and
/// `context.space`, so a string is reached the way a token is.
///
/// `nullable-getter: false` in `l10n.yaml` makes the getter non-null: a screen
/// that cannot find its localisations has a broken `MaterialApp`, not a
/// missing string, and a `!` at every call site would hide that.
library;

import 'package:flutter/widgets.dart';
import 'package:fyp_bench/core/l10n/gen/app_localizations.dart';

export 'package:fyp_bench/core/l10n/gen/app_localizations.dart';

/// Reaches this build context's localisations.
extension AppLocalizationsContext on BuildContext {
  /// Every user-facing string in the app. There is no other source: a literal
  /// reaching the screen fails test/house_rules_test.dart.
  AppLocalizations get l10n => AppLocalizations.of(this);
}
