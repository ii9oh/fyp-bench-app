/// The Results card's state: the run files, the receiver URL and each
/// file's upload (docs/DESIGN.md §8 card 4, D13).
library;

import 'package:flutter/foundation.dart';
import 'package:fyp_bench/core/async/model_async.dart';
import 'package:fyp_bench/core/result/result_of.dart';
import 'package:fyp_bench/features/bench/models/model_plan_files.dart';

/// One file's upload.
enum UploadStatus {
  /// Not uploaded in this session.
  idle,

  /// On its way.
  uploading,

  /// The receiver confirmed the bytes and lines.
  uploaded,

  /// Refused or unreachable; see `StateResults.uploadFailures`.
  failed;

  /// The value the `benchResultsValueUpload` l10n `select` keys on.
  String get wireValue => name;
}

/// The results state.
@immutable
class StateResults {
  /// Creates the state.
  const StateResults({
    this.files = const AsyncLoading<List<ModelResultFile>>(),
    this.uploads = const <String, UploadStatus>{},
    this.uploadFailures = const <String, ModelFailure>{},
    this.receiverUrl = '',
    this.receiverEdited = false,
    this.failure,
  });

  /// The files in `results/`.
  final ModelAsync<List<ModelResultFile>> files;

  /// Upload status by file name.
  final Map<String, UploadStatus> uploads;

  /// Why an upload failed, by file name.
  final Map<String, ModelFailure> uploadFailures;

  /// The receiver URL in the field.
  final String receiverUrl;

  /// Whether the person typed the URL (then the plan no longer prefills it).
  final bool receiverEdited;

  /// Why Upload all was refused (no receiver URL).
  final ModelFailure? failure;

  /// Whether an upload is in progress.
  bool get isUploading => uploads.values.contains(UploadStatus.uploading);

  /// The upload status of [name].
  UploadStatus uploadOf(String name) => uploads[name] ?? UploadStatus.idle;

  /// A copy with the given fields replaced. [failure] is cleared only by
  /// [withoutFailure].
  StateResults copyWith({
    ModelAsync<List<ModelResultFile>>? files,
    Map<String, UploadStatus>? uploads,
    Map<String, ModelFailure>? uploadFailures,
    String? receiverUrl,
    bool? receiverEdited,
    ModelFailure? failure,
  }) => StateResults(
    files: files ?? this.files,
    uploads: uploads ?? this.uploads,
    uploadFailures: uploadFailures ?? this.uploadFailures,
    receiverUrl: receiverUrl ?? this.receiverUrl,
    receiverEdited: receiverEdited ?? this.receiverEdited,
    failure: failure ?? this.failure,
  );

  /// A copy with no [failure].
  StateResults withoutFailure() => StateResults(
    files: files,
    uploads: uploads,
    uploadFailures: uploadFailures,
    receiverUrl: receiverUrl,
    receiverEdited: receiverEdited,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StateResults &&
          other.files == files &&
          mapEquals(other.uploads, uploads) &&
          mapEquals(other.uploadFailures, uploadFailures) &&
          other.receiverUrl == receiverUrl &&
          other.receiverEdited == receiverEdited &&
          other.failure == failure;

  @override
  int get hashCode => Object.hash(
    files,
    Object.hashAllUnordered(uploads.entries.map((e) => (e.key, e.value))),
    Object.hashAllUnordered(
      uploadFailures.entries.map((e) => (e.key, e.value)),
    ),
    receiverUrl,
    receiverEdited,
    failure,
  );

  @override
  String toString() => 'StateResults($files, ${uploads.length} uploads)';
}
