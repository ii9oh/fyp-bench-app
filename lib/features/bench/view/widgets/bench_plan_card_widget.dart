/// Card 2, Plan: the plan id and each job with its requests count, status
/// chip and whether its model file is on the phone (docs/DESIGN.md §8).
///
/// No `plan.json` is the empty state, with how to push one; a plan or
/// requests file that does not parse is the error state, with a reload.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/components/default_card.dart';
import 'package:fyp_bench/core/components/default_fact_row.dart';
import 'package:fyp_bench/core/components/default_status_chip.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/components/states/default_async_view.dart';
import 'package:fyp_bench/core/components/states/default_empty_state.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/models/model_plan_job.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/state_bench.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_failure_widget.dart';

/// The Plan card.
class BenchPlanCardWidget extends ConsumerWidget {
  /// Creates the card.
  const BenchPlanCardWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final plan = ref.watch(providerBench.select((s) => s.plan));
    final statuses = ref.watch(providerBench.select((s) => s.jobStatuses));
    final active = ref.watch(providerBench.select((s) => s.status.isActive));
    final notifier = ref.read(providerBench.notifier);
    final VoidCallback? reload = active ? null : notifier.reloadPlan;
    return DefaultCard.titled(
      title: l10n.benchPlanTitle,
      child: DefaultAsyncView<ModelPlanFiles>(
        state: plan,
        loadingLabel: l10n.commonLoading,
        builder: (context, files) => _PlanBody(
          files: files,
          statuses: statuses,
        ),
        emptyBuilder: (context, empty) => DefaultEmptyState(
          reason: empty.reason,
          headline: l10n.benchPlanEmptyHeadline,
          body: l10n.benchPlanEmptyBody,
          actionLabel: reload == null ? null : l10n.benchPlanActionReload,
          onAction: reload,
        ),
        failureBuilder: (context, failed) => BenchFailureWidget.region(
          headline: l10n.benchPlanErrorHeadline,
          failure: failed.failure,
          onRetry: reload,
        ),
        failureBannerBuilder: (context, failed) => BenchFailureWidget.banner(
          headline: l10n.benchPlanErrorHeadline,
          failure: failed.failure,
          onRetry: reload,
        ),
      ),
    );
  }
}

class _PlanBody extends StatelessWidget {
  const _PlanBody({required this.files, required this.statuses});

  final ModelPlanFiles files;
  final Map<String, JobStatus> statuses;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final space = context.space;
    final jobs = files.plan.jobs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DefaultFactRow.plain(
          label: l10n.benchPlanLabelId,
          value: files.plan.planId,
        ),
        for (var i = 0; i < jobs.length; i++) ...<Widget>[
          SizedBox(height: space.gapGroup),
          _JobTile(
            job: jobs[i],
            files: files.filesOf(jobs[i].jobId),
            status: statuses[jobs[i].jobId] ?? JobStatus.pending,
          ),
        ],
      ],
    );
  }
}

class _JobTile extends StatelessWidget {
  const _JobTile({
    required this.job,
    required this.files,
    required this.status,
  });

  final ModelPlanJob job;
  final ModelJobFiles? files;
  final JobStatus status;

  Widget _chip(String label) => switch (status) {
    JobStatus.pending => DefaultStatusChip.neutral(label: label),
    JobStatus.running => DefaultStatusChip.accent(label: label),
    JobStatus.done => DefaultStatusChip.success(label: label),
    JobStatus.failed => DefaultStatusChip.danger(label: label),
    JobStatus.skipped => DefaultStatusChip.caution(label: label),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final space = context.space;
    final files = this.files;
    final bytes = files?.modelBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: DefaultText.titleSmall(
                text: l10n.benchPlanValueJob(job.model, job.variant),
              ),
            ),
            SizedBox(width: space.gapInline),
            _chip(l10n.benchPlanValueStatus(status.wireValue)),
          ],
        ),
        SizedBox(height: space.gapGlyph),
        DefaultText.bodySmall(
          text: files == null
              ? l10n.benchPlanValueRequestsUnknown
              : l10n.benchPlanValueRequests(files.requestCount),
        ),
        DefaultText.bodySmall(
          text: bytes == null
              ? l10n.benchPlanValueModelMissing
              : l10n.benchPlanValueModelPresent(
                  l10n.benchPlanValueSize(bytes ~/ (1024 * 1024)),
                ),
          colour: bytes == null
              ? TextColour.textCaution
              : TextColour.textSecondary,
        ),
      ],
    );
  }
}
