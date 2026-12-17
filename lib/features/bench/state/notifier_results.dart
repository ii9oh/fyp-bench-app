/// Lists the run files and uploads them to the Mac (docs/DESIGN.md §8 card
/// 4, D13).
///
/// The receiver URL is prefilled from the plan's `receiver_url`, else from
/// `--dart-define=RECEIVER_URL`, until the person edits the field; the
/// token comes from the plan, else `RECEIVER_TOKEN`. Uploads run one file
/// at a time, so a slow Wi-Fi link is not asked to carry three at once.
///
/// Upload all is refused while a run is active (its files are still being
/// appended to) and while an upload is already under way, including the
/// refresh that precedes it.
///
/// [providerPullCommand] is the pull command for the phone's platform, or
/// null while the platform is not known: the Results card never guesses
/// one.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/clock/provider_clock.dart';
import 'package:fyp_bench/core/config/model_config.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/helper_harness.dart';
import 'package:fyp_bench/features/bench/models/model_plan.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/repo/repo_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_device.dart';
import 'package:fyp_bench/features/bench/state/state_results.dart';

/// The Results card's state.
final NotifierProvider<NotifierResults, StateResults> providerResults =
    NotifierProvider<NotifierResults, StateResults>(NotifierResults.new);

/// The pull command for this phone, or null until its platform is read.
final Provider<String?> providerPullCommand = Provider<String?>((ref) {
  final platform = ref.watch(
    providerDevice.select((d) => d.info.valueOrNull?.platform),
  );
  return platform == null ? null : pullCommandFor(platform);
});

/// Reads `results/` and uploads it.
class NotifierResults extends Notifier<StateResults> {
  int _generation = 0;
  bool _uploading = false;

  @override
  StateResults build() {
    final config = ref.read(providerConfig);
    ref
      ..listen<ModelPlan?>(
        providerBench.select((s) => s.plan.valueOrNull?.plan),
        (_, plan) => _prefill(plan),
      )
      // A new run file appears with its first row, and a run that stops
      // has its final rows and sidecar written: list the files again. The
      // bench notifier never reads this one, so there is no cycle.
      ..listen<String?>(
        providerBench.select((s) => s.lastRow?.runId),
        (previous, next) {
          if (next != null && next != previous) unawaited(refresh());
        },
      )
      ..listen<bool>(
        providerBench.select((s) => s.status.isActive),
        (wasActive, isActive) {
          if ((wasActive ?? false) && !isActive) unawaited(refresh());
        },
      );
    final scope = ref;
    final generation = ++_generation;
    unawaited(Future<void>.microtask(() => _load(scope, generation)));
    final plan = ref.read(providerBench).plan.valueOrNull?.plan;
    return StateResults(
      receiverUrl: (plan?.receiverUrl.isNotEmpty ?? false)
          ? plan!.receiverUrl
          : config.receiverUrl,
    );
  }

  void _prefill(ModelPlan? plan) {
    if (state.receiverEdited || plan == null || plan.receiverUrl.isEmpty) {
      return;
    }
    state = state.copyWith(receiverUrl: plan.receiverUrl);
  }

  /// Lists the files again, keeping the current list on screen.
  Future<void> refresh() async {
    if (!ref.mounted) return;
    state = state.copyWith(
      files: AsyncLoading(
        previous: state.files.valueOrNull,
        since: ref.read(providerClock)(),
      ),
    );
    await _load(ref, ++_generation);
  }

  Future<void> _load(Ref scope, int generation) async {
    if (!scope.mounted) return;
    final result = await scope.read(providerRepoBench).listResults();
    if (!scope.mounted || generation != _generation) return;
    final now = scope.read(providerClock)();
    state = state.copyWith(
      files: switch (result) {
        Success<List<ModelResultFile>>(:final value) when value.isEmpty =>
          AsyncEmpty(EmptyReason.firstRun, asOf: now),
        Success<List<ModelResultFile>>(:final value) => AsyncReady(
          value,
          asOf: now,
        ),
        Failure<List<ModelResultFile>>(:final failure) => AsyncFailed(
          failure,
          previous: state.files.valueOrNull,
        ),
      },
    );
  }

  /// The person edited the receiver URL.
  void setReceiverUrl(String url) {
    state = state
        .copyWith(receiverUrl: url.trim(), receiverEdited: true)
        .withoutFailure();
  }

  /// Uploads every file in `results/`, one at a time. Does nothing while an
  /// upload is under way or a run is active.
  Future<void> uploadAll() async {
    if (_uploading || state.isUploading) return;
    if (ref.read(providerBench).status.isActive) return;
    final url = state.receiverUrl;
    if (url.isEmpty) {
      state = state.copyWith(
        failure: const ModelFailure(
          kind: FailureKind.http,
          reference: 'NotifierResults.receiverUrl',
          message: 'no receiver URL',
        ),
      );
      return;
    }
    // Set before the first await, so a second tap during the refresh below
    // finds it.
    _uploading = true;
    try {
      await _uploadAll(url);
    } finally {
      _uploading = false;
    }
  }

  Future<void> _uploadAll(String url) async {
    await refresh();
    final files = state.files.valueOrNull ?? const <ModelResultFile>[];
    if (files.isEmpty || !ref.mounted) return;
    final plan = ref.read(providerBench).plan.valueOrNull?.plan;
    final token = (plan?.receiverToken.isNotEmpty ?? false)
        ? plan!.receiverToken
        : ref.read(providerConfig).receiverToken;
    state = state
        .copyWith(
          uploads: <String, UploadStatus>{
            for (final f in files) f.name: UploadStatus.uploading,
          },
          uploadFailures: const <String, ModelFailure>{},
        )
        .withoutFailure();
    final repo = ref.read(providerRepoBench);
    for (final file in files) {
      final result = await repo.upload(file, receiverUrl: url, token: token);
      if (!ref.mounted) return;
      state = switch (result) {
        Success() => state.copyWith(
          uploads: <String, UploadStatus>{
            ...state.uploads,
            file.name: UploadStatus.uploaded,
          },
        ),
        Failure(:final failure) => state.copyWith(
          uploads: <String, UploadStatus>{
            ...state.uploads,
            file.name: UploadStatus.failed,
          },
          uploadFailures: <String, ModelFailure>{
            ...state.uploadFailures,
            file.name: failure,
          },
        ),
      };
    }
  }
}
