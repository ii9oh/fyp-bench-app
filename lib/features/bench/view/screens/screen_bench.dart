/// The one screen: Device, Plan, Run and Results cards (docs/DESIGN.md §8).
///
/// Declarative only. The app lifecycle (pause between items in the
/// background, resume in the foreground) belongs to the run and is followed
/// by `NotifierBench` itself.
library;

import 'package:flutter/material.dart';
import 'package:fyp_bench/core/components/default_scaffold.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_device_card_widget.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_plan_card_widget.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_progress_card_widget.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_results_card_widget.dart';

/// The bench screen.
class ScreenBench extends StatelessWidget {
  /// Creates the bench screen.
  const ScreenBench({super.key});

  @override
  Widget build(BuildContext context) => DefaultScaffold.scrolling(
    title: context.l10n.appTitle,
    children: const <Widget>[
      BenchDeviceCardWidget(),
      BenchPlanCardWidget(),
      BenchProgressCardWidget(),
      BenchResultsCardWidget(),
    ],
  );
}
