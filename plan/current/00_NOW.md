# dspy.ex — where we are (plain overview)

## Current baseline

As of 2026-12-03, the latest release is **`v0.7.0`** (parity target remains Python DSPy 3.5.0, Elixir-native, with compatibility checks for the five apps that use it).

Since `v0.6.0`, `v0.7.0` ships streaming (composite, parallel, SSE, JSON/XML field streaming, tool progress), OTP hardening Waves 0–4A (PRs #116–#121: `Dspy.TaskSupervisor` across all task and `ReqLLM` stream owner sites, single HTTP retry owner, ETS `Settings`/`LM.Cache`, non-blocking `DiskCache`/`Batcher`), Hex `req_llm ~> 1.31` / `llm_db ~> 2026.11` (removing the `zoi` cap), S055 `Prediction` metric scores, `Adapter.Pipeline` decomposition, and Option A core cleanup (`ToolRegistry`, `InMemoryRetriever`, `VectorStore`, dead stubs removed; `ColBERTv2`/`BootstrapFinetune`/`BetterTogether` quarantined to `extras/`). Minor version `v0.7.0` reflects this breaking dependency and cleanup wave rather than strict M4-only milestone numbering.

Post-`v0.7.0` next items: design note for `forward` context + `Predict`/`Composite` decoupling → S002 `history_suppression` → baseline `.credo.exs` → coordinated consumer lockfile bumps.

The reviewed inventory has 162 rows. Of these, 152 are in scope and 10 are
approved exclusions. Two are done, 66 are partial, and 84 are missing.
See the [recount](UPSTREAM_RECOUNT.md) for the exact Git revisions and scope.

Stabilization shipped as `v0.4.11` at `975d7c6`. Both Docker toolchains, all six
hosted checks, and all five committed-source consumer replays passed. Two consumer
builds reproduced their baseline warnings. The offline Semantic F1 example runs
in CI. The `v0.5.0` M2-a release pairs BootstrapRS with native checkpoint
save and load. Its fresh-process test reproduces an optimized program's requests
and predictions. The [parity queue](PARITY_QUEUE.md) tracks the remaining work.

The `v0.6.0` M3a release covers provider retry handling and opt-in memory and
disk caching. The offline example recovers from a rate limit and reuses the
prediction after an application restart. Disk caching starts with OpenAI
`gpt-4.1-mini`.

On `main`, evaluation callbacks link model calls to the evaluation that
started them, including in parallel workers. The
[offline example](../../examples/offline/evaluation_callbacks_offline.exs)
shows a successful example and a failed one in the same run. Adapter
callbacks report when a phase ends in error and identify the enclosing call.
Tool callbacks also link to the enclosing call and report timeout outcomes.
DSPy diagnostics can be silenced while host logs and callbacks continue.
Opt-in telemetry shares lifecycle IDs with callbacks. Call-scoped history
can retain bounded rendered text alongside successful worker and cache-hit
records. Wider disk cache support remains open.

## Historical milestone notes from September 2026

## 3. How we will get there
Not in one big push, but in **milestones**. Each milestone:
- adds a bundle of features that is useful on its own,
- is proven by a working end-to-end example,
- keeps the 5 existing user projects working.

Order: **most useful for least effort first**, respecting what depends on what. Hard, low-value features come last. Anything that would break existing users comes to you first.
**Approved milestones (2026-09-28):**
1. **M1 Evaluation you can trust** — reliable scores (failures count), results saved/shown as table, standard metrics + data loaders.
2. **M2 Save, inspect, reuse** — optimize once, save, load elsewhere with same behavior; see which LM calls a program made.
3. **M3 Production LM** — clear error types, retries, cache surviving restarts, hooks tracing every call.
4. **M4 Agents & multimodal** — tool agents with image/audio, refine with feedback, XML/BAML output.
5. **M5 Streaming** — answers shown as they are generated (e.g. LiveView).
6. **M6 More optimizers** — real GEPA, KNNFewShot, the rest.
7. *Later pool* — newest 3.3/3.4 features; cut into milestones after scope decisions.
Before M1: crash/timeout hardening (H0b), because M1 builds on it.
Work list per milestone: `PARITY_QUEUE.md`; first milestone outline: `M1_CONTRACT_OUTLINE.md`.
Version numbers show the milestone: M1 = v0.4.x, M2 = v0.5.x, … M6 = v0.9.x (decided by you 2026-09-28).

## 4. What is happening right now
| What | Why | Who | Status |
|---|---|---|---|
| Milestones M1–M6 | so every step delivers something useful | approved by you 2026-09-28 | agreed |
| Security fix: update 3 HTTP libraries with known vulnerabilities (req, mint, hpax) | security first | helper agent Paula, checked by Horst + Greta | **released v0.3.45** (consumers: run `mix deps.update req mint hpax finch`) |
| Crash/timeout hardening (H0b-1): a crash in one parallel piece no longer takes down the caller | stability, prerequisite for M1 | review blocked once (tests didn't really test; 1 real bug), fixed and re-checked | **released v0.3.46** (Greta PASS after 1 block) |

## 5. Done this week
| Version | What users get |
|---|---|
| v0.3.40 | `Dspy.context`: temporarily change settings (e.g. which LM) for one block of code |
| v0.3.41 | `Dspy.BestOfN`: try a program up to N times, keep the best answer |
| v0.3.42 | `Dspy.Parallel`: run many programs/inputs at once |
| v0.3.43 | `Dspy.MultiChainComparison`: compare several reasoning attempts, pick the best |
| v0.3.44 | Settings from `Dspy.context` now also apply inside background work (evaluation, optimizers, tools) |
| v0.3.45 | Security: fixes 14 known vulnerabilities in the HTTP libraries used for every LM call (run `mix deps.update req mint hpax finch` once) |
| v0.3.46 | A crash or timeout in one parallel piece no longer takes down the caller; optimizing no longer crashes when every candidate fails |
| v0.3.47 | Extras security: `httpoison` replaced by `req`, removing 4 more advisories |
| v0.3.48 | Evaluation you can trust the numbers of: failures count into the score, runs stop after 10 errors, true/false metrics finally count, bad input raises instead of lying |
| **v0.4.0** | **M1 opens** — evaluation results you can keep: a proper result struct you can still read the old way, upstream's score percentage, and saving results as CSV or JSON |
| **v0.4.1** | Python-compatible metrics: `answer_exact_match` (with `frac` and answer lists), `answer_passage_match`, and a public `normalize_text` that matches Python exactly |
| **v0.4.2** | `Dspy.majority` — pick the most common answer across several completions, ties going to the earliest, as Python does |
| **v0.4.3** | **Bug fix:** an LM answering `"80%"` for a number field used to be read as 80 and could score a *perfect* 1.0. Now it's a parse failure, matching Python. Also fixed a suite-wide flaky test |

## Incident 2026-09-28 (fixed)
- The automatic checks on GitHub (CI) had been **red since v0.3.42** without anyone noticing: one test file didn't compile on the older Elixir version CI uses (1.19), so CI ran no tests at all. Locally (Elixir 1.20) everything was green.
- **Your released library code was not affected** — the library compiles cleanly on 1.19; it was a test-file ordering bug. Fixed; CI is green again, all 453 tests pass on the CI version.
- Also: two of my plan commits accidentally included unfinished team code; removed from main within the hour, nothing released with it.
- Prevention: every release is now checked on the exact CI version first (`scripts/ci_docker.sh`), and CI must be green before a release counts as done.

## M1 is OPEN — M1-a released as v0.4.0 (2026-09-29)

**33 of 150 symbols.** Foundations complete; the first milestone has begun.

- **Shipped (v0.4.0):** `Evaluate` returns a `%Dspy.Evaluate.Result{}` you can still read the old
  way (`r.mean`, `r[:mean]`, `Map.get/2`, pattern matching), plus upstream's `score` percentage,
  an always-populated `results` list, and saving results as CSV or JSON. Also fixes a v0.3.48
  path where a metric that threw or exited crashed the caller. New dep: `nimble_csv`.
- **Cost, honestly:** four blocking review verdicts, each a real data-integrity defect — a CSV
  header that would have crashed saving any run containing a failure; column order decided by
  the VM's atom table; two silent data-loss bugs; and the two writers disagreeing with each
  other. None reached a release.
- **Shipped since:** M1-b as **v0.4.1**, M1-c as **v0.4.2**, the strict-parsing fix as **v0.4.3**.
- **In progress (2026-09-30):** M1-d (LM-judged metrics) → v0.4.4. Built and verified; the outside
  review blocked it with five findings, three of them repeats of rules already written down.
  **Currently stalled: the home-llm worker launcher cannot discover its model** (the model server
  is up and lists it; Pi's discovery returns nothing). Escalated to you.
  **Contracted and validated behind it:** M1-e (Dataset/DataLoader), blocked first on H15 (string-key audit).
- **M2 groundwork done:** upstream's documented save path is JSON, not pickle — so saving and
  reloading a program is reachable. Only *whole-program* save is pickle, which we declare
  not-applicable (our "whole program" is our code plus a state file).
- **Known, declared:** saving CSV from a QA run whose examples share an `answer` field raises if
  any example failed. That is upstream behaviour; unlike upstream we leave no partial file.

What changed for you: failed examples now count into the score (so **reported numbers can
drop** — they were silently dropped before), evaluation stops at the 10th error across **6**
optimizers, `true`/`false` metrics finally count as 1/0 (they were excluded entirely — a real
bug, since `a == b` is the commonest DSPy metric), and two bad inputs now raise instead of
lying: a metric result that is neither a number nor a boolean, and an empty testset. All four
follow Python DSPy 3.4.0, decided from a probe rather than from preference.

How it was proven, because this one was blocked twice before it passed:
- Greta's verdict on the exact sha, with all **4 mutation sites reproduced in her own clone**
  and restored (`git status --porcelain` empty, 12/12 green after restore) — not taken from the
  worker's report.
- No vacuous test: each optimizer test fails when *its own* site's clause is removed.
- Orphan probe: pending tasks are killed, not leaked, measured two independent ways.
- Gates on the release sha: ci_docker 1.19.5/OTP28 + 1.18.4/OTP27 green, `hex.audit` clean,
  canary 3 PASS / 2 WARN-BASELINE, GitHub CI green.
- **Tooling defect found 2026-09-28 (mine):** `scripts/ci_docker.sh` mounts `$ROOT/.git`,
  which only works in a normal checkout. In a **linked git worktree** `.git` is a pointer
  file, so the mount is empty inside the container and the script cannot run there. The
  gate worker reproduced the script step-for-step via a git object pack instead. That is a
  faithful reproduction, but it is not the script, so the **binding release gate is the
  real `scripts/ci_docker.sh` run in the main checkout at the release sha**; the worktree
  run counts as corroboration.
- **Fixed 2026-09-28 (`2b62e96`):** the script now resolves the real gitdir via
  `git rev-parse --git-common-dir`, which is correct in both a normal checkout and a linked
  worktree. Proven by running it from a worktree — green, where it previously could not start
  at all. The pack-and-shim workaround is obsolete and gate runs can happen in isolation again.
- SEC-2 findings (Horst decided): extras' `hackney` has 4 advisories (1 high) with **no fix reachable** — `httpoison` pins old hackney; `cowlib` has 2 advisories with no fix at all upstream. Decision: replace `httpoison` in extras with `req` (already our core HTTP client) as its own slice; cowlib waits for upstream. Core library is clean.
- Newest Elixir (1.20) in CI: fails on 169 compiler warnings (new type checks) → own cleanup slice before adding it to CI.

## 6. Waiting for you (2026-09-30)

1. **M2-b — how `inspect_history` works.** Python stores history on the module object; Elixir
   modules are immutable values. Recommendation **C**: history travels with the call
   (`inspect_history(result)`, `Dspy.with_history(fn)`). The faithful option would leak memory in
   the way your apps use the library (one `Predict` per request). Full options paper:
   `openspec/changes/m2b-module-history/proposal.md`.
2. **H18 — legacy metrics give wrong answers a perfect score** (was mislabelled "H13"). Two
   answers in a non-Latin script both become empty and "match": 東京 vs 大阪 scores 1.0.
   Recommendation: option 1 + 1b. Package: `plan/research/decisions/2026-09-29-h13-legacy-metrics.md`.
3. **The home-llm worker launcher** — see §4 above. Fix discovery, or allow a temporary other model.

### Earlier (2026-09-28) — nothing was waiting then

All open questions are closed. You handed the last three to me with "infer how Python
would behave and take it from there", so I settled them by running a probe against
Python DSPy 3.4.0 (`uv run tmp/pyck/ck.py`) rather than by preference.

**Decided by you (2026-09-28):** milestones M1→M6 ✓ · Evaluate like Python (failures
count 0, stop after 10 errors) ✓ · skip the 10 Python-only features ✓ · minor version
per milestone ✓ · dependencies/security/toolchain are mine to decide ✓.

*Correction 2026-09-28:* NimbleCSV was previously listed here as approved by you. It was
not — it was a tacit "read as yes" that you never confirmed. It does not need your
approval any more either: you gave me dependency authority, so it is my decision and
I own it. **Decided: NimbleCSV** for `DataLoader.from_csv` (Dashbit, same house as
NimbleOptions/NimblePool, tiny, no transitive deps) rather than a hand-rolled RFC-4180
reader, because CSV quoting is exactly the kind of thing we would get subtly wrong and
then have to maintain forever.

**Decided by me under your standing rules (2026-09-28):**

| # | Question | Decision | Basis |
|---|---|---|---|
| Q1 | Reach of "stop after 10 errors" | 6 optimizers, not 4 — COPRO and GEPA also evaluate internally | your decision, just more places |
| Q2 | Metric returns neither number nor true/false (`nil`, text, a map) | **raise** `Dspy.Evaluate.InvalidMetricResult` at the first bad result | Python raises `TypeError`; probe-verified |
| Q3 | `evaluate` on an empty example list | **raise** `ArgumentError` | Python raises `ValueError`; probe-verified |
| Q-OUT | Saving results to CSV/JSON with ragged rows or non-JSON values | **raise** | Python raises `ValueError`/`TypeError`; probe-verified |

I had recommended the friendlier non-raising option for Q2 and Q-OUT. The probe showed
Python raises in every one of these cases, and "do what Python does" is your standing
rule, so I dropped my own preference. One deviation stays, and is documented in
`docs/COMPATIBILITY.md`: we raise at the *first* bad result, Python only after all LM
calls have finished. Same outcome, ours fails earlier and costs fewer calls.

*(Housekeeping: this section previously numbered two different questions "3".)*

## 7. Standing decisions (yours)
- Dependencies, security, toolchain: Horst decides (2026-09-28). Security fixed promptly; newest versions where possible; don't force users onto the newest Elixir without good reason.
- Greta and Horst drive M1→M6 on their own (2026-09-28). You are asked only for: new dependencies, breaking changes, scope decisions, deviations from Python behavior.
- Python DSPy is the reference: when unsure, do what Python does.
- Pure Elixir: no Python wrapper; anything Python-based needs your approval.
- Jido and LiveView can be added on top later; the library doesn't depend on them.

## Files in this folder
`PLAN.md` detailed plan · `PARITY_QUEUE.md` work list · `STATUS.md` history log · `GAP_ANALYSIS_3.4.0.md` the full count · `GAP_ANALYSIS_2026-05.md` old partial analysis (history).

## Decisions Q2/Q3/Q-OUT (2026-09-28, user: "infer Python behaviour and take it from there")
Evidence: `uv run tmp/pyck/ck.py` against dspy==3.4.0 (committed probe).
- Python: non-numeric metric (None/text/map) -> TypeError, whole run crashes; bool -> OK; metric *raising* -> 0.0 (= our D-U1).
- Python: empty devset -> ValueError. Ragged CSV -> ValueError. Non-JSON value -> TypeError.
- **Decision: follow Python, with clear error messages.** Q2 = ArgumentError on first non-numeric result (new commit replacing 9ce326c/d1736bb); Q3 = keep raise; Q-OUT = raise (P-OUT in M1-a = raise).
