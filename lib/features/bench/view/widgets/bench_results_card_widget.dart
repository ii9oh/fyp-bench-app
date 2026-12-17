/// Card 4, Results: the run files with their row counts, the receiver URL
/// (prefilled from the plan or `--dart-define`), Upload all with a status
/// per file, and the pull command as copyable text (docs/DESIGN.md §8, D13).
///
/// Reads state only: the pull command comes from `providerPullCommand`, and
/// while the platform is not known the card says so rather than guessing
/// one. A refresh that fails keeps the list under a banner. Upload all is
/// disabled while a run is still writing its files.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    hide AsyncData, AsyncError, AsyncLoading, AsyncValue;
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/components/default_card.dart';
import 'package:fyp_bench/core/components/default_code_block.dart';
import 'package:fyp_bench/core/components/default_status_chip.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/components/default_text_field.dart';
import 'package:fyp_bench/core/components/states/default_async_view.dart';
import 'package:fyp_bench/core/components/states/default_empty_state.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';
import 'package:fyp_bench/features/bench/state/notifier_bench.dart';
import 'package:fyp_bench/features/bench/state/notifier_results.dart';
import 'package:fyp_bench/features/bench/state/state_results.dart';
import 'package:fyp_bench/features/bench/view/widgets/bench_failure_widget.dart';

/// The Results card.
class BenchResultsCardWidget extends ConsumerStatefulWidget {
  /// Creates the card.
  const BenchResultsCardWidget({super.key});

  /// Key on the Upload all button, for tests.
  static const Key uploadKey = ValueKey<String>('bench.results.upload');

  @override
  ConsumerState<BenchResultsCardWidget> createState() =>
      _BenchResultsCardWidgetState();
}

class _BenchResultsCardWidgetState
    extends ConsumerState<BenchResultsCardWidget> {
  late final TextEditingController _url = TextEditingController(
    text: ref.read(providerResults).receiverUrl,
  );

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final space = context.space;
    final s = ref.watch(providerResults);
    final notifier = ref.read(providerResults.notifier);
    // The plan can prefill the URL after the field was built.
    ref.listen<String>(providerResults.select((r) => r.receiverUrl), (_, url) {
      if (_url.text != url) _url.text = url;
    });
    final pullCommand = ref.watch(providerPullCommand);
    final runActive = ref.watch(
      providerBench.select((b) => b.status.isActive),
    );
    final failure = s.failure;
    void retry() => unawaited(notifier.refresh());

    return DefaultCard.titled(
      title: l10n.benchResultsTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          DefaultText.label(text: l10n.benchResultsLabelFiles),
          SizedBox(height: space.gapStack),
          DefaultAsyncView<List<ModelResultFile>>(
            state: s.files,
            loadingLabel: l10n.commonLoading,
            builder: (context, files) => _Files(files: files, state: s),
            emptyBuilder: (context, empty) => DefaultEmptyState(
              reason: empty.reason,
              headline: l10n.benchResultsEmptyHeadline,
              body: l10n.benchResultsEmptyBody,
            ),
            failureBuilder: (context, failed) => BenchFailureWidget.region(
              headline: l10n.benchResultsTitle,
              failure: failed.failure,
              onRetry: retry,
            ),
            failureBannerBuilder: (context, failed) =>
                BenchFailureWidget.banner(
                  headline: l10n.benchResultsTitle,
                  failure: failed.failure,
                  onRetry: retry,
                ),
          ),
          SizedBox(height: space.gapGroup),
          DefaultTextField.url(
            label: l10n.benchResultsLabelReceiver,
            hint: l10n.benchResultsHintReceiver,
            controller: _url,
            onChanged: notifier.setReceiverUrl,
          ),
          if (failure != null) ...<Widget>[
            SizedBox(height: space.gapStack),
            DefaultText.bodySmall(
              text: l10n.benchResultsReceiverMissing,
              colour: TextColour.textCaution,
            ),
          ],
          SizedBox(height: space.gapGroup),
          DefaultButton.primary(
            key: BenchResultsCardWidget.uploadKey,
            label: l10n.benchResultsActionUpload,
            isBusy: s.isUploading,
            isFullWidth: true,
            onPressed: s.isUploading || runActive || s.files.valueOrNull == null
                ? null
                : () => unawaited(notifier.uploadAll()),
          ),
          if (runActive) ...<Widget>[
            SizedBox(height: space.gapStack),
            DefaultText.bodySmall(
              text: l10n.benchResultsHintRunActive,
            ),
          ],
          SizedBox(height: space.gapGroup),
          DefaultText.label(text: l10n.benchResultsLabelPull),
          SizedBox(height: space.gapStack),
          if (pullCommand == null)
            DefaultText.bodySmall(
              text: l10n.benchResultsPullUnavailable,
            )
          else
            DefaultCodeBlock(
              code: pullCommand,
              copyLabel: l10n.benchResultsActionCopy,
              copiedLabel: l10n.benchResultsCopied,
            ),
        ],
      ),
    );
  }
}

class _Files extends StatelessWidget {
  const _Files({required this.files, required this.state});

  final List<ModelResultFile> files;
  final StateResults state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final space = context.space;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final file in files)
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: space.gapStack),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      DefaultText.mono(text: file.name),
                      DefaultText.caption(
                        text: l10n.benchResultsValueRows(file.lines),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: space.gapInline),
                _UploadChip(status: state.uploadOf(file.name)),
              ],
            ),
          ),
      ],
    );
  }
}

class _UploadChip extends StatelessWidget {
  const _UploadChip({required this.status});

  final UploadStatus status;

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.benchResultsValueUpload(status.wireValue);
    return switch (status) {
      UploadStatus.idle => DefaultStatusChip.neutral(label: label),
      UploadStatus.uploading => DefaultStatusChip.accent(label: label),
      UploadStatus.uploaded => DefaultStatusChip.success(label: label),
      UploadStatus.failed => DefaultStatusChip.danger(label: label),
    };
  }
}
