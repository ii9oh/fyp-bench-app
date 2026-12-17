/// Pumps a widget under the real theme, localisations, locale and
/// direction, so a test sees what the phone sees.
///
/// Direction is not set by hand: `GlobalWidgetsLocalizations` derives it from
/// [Locale], exactly as in `AppFypBench`, so an `ar` test is an RTL test.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/app/app_fyp_bench.dart';
import 'package:fyp_bench/core/style/bench_theme.dart';

/// The locales every widget test runs in.
const List<Locale> localesUnderTest = <Locale>[Locale('en'), Locale('ar')];

/// The direction [locale] must lay out in.
TextDirection directionOf(Locale locale) =>
    locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr;

/// Pump helpers.
extension PumpApp on WidgetTester {
  /// Pumps [screen] as the home of a fully configured `MaterialApp`.
  Future<void> pumpApp(
    Widget screen, {
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
    List<Override> overrides = const <Override>[],
  }) async {
    await pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: BenchTheme.resolve(brightness),
          locale: locale,
          supportedLocales: AppFypBench.supportedLocales,
          localizationsDelegates: AppFypBench.localizationsDelegates,
          home: screen,
        ),
      ),
    );
    await pump();
  }

  /// Pumps a single [component] inside a scrolling `Scaffold`, which gives
  /// it the `Material` ancestor buttons and fields need.
  Future<void> pumpComponent(
    Widget component, {
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
  }) => pumpApp(
    Scaffold(body: ListView(children: <Widget>[component])),
    locale: locale,
    brightness: brightness,
  );
}
