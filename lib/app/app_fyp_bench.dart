/// The application: one `MaterialApp` over the token theme, in English or
/// Arabic, with one home screen and no routes (docs/DESIGN.md §1, §8).
///
/// Direction is never set here: `GlobalWidgetsLocalizations` derives it from
/// the resolved locale, so Arabic is right-to-left and English left-to-right
/// with nothing to keep in step. The locale is the system's.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/style/bench_theme.dart';
import 'package:fyp_bench/features/bench/view/screens/screen_bench.dart';

/// FYP Bench.
///
/// A `ConsumerWidget` so app-wide state (a locale override, a theme switch)
/// can be watched here without changing the widget type; today it watches
/// nothing.
class AppFypBench extends ConsumerWidget {
  /// Creates the app.
  const AppFypBench({super.key});

  /// The two locales the app ships. English is the template (ADR 0003).
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ar'),
  ];

  /// Every delegate a widget below needs.
  static const List<LocalizationsDelegate<Object>> localizationsDelegates =
      <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ];

  /// The largest text scale the layout is asked to absorb. Nothing is
  /// clamped below 200%.
  static const double maxTextScale = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: BenchTheme.resolve(Brightness.light, reduceMotion: reduceMotion),
      darkTheme: BenchTheme.resolve(
        Brightness.dark,
        reduceMotion: reduceMotion,
      ),
      themeAnimationDuration: BenchTheme.themeAnimationDuration,
      themeAnimationCurve: BenchTheme.themeAnimationCurve,
      supportedLocales: supportedLocales,
      localizationsDelegates: localizationsDelegates,
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: maxTextScale,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const ScreenBench(),
    );
  }
}
