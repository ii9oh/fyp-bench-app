/// Card 3, Run: Start or Stop, the test-mode switch, overall progress, the
/// current job and item, the phase, the last item and the elapsed time and
/// ETA (docs/DESIGN.md §8, D16).
///
/// An unknown is never drawn as a zero: a last item with no decode speed
/// says so, and time left is shown while a run is active (an estimate, or
/// "Estimating…") and as zero only once it finished; a stopped or failed run
/// has no time left to show.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/components/default_card.dart';
import 'package:fyp_bench/core/components/default_confirm_dialog.dart';
import 'package:fyp_bench/core/components/default_fact_row.dart';
import 'package:fyp_bench/core/components/default_progress_bar.dart';
import 'package:fyp_bench/core/components/default_switch_tile.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/components/states/default_empty_state.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_failure_widget.dart';

/// The Run card.
class BenchProgressCardWidget extends ConsumerWidget {
  /// Creates the card.
  const BenchProgressCardWidget({super.key});

  /// Key on the Start / Stop button, for tests.
  static const Key actionKey = ValueKey<String>('bench.run.action');

  /// Whether every job of a loaded plan is done.
  static bool allDone(StateBench s) {
    final files = s.plan.valueOrNull;
    if (files == null || files.jobs.isEmpty) return false;
    return files.jobs.every((j) => s.statusOf(j.jobId) == JobStatus.done);
  }

  Future<void> _confirmStop(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final notifier = ref.read(providerBench.notifier);
    final confirmed = await DefaultConfirmDialog.destructive(
      title: l10n.benchRunStopConfirmTitle,
      body: l10n.benchRunStopConfirmBody,
      confirmLabel: l10n.benchRunStopConfirmAction,
      cancelLabel: l10n.benchRunStopConfirmCancel,
    ).show(context);
    if (confirmed) notifier.stop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final space = context.space;
    final s = ref.watch(providerBench);
    final notifier = ref.read(providerBench.notifier);
    final active = s.status.isActive;
    final paused = s.status == BenchStatus.paused;
    final failure = s.failure;
    final hasPlan = s.plan is AsyncReady;
    final done = allDone(s);
    final started = s.startedAt != null;

    final Widget action = active && !paused
        ? DefaultButton.destructive(
            key: actionKey,
            label: l10n.benchRunActionStop,
            onPressed: () => unawaited(_confirmStop(context, ref)),
            isFullWidth: true,
          )
        : DefaultButton.primary(
            key: actionKey,
            label: l10n.benchRunActionStart,
            onPressed: (hasPlan && !done) || paused
                ? () => unawaited(notifier.start())
                : null,
            isFullWidth: true,
          );

    return DefaultCard.titled(
      title: l10n.benchRunTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (failure != null &&
              (failure.reference == NotifierBench.chargingReference ||
                  failure.reference ==
                      NotifierBench.chargeUnknownReference)) ...<Widget>[
            DefaultText.bodyMedium(
              text: failure.reference == NotifierBench.chargingReference
                  ? l10n.benchRunBlockedCharging
                  : l10n.benchRunBlockedChargeUnknown,
              colour: TextColour.textCaution,
            ),
            SizedBox(height: space.gapGroup),
          ] else if (failure != null &&
              s.status == BenchStatus.failed) ...<Widget>[
            BenchFailureWidget.banner(
              headline: l10n.benchRunErrorHeadline,
              failure: failure,
            ),
            SizedBox(height: space.gapGroup),
          ],
          if (started)
            _Progress(state: s)
          else if (done)
            DefaultEmptyState.line(
              reason: EmptyReason.completed,
              headline: l10n.benchRunCompletedHeadline,
            )
          else
            DefaultEmptyState(
              reason: EmptyReason.awaitingInput,
              headline: l10n.benchRunEmptyHeadline,
              body: l10n.benchRunEmptyBody,
            ),
          SizedBox(height: space.gapGroup),
          DefaultSwitchTile(
            label: l10n.benchRunLabelTestMode,
            description: l10n.benchRunHintTestMode,
            value: s.testMode,
            onChanged: active
                ? null
                : (enabled) => notifier.setTestMode(enabled: enabled),
          ),
          SizedBox(height: space.gapGroup),
          action,
        ],
      ),
    );
  }
}

class _Progress extends ConsumerWidget {
  const _Progress({required this.state});

  final StateBench state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final space = context.space;
    final s = state;
    final last = s.lastRow;
    final phase =
        s.status == BenchStatus.coolingDown &&
            s.cooldownRemainingS != null &&
            s.cooldownRemainingS! > 0
        ? l10n.benchRunValueCooldown(s.cooldownRemainingS!)
        : l10n.benchRunValuePhase(s.status.phaseWire);
    final eta = s.etaS;
    final decodeTps = last?.decodeTps;
    final timeLeft = s.status.isActive
        ? (eta == null
              ? l10n.benchRunValueEtaUnknown
              : formatDuration(l10n, eta.round()))
        : s.status == BenchStatus.finished
        ? formatDuration(l10n, 0)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DefaultProgressBar.determinate(
          value: s.progress,
          semanticsLabel: l10n.benchRunLabelProgress,
        ),
        SizedBox(height: space.gapStack),
        DefaultText.bodySmall(
          text: l10n.benchRunValueJobProgress(s.jobIndex, s.jobTotal),
        ),
        DefaultText.bodySmall(
          text: l10n.benchRunValueItemProgress(s.itemIndex, s.itemTotal),
        ),
        SizedBox(height: space.gapStack),
        DefaultFactRow.plain(label: l10n.benchRunLabelPhase, value: phase),
        if (last != null)
          DefaultFactRow.plain(
            label: l10n.benchRunLabelLastItem,
            value: decodeTps == null
                ? l10n.benchRunValueLastItemNoSpeed(last.itemId, last.wallS)
                : l10n.benchRunValueLastItem(
                    last.itemId,
                    decodeTps,
                    last.wallS,
                  ),
          ),
        _Elapsed(
          startedAt: s.startedAt,
          finishedAt: s.status.isActive ? null : s.finishedAt,
        ),
        if (timeLeft != null)
          DefaultFactRow.plain(label: l10n.benchRunLabelEta, value: timeLeft),
      ],
    );
  }
}

/// [seconds] as "m min s s".
String formatDuration(AppLocalizations l10n, int seconds) {
  final clamped = seconds < 0 ? 0 : seconds;
  return l10n.benchRunValueDuration(clamped ~/ 60, clamped % 60);
}

/// The elapsed row, ticking once a second while the run is active.
class _Elapsed extends ConsumerStatefulWidget {
  const _Elapsed({required this.startedAt, required this.finishedAt});

  final DateTime? startedAt;
  final DateTime? finishedAt;

  @override
  ConsumerState<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends ConsumerState<_Elapsed> {
  // house:allow raw-duration — the elapsed clock's display step: one second.
  static const Duration _tick = Duration(seconds: 1);

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Elapsed oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final running = widget.startedAt != null && widget.finishedAt == null;
    if (running && _timer == null) {
      _timer = Timer.periodic(_tick, (_) {
        if (mounted) setState(() {});
      });
    } else if (!running) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final start = widget.startedAt;
    final end = widget.finishedAt ?? ref.read(providerClock)();
    final seconds = start == null ? 0 : end.difference(start).inSeconds;
    return DefaultFactRow.plain(
      label: l10n.benchRunLabelElapsed,
      value: formatDuration(l10n, seconds),
    );
  }
}
