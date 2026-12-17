# ADR 0003 — app_en.arb is the l10n template

**Status:** accepted (2026-10-20)

**Context.** The house template is `app_ar.arb` (Arabic-first products). FYP Bench is an English research tool.

**Decision.** `app_en.arb` is the template, and `app_ar.arb` carries every key, so the bilingual and RTL discipline (directional APIs, `ar` widget tests) stays intact at negligible cost.
