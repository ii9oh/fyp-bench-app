# ADR 0001 — House style follows Nuvai-CRM-App, not the global Provider default

**Status:** accepted (2026-10-20)

**Context.** The owner asked for the app to be built "exactly" in his way, pointing at `Nuvai-CRM/docs/app-dna`. The global `~/.claude/CLAUDE.md` says Provider + ChangeNotifier for Jai-family apps. The Nuvai build pack (ADR 0008 there) supersedes app-dna on three points: semantic tokens through one ThemeExtension, Riverpod `Notifier` (not `StateNotifier`), and no codegen.

**Decision.** Precedence is: live Nuvai-CRM-App code, then Nuvai `docs/build`, then `docs/app-dna`. That means Riverpod 3 `Notifier` with hand-written immutable state, sealed `ModelAsync`/`ResultOf`, prefixed class and file names, one ThemeExtension, ARB l10n, and very_good_analysis with strict modes.

**Consequences.** Bloc/cubit from the VGV template are removed. Flavors are removed because the house style has a single `main.dart` → `bootstrap()`.
