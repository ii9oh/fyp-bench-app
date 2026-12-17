/// `AppFypBench` boots to the bench screen in the system locale, and Arabic
/// lays out right-to-left.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/app/app_fyp_bench.dart';
import 'package:fyp_bench/core/ffi/service_engine.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/services/service_device_metrics.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';
import 'package:fyp_bench/features/bench/view/screens/screen_bench.dart';

import '../helpers/fakes_bench.dart';

void main() {
  for (final (code, direction) in <(String, TextDirection)>[
    ('en', TextDirection.ltr),
    ('ar', TextDirection.rtl),
  ]) {
    testWidgets('boots to ScreenBench in $code', (tester) async {
      tester.platformDispatcher.localesTestValue = <Locale>[Locale(code)];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // Off the real file system, channel and native library.
            providerRepoBench.overrideWithValue(FakeRepoBench()),
            providerServiceDeviceMetrics.overrideWithValue(
              FakeServiceDeviceMetrics(),
            ),
            providerServiceEngine.overrideWithValue(FakeServiceEngine()),
          ],
          child: const AppFypBench(),
        ),
      );
      await tester.pump();

      expect(find.byType(ScreenBench), findsOneWidget);
      final context = tester.element(find.byType(ScreenBench));
      final l10n = AppLocalizations.of(context);
      expect(l10n.localeName, code);
      expect(Directionality.of(context), direction);
      expect(find.text(l10n.appTitle), findsOneWidget);
      expect(find.text(l10n.benchDeviceTitle), findsOneWidget);
      expect(Theme.of(context).extension<BenchTokens>(), isNotNull);
    });
  }
}
