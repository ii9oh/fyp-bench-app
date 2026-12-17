/// The HARNESS commands the app shows as copyable text (docs/DESIGN.md §6.3,
/// D13). Pure: no I/O, so the view reaches it through state, never a repo.
library;

/// The command that pulls `fyp_bench/results/` from a phone running
/// [platform] (`android` or `ios`) to the Mac, run in HARNESS.
String pullCommandFor(String platform) => 'scripts/app_pull.sh $platform';
