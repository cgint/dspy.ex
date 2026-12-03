# Status

> **2026-12-03 — `v0.7.0` OTP hardening, Hex `req_llm 1.31` upgrade, and core cleanup.**
> PRs #116–#121 landed Waves 0–4A (all `Task.async`/`Task.async_stream` sites and `ReqLLM` stream owners supervised under `Dspy.TaskSupervisor` with bounded shutdown escalation; 16× OpenAI `429` retry amplification removed; ETS reads for `Settings`/`LM.Cache` and non-blocking `DiskCache`/`Batcher` I/O; `:file.sync/1` on checkpoints), replaced the `req_llm` git pin with Hex `~> 1.31` (`llm_db ~> 2026.11`, removing the `zoi` cap), decomposed `Adapter.Pipeline`, shipped S055 `Prediction` metric score normalization, deleted unused singletons/stubs (`ToolRegistry`, `InMemoryRetriever`, `VectorStore`, `OpenAIEmbeddings`, `ChromaDB`), and quarantined `ColBERTv2`, `BootstrapFinetune`, and `BetterTogether` to `extras/`.
> Cut tag `v0.7.0`.
> **Post-`v0.7.0` backlog:** (1) design note for `forward` context propagation (avoiding collision with public `Dspy.Context`) + `Predict`/`Composite` decoupling and declared struct fields; (2) S002 `history_suppression` in its own PR; (3) baseline `.credo.exs`; (4) secondary P2s (`BootstrapFewShot` chunk timeout, `DiskCache` publish serialization, `Batcher` hung worker timeout) and coordinated consumer lockfile upgrades.

> **S059 and S060, corpus embedding retrieval.** An immutable index
> uses `Dspy.Embedder` for exact text retrieval. Results carry passages
> and corpus indices, with similarity scores in the scored view.
> A native JSON checkpoint restores the prepared vectors and index
> settings with a caller-supplied embedder. Explicit query batches retain
> input order and use the index's configured embedder batch size.
> An opt-in batcher groups concurrent queries under one linked process.
> Approximate search and Python index-file exchange remain open.

> **M6, KNNFewShot.** The optimizer builds one neighbor index and
> prepares demos for each query. Bootstrap acceptance metrics receive
> the original training labels. The [offline example](../../examples/offline/knn_few_shot_offline.exs)
> verifies two different demo selections. Trace-aware metrics remain open.

> **M6, nearest-neighbor lookup.** `Dspy.KNN` embeds each training input
> projection once. Queries use dot product and return the original
> examples. The native numeric and tie rules are documented.

> **H13, trace-aware metrics.** BootstrapRS, BootstrapFewShot, and
> KNNFewShot can score a teacher prediction using the successful
> predictor calls from that attempt. Candidate scoring in Evaluate passes
> `nil` to the same arity-three metric. KNNFewShot metrics receive the
> exact indexed neighbor.

> **S087, batch bootstrap traces.** Successful trace records retain their
> original input indices when the caller skips failed rows. An optional
> metric sees each successful attempt's trace in its worker. Opt-in parse
> failure records retain earlier steps and identify the exact failing slot.
> Crash capture and partial-format scoring remain open.

> **M6, GEPA instruction reflection.** An opt-in reflection LM proposes
> changes for typed predictor slots. The default selects one slot per
> round. `component_selector: :all` combines updates to observed slots
> in one candidate from a shared training minibatch. A custom selector
> can choose an ordered subset using bounded observations from that batch.
> The budgeted search keeps candidates that improve held-out scores. The offline example
> verifies that improvement. Opt-in Pareto selection can revisit a
> lower-mean validation specialist after it improves a shared training
> minibatch. The objective frontier uses named metric means to find
> specialists. The hybrid frontier also includes scalar row leaders, and
> the Cartesian frontier tracks reported row and objective pairs. All
> frontiers return the highest scalar validation score.
> Opt-in merges combine compatible candidates with a common
> ancestor and compare both parents on a shared validation subset.
> Opt-in format feedback can revise the failed predictor using a bounded
> malformed completion and adapter guidance. A custom instruction
> proposer can supply typed-slot updates without a reflection LM.
> The configurable LM-driven proposer supports reference skills, custom
> instructions and adapters, and one correction for oversized drafts.
> It can also include declared training images with numbered references
> or typed training history with shortened tool results in the reflection
> request. Upstream optimizer-state and advanced evaluation policies
> remain open.

> **M6, InferRules.** The optimizer bootstraps once, induces rules for
> each typed predictor slot from training examples, and ranks candidates
> on held-out rows. A context-limit retry removes the last training row
> and uses a fresh induction rollout.

> **M6, BootstrapFinetune.** Teacher traces produce Chat training
> conversations attributed by exact predictor slot. A caller-supplied
> LM training callback handles each group, and the student receives
> the trained bindings as one immutable update.

> **M6, BetterTogether.** Named prompt and weight optimizers compose
> in a strategy. Stages use the latest program and preserve trained
> bindings. Candidate results retain validation scores and any stopped
> stage outside the program struct.

> **S029, ColBERTv2 server search.** A configured retriever value
> supports ranked GET and JSON POST queries, with metadata or passage
> strings. Real loopback HTTP verifies the request and response
> contracts. Local indexing and request caching remain open.

> **S061, retrieval modules.** An immutable retrieval module supports
> configured ColBERTv2 values, existing retriever modules, and callable
> backends. It uses the usual module call lifecycle and returns ordered
> passages from a local or ambient retriever binding.

> **M4, multipart image splicing.** Separate marker-bearing text parts
> share one ordered stream of typed images. A count mismatch strips the
> markers and appends each supplied image once before new attachments.

> **M5, status messages and exit example.** `streamify/2` accepts a
> lifecycle status provider. The [offline ChainOfThought example](../../examples/offline/chain_of_thought_streaming_offline.exs)
> emits status and field chunks, returns the validated prediction, and
> verifies worker cleanup after an early halt. Loopback tests prove HTTP
> cancellation with status enabled. Broader listener and adapter parity
> remain open.

> **M5, composite Chat listeners.** Named slots can stream independently
> inside one program worker. Slots omitted from the selection still run
> ordinary inference. Each selected call closes its own fields on success.
> Wider adapter support remains open.

> **M5, parallel program streaming.** Managed predictor calls share
> consumer demand and keep per-invocation field IDs. The final prediction
> retains ordered parallel results. Cancellation stops active tasks.

> **M5, XML field streaming.** Standalone and composite XML predictors
> stream selected plain strings with their literal text and whitespace
> preserved. Structured siblings still use the ordinary XML reader.

> **M5, structured JSON transport.** Raw JSONAdapter streams on ReqLLM
> OpenAI keep the full output contract and the configured output mode.
> The ordinary adapter validates the final JSON prediction.

> **M5, selected JSON fields.** Plain strings emit decoded prefixes from
> bare JSON. All prefixes must match the final validated values before
> the stream emits field end markers and the prediction.

> **M5, tool progress.** A status provider can format tool start and end
> events in the program worker. The built-in provider emits generic tool
> messages. Existing formatters keep their module and LM events.

> **Tool task ownership.** An exiting caller stops its direct tool task,
> even if the tool traps exit signals. This covers an active tool in a
> cancelled program stream and preserves ordinary timeouts and results.

> **M5, Chat field listeners.** `streamify/2` can select plain string
> fields on a standalone ChatAdapter predictor. Field events preserve
> output order across split markers and retain the ordinary final
> prediction.

> **M5, program streaming.** `Dspy.streamify/2` wraps standalone
> Predict and ChainOfThought in a lazy enumerable. The consumer receives
> raw deltas and the normal parsed result. Loopback tests verify incremental
> delivery and socket closure on early halt or consumer death. Field
> listeners, status events, and the milestone exit example remain open.

> **M5, streaming transport.** `Dspy.LM.stream_generate/3` delivers text
> deltas and the final normalized response. A monitored ReqLLM owner closes
> the HTTP stream on caller exit. Loopback tests cover startup cleanup,
> incremental delivery, cancellation, and exclusion of request text and
> credentials from cancellation logs.
> Program streaming, field listeners, and status events remain open.

> **M4b, XML adapter.** Opt-in XML outputs support typed records, arrays, and dictionaries with literal string leaves. Repeated list fields preserve item order across intervening fields. Record unions decode native XML when the value has a unique valid interpretation. Mixed string and record unions distinguish literal markup from record tags by line framing. Union demos use JSON inside field tags. XML also replays typed user turns, images, attachments, and completed tool exchanges. The [offline example](../../examples/offline/structured_react_refine_offline.exs) verifies a typed output retry on both Chat and XML with the same image-bearing tool history.

> **M4a, structured ReAct and Refine.** Refine uses distinct rollouts, a per-call failure allowance, and optional slot-specific advice through a caller-bound LM. A bounded report contains declared fields. Advice lasts one attempt and survives its output retries. The [offline example](../../examples/offline/structured_react_refine_offline.exs) replays image-bearing ReAct history, validates a submit call, and exercises a Refine feedback retry.

> **M3b, tracing, logging, and history.** Evaluation, module, LM, adapter, and tool callbacks carry parent IDs through captured contexts. Opt-in telemetry uses the same IDs and emits allowlisted lifecycle events, native durations, and selected counters. Scoped history captures successful worker and cache-hit calls independently of VM-wide history, with optional bounded text. DSPy diagnostics can be silenced independently of host logs and callbacks. The [offline example](../../examples/offline/evaluation_callbacks_offline.exs) correlates a captured prompt and completion with the successful worker's LM event in a two-row evaluation.

> **M3a, `v0.6.0`.** Provider retries preserve the original error tuples. The bounded memory cache and opt-in disk store support restart-safe response reuse on the verified OpenAI Responses route. The [offline example](../../examples/offline/provider_retry_disk_cache_offline.exs) recovers from a 429 and returns the same prediction without a provider request after `:dspy` restarts. Wider disk eligibility, public error types, lifecycle hooks, and history remain open.

> **Current baseline, 2026-11-21.** The [DSPy 3.5.0 recount](UPSTREAM_RECOUNT.md) is independently reviewed against Elixir commit `07e3cb2`. Stabilization shipped as `v0.4.11` at `975d7c6` after both Docker legs, all six hosted checks, a scratch Git-tag install, and five committed-source consumer replays. Three apps compiled cleanly and two reproduced their baseline warnings. [Release PR](https://github.com/cgint/dspy.ex/pull/14)

> **M2-a, `v0.5.0`.** `Predict` and `ChainOfThought` accept stored LM and generation config, with call-specific config overlays. H16 gives core sampling explicit random state. BootstrapRS ranks candidates and applies demos by slot in composite programs. `Dspy.Module` can list, update, and reset predictors by slot and read or bind a shared LM. Native JSON v1 restores learned state into caller-built programs with named LM bindings, as approved on 2026-11-21. A fresh-process BootstrapRS test reproduces the learned program's requests and prediction. Trace-aware metrics remain open. The public history counterpart ships as scoped capture in M3b. [Program-state contract](../../openspec/changes/m2a-save-load-state/proposal.md)

Goal: Build an **Elixir-native port** of upstream **Python DSPy** (`../dspy`) that is **adoption-first**: stable `Predict`/`ChainOfThought`, robust output parsing, deterministic evaluation, proven parameter-based teleprompters, provider access via **`req_llm`**, and persistence of optimized programs. (Orchestration/UI remain optional and live outside core.)

North star docs:
- `AGENTS.md` (entry point)
- `plan/NORTH_STAR.md`
- `plan/RELEASE_MILESTONES.md`
- `plan/INTERFACE_COMPATIBILITY.md`
- `plan/current/GAP_ANALYSIS_2026-05.md` (R3 upstream alignment matrix)
- `plan/PORTING_CHARTER.md`
- `plan/STRATEGIC_ROADMAP_DSPY_PORT.md`
- `plan/REFERENCE_DSPY_INTRO.md`
- `plan/QUALITY_BAR.md`
- `agent/MEMORY.md` (context window)
- `agent/SOUL.md` (agent operating principles)

## Releases
- Current recommended stable tag: `v` + repo-root `VERSION` (see `docs/RELEASES.md`)

## User-centric OSS posture
- **Docs are evidence-backed**: `docs/OVERVIEW.md` should only claim what has deterministic proof artifacts.
- **Pin tags for stability**: `main` moves quickly; semver tags are the user contract.
- **Safe + quiet defaults**: no surprise provider overrides; no noisy logging by default; integration/network tests are opt-in.
- **Contributions are product work**: small, reviewable diffs; tests-as-spec; keep core minimal and move heavy/optional concerns into `extras/`.

## Loop status
- Loop state: ACTIVE — R3 upstream alignment / structured parity audit
- Active control artifact: `plan/current/GAP_ANALYSIS_2026-05.md`
- Current slice: **Coverage hardening 1–4** — implementation checkpoint complete, pending final verification
  - Slice 1 parameter/state safety tests added; no implementation fixes required.
  - Slice 2 / R3.2 teleprompter parity audit complete: BootstrapFewShot fixed/covered; MIPROv2 classified partial/not directly applicable; GEPA classified divergent/covered subset.
  - Slice 3 adapter pipeline edge-case tests added; malformed native tool calls now surface explicit merge errors.
  - Slice 4 0%-coverage module audit persisted in `plan/COVERAGE_AUDIT_2026-05.md`.
- Backlog (ordered):
  - [x] R3.1: Inspect and test P0 upstream parity items in `plan/current/GAP_ANALYSIS_2026-05.md`
  - [x] R3.1: Implement only the minimal core contract fixes justified by failing/missing tests
  - [x] R3.1: Update `plan/INTERFACE_COMPATIBILITY.md` for any deliberate divergence (none required; attachment input remains an existing documented multimodal escape hatch)
  - [x] Coverage hardening slice 1: parameter/state safety tests
  - [x] Coverage hardening slice 2 / R3.2: Teleprompter parity audit (`BootstrapFewShot`, `MIPROv2`, `GEPA`)
  - [x] Coverage hardening slice 3: adapter pipeline edge-case tests
  - [x] Coverage hardening slice 4: 0%-coverage module audit
  - [ ] R3.3: OSS hardening docs (`SECURITY.md`, AI contribution policy) if still aligned with release posture
  - [x] Contribution UX: add `CONTRIBUTING.md` + GitHub issue templates + minimal repro guidance
  - [x] Curate examples: clearly separate “official deterministic” examples from experimental scripts (reduce onboarding noise)
  - [x] Core scope audit: moved unproven/experimental modules out of core `lib/` into `extras/dspy_extras/unsafe/quarantine/`
  - [x] Teleprompt parity: COPRO + MIPROv2 proven + promoted back into core (Predict + ChainOfThought)
  - [x] Provider parity: add more opt-in `:integration`/`:network` smoke tests + docs updates
  - [x] Optional local inference: add `Dspy.LM.Bumblebee` (runtime-gated; no core deps)
  - [x] Add opt-in integration smoke test for Bumblebee + default exclude `:integration`/`:network` in `mix test`
  - [x] R0 acceptance tests: port `simplest/simplest_dspy.py` behavior into `test/acceptance/*`
  - [x] R0 acceptance tests: port `simplest/simplest_dspy_with_signature_onefile.py` behavior (JSON-ish structured output expectations)
  - [x] Add string-signature convenience: `Dspy.Predict.new("input -> output")`
  - [x] Add GEPA to the teleprompter roadmap (spec + tests) and de-emphasize Jido in planning docs
  - [x] Next: GEPA toy improvement acceptance test (baseline < optimized with seed)
  - [x] Next: decide whether to refactor legacy teleprompters away from dynamic modules
  - [x] Replace noisy `IO.puts` in teleprompters with Logger + verbosity flag
  - [x] R1: Harden `Evaluate` (per-example results via `return_all: true`; quiet `cross_validate/4`) + add deterministic `Trainset.split/2` + `Trainset.sample/3` tests
  - [x] SIMBA improvement acceptance test (seeded; baseline < optimized)
  - [x] Standardize teleprompter error shapes (no bare strings; tagged tuples)
  - [x] Program parameter persistence (export/apply parameters for optimized programs)
  - [x] ChainOfThought parity: arrow signatures + attachments request parts + teleprompt parameters
  - [x] LabeledFewShot supports `%Dspy.ChainOfThought{}` (via `predict.examples` parameter)
  - [x] SIMBA supports `%Dspy.ChainOfThought{}` (via `predict.instructions` parameter)
  - [x] Ensemble teleprompt returns a struct program (no runtime modules) + deterministic improvement proof
  - [x] Add unit tests for `Dspy.Teleprompt.Util.set_parameter/4`
  - [x] Provider-layer acceptance tests (ReqLLM default wiring + “real provider” smoke behind tags)
  - [x] Clean up top-level `Dspy` moduledoc to avoid overpromising
  - [x] JSON-friendly parameter export/import (`Dspy.Parameter.encode_json!/1`, `decode_json/1`)
  - [x] File helpers for parameter persistence (`Dspy.Parameter.write_json!/2`, `read_json!/1`)
- Evidence:
  - Evidence file: `plan/COVERAGE_AUDIT_2026-05.md` (0%/near-0% coverage classification and recommendations)
  - Evidence file: `test/adapter_pipeline_edge_cases_test.exs` (adapter pipeline edge cases: invalid adapter requests, attachment target failures, LM retry, malformed native tool calls)
  - Evidence file: `test/r3_2_teleprompter_parity_test.exs` (R3.2 teleprompter parity: BootstrapFewShot metric threshold and seed -1 natural order, MIPROv2 deterministic demo-selection guard, GEPA finite-candidate subset)
  - Evidence file: `test/parameter_state_safety_test.exs` (parameter/state safety: malformed JSON/payloads, unsupported program handling, invalid apply no-mutation, file persistence errors)
  - Evidence file: `test/r3_1_core_contract_hardening_test.exs` (R3.1 core contract hardening: duplicate fields including cross input/output collisions, typed inputs, CoT rationale/reasoning semantics, empty/nil LM responses, JSON non-ASCII)
  - Evidence file: `test/acceptance/simplest_predict_test.exs`
  - Evidence file: `test/acceptance/json_outputs_acceptance_test.exs`
  - Evidence file: `test/acceptance/simplest_contracts_acceptance_test.exs`
  - Evidence file: `test/acceptance/simplest_transcription_acceptance_test.exs`
  - Evidence file: `test/acceptance/chain_of_thought_acceptance_test.exs`
  - Evidence file: `test/acceptance/chain_of_thought_attachments_acceptance_test.exs`
  - Evidence file: `test/acceptance/req_llm_predict_acceptance_test.exs`
  - Evidence file: `test/integration/req_llm_predict_integration_test.exs`
  - Evidence file: `test/lm/request_defaults_test.exs`
  - Evidence file: `lib/dspy/signature.ex` (arrow signatures + `int`/`:integer` parsing)
  - Evidence file: `lib/dspy/predict.ex` (accept string signatures)
  - Evidence file: `lib/dspy.ex` (public surface + moduledoc aligned to proven slices)
  - Evidence file: `lib/dspy/lm.ex` (applies Settings defaults to request maps)
  - Evidence file: `lib/dspy/settings.ex` (Settings defaults for generation opts)
  - Evidence file: `plan/GEPA.md`
  - Evidence file: `plan/diagrams/gepa_flow.d2`
  - Evidence file: `plan/diagrams/gepa_flow.svg`
  - Evidence file: `lib/dspy/teleprompt/gepa.ex` (toy GEPA implementation)
  - Evidence file: `test/teleprompt/gepa_test.exs` (contract tests)
  - Evidence file: `test/teleprompt/gepa_improvement_test.exs` (toy improvement acceptance)
  - Evidence file: `test/teleprompt/gepa_chain_of_thought_improvement_test.exs`
  - Evidence file: `lib/dspy/teleprompt/util.ex` (parameter-based mutation helpers + verbosity-gated Logger)
  - Evidence file: `test/teleprompt/util_test.exs`
  - Evidence file: `test/teleprompt/labeled_few_shot_improvement_test.exs`
  - Evidence file: `test/teleprompt/labeled_few_shot_chain_of_thought_improvement_test.exs`
  - Evidence file: `test/teleprompt/labeled_few_shot_generic_program_test.exs`
  - Evidence file: `test/teleprompt/simba_improvement_test.exs`
  - Evidence file: `test/teleprompt/simba_chain_of_thought_improvement_test.exs`
  - Evidence file: `test/teleprompt/error_shapes_test.exs`
  - Evidence file: `lib/dspy/teleprompt/labeled_few_shot.ex` (no dynamic module creation)
  - Evidence file: `lib/dspy/teleprompt/ensemble.ex` (struct-based; no runtime modules)
  - Evidence file: `plan/CORE_SCOPE_AUDIT.md` (core scope + quarantine rationale)
  - Evidence file: `plan/diagrams/core_scope_triage.d2`
  - Evidence file: `plan/diagrams/core_scope_triage.svg`
  - Evidence file: `test/teleprompt/ensemble_program_test.exs`
  - Evidence file: `test/teleprompt/ensemble_compile_improvement_test.exs`
  - Evidence file: `test/teleprompt/ensemble_chain_of_thought_improvement_test.exs`
  - Evidence file: `test/bootstrap_few_shot_smoke_test.exs`
  - Evidence file: `test/teleprompt/bootstrap_few_shot_chain_of_thought_improvement_test.exs`
  - Evidence file: `test/teleprompt/bootstrap_few_shot_determinism_test.exs`
  - Evidence file: `lib/dspy/application.ex` (library-first startup)
  - Evidence file: `lib/dspy/evaluate.ex` (`return_all: true` items + quiet `cross_validate/4`)
  - Evidence file: `test/evaluate_detailed_results_test.exs`
  - Evidence file: `test/trainset_test.exs`
  - Evidence file: `lib/dspy/module.ex` (`export_parameters/1` + `apply_parameters/2`)
  - Evidence file: `lib/dspy/parameter.ex` (JSON-friendly parameter export/import)
  - Evidence file: `test/module_parameter_persistence_test.exs`
  - Evidence file: `test/module_parameter_json_persistence_test.exs`
  - Evidence file: `test/module_parameter_json_persistence_chain_of_thought_test.exs`
  - Evidence file: `test/parameter_file_persistence_test.exs`
  - Evidence file: `examples/parameter_persistence_json_offline.exs`
  - Evidence file: `examples/chain_of_thought_teleprompt_persistence_offline.exs`
  - Evidence file: `examples/chain_of_thought_simba_persistence_offline.exs`
  - Evidence file: `examples/ensemble_offline.exs`
  - Evidence dir: `extras/dspy_extras/` (optional Phoenix/"godmode"/GenStage/legacy HTTP modules)
  - Evidence file: `docs/BUMBLEBEE.md` (local inference notes)
  - Evidence file: `docs/PROVIDERS.md`
  - Verification: `mix test`

Current health:
- `mix test` passes.
- App startup is **library-first by default**.
- Phoenix/LiveView + GenStage + HTTP clients were moved out of the core library into an **opt-in** package: `extras/dspy_extras`.
  - Core `:dspy` no longer depends on Phoenix/GenStage/HTTPoison.

Execution checklist (iterate/commit-friendly):
- Loop automation now includes an LLM review gate before commits (see `scripts/loop_review.sh`).
- [x] Document “Jido v2 exists but not yet” + local checkout at `../jido`
- [x] Decide provider layer: `req_llm` (no in-house provider maintenance)
- [x] Keep web UI out of DSPy core (separate package/app later)
- [x] Add missing deps so current tree compiles (`Phoenix.*`, `GenStage`, `HTTPoison`)
- [x] Add minimal `config/*.exs` so tooling like `./precommit.sh` can run
- [x] Restore `mix test` from clean checkout
- [x] Remove/avoid key compile warnings that break `--warnings-as-errors` (back-compat `Dspy.LM.generate/3`, fix unused vars/aliases)
- [x] Run `./precommit.sh` cleanly (passes; see notes below)
- [x] Add/extend tests for “LM call shape” (prompt+opts → request-map normalization)
- [x] Create a “tooling/health unblock” checkpoint commit
- [x] Introduce `req_llm` adapter (`Dspy.LM.ReqLLM`) + tests
- [x] Make `Dspy.LM.generate/3` return text (legacy compatibility)
- [x] Migrate LM call sites to request maps (stop using prompt+opts internally)
- [x] Make `Predict` expose `parameters/1` + `update_parameters/2` (teleprompt-friendly)
- [x] Add deterministic `Predict` → `Evaluate` golden-path test with a mock LM
- [x] Make `BootstrapFewShot` teleprompter run end-to-end (no dynamic modules) + add smoke test proving improvement
- [x] Add R0 acceptance tests derived from the external `dspy-intro` workflow suite (see `plan/REFERENCE_DSPY_INTRO.md`)
- [x] Add “string signature” convenience (`Dspy.Predict.new("input -> output")`) to match Python DSPy usage
- [x] Extract optional Phoenix/"godmode"/GenStage/legacy HTTP modules into `extras/dspy_extras` and clean up core deps
- [ ] (Optional) Decide whether `extras/dspy_extras` should become its own published Hex package or remain in-tree only

Success criteria:
- Planning docs in `plan/` clearly state that Jido integration targets **Jido v2** (`2.0.0-rc.1` on Hex) and that `../jido` is the main-branch checkout.
- An implementation plan exists for sequencing DSPy-core vs Jido integration work.
- `dspy.ex` remains library-only; any web UI lives in a separate package/app.
- Low-level LLM provider access is delegated to `req_llm` via an adapter.

Decisions (with rationale):
- Document Jido v2 as the target line (avoids building new work on the soon-deprecated v1.x branch).
- Keep `dspy.ex` library-only; avoid bundling Phoenix/web concerns (matches upstream DSPy and reduces maintenance).
- Use `req_llm` as the provider layer to avoid maintaining LLM HTTP APIs inside `dspy.ex` (two-layer model: high-level default + low-level escape hatch contained to the adapter).
- Do **not** base DSPy core on Jido v2 yet; keep Jido as an **optional integration layer** (reduces coupling while DSPy core APIs/teleprompters are still settling, and keeps the core portable to non-Jido runtimes).

Open questions:
- Do we want a separate repo/package for `dspy_jido`, or keep it in-tree initially?
- Should `dspy.ex` ship only `Dspy.LM.ReqLLM`, or also keep other LM adapters as optional add-ons?
- What “runtime” primitives must be first-class in core (cancellation, retries, timeouts, progress/events), and which can remain an adapter concern (e.g., Jido runner)?
- Given `dspy.ex` already uses GenServer/OTP patterns, should we (a) keep OTP-first and add a thin Jido runner later, or (b) refactor optimization runs into pure “plans” that can be executed by either OTP or Jido?

Learnings:
- This repo has a local Jido checkout at `../jido` and should track upstream main (v2).
- Jido v2 looks most valuable for long-running optimization runs (supervision, retries, cancellation, progress/events), but it’s not strictly required to ship the DSPy core and can remain optional.

Verification run:
- `git status --porcelain`
- `git diff --stat`
- `rg -n "req_llm|ReqLLM|Jido v2|2.0.0-rc.1|../jido|v1.x" plan/*.md docs/*.md`
- `mix deps.get`
- `mix compile --warnings-as-errors`
- `mix test`
- `./precommit.sh`

Notes:
- `./precommit.sh` may warn about `assets.deploy` task not existing; this is non-blocking for a library-only repo.
- `./precommit.sh` now only flags TODO/FIXME/XXX when they appear in comments (avoids false positives from literal strings).

## Log

- **2026-11-21** Cut tag `v0.6.0` at `f6b359b`. The merged tree matched the candidate that passed both Docker toolchains, all 38 consumer contracts, all five consumer builds, and a scratch Git-tag install. All six hosted checks passed. [Release tag](https://github.com/cgint/dspy.ex/tree/v0.6.0)

- **2026-10-11**: Adapter retry observability, split across v0.4.8 + v0.4.9 (OpenSpec `adapter-retry-observability-logging`). **v0.4.8** (`9bbface`): the two previously-silent retry loops in `Dspy.Signature.Adapter.Pipeline` now log — each retry attempt (transport via `max_retries`, output via `max_output_retries`) at `:debug`, retries-exhausted at `:info`. **v0.4.9** (`7cbac4a`): (a) routes all four log lines through `format_reason/1` so a `%ReqLLM.Error.API.Request{}` logs as `Exception.message/1` (e.g. `"API request failed: timeout"`) and its `request_body`/prompt/`response_body`/`headers` never reach a log line; (b) corrects the retries-exhausted level `:info` -> `:debug` (terminal line is diagnostic, not an operator warning). Both are log-only: no callback event, no `Settings` key, no `run/4` or return-tuple change. `LeakyLM` no-leak test added. Verification: focused retry + consumer-contract tests pass; `mix compile --warnings-as-errors` clean; `mix format --check-formatted` clean.
- **2026-10-10**: `:image` is now a declared, validatable signature field type (OpenSpec change `align-image-input-with-python`, commit pending v0.4.7): `"img: image -> ..."` arrow strings and `input_field(:img, :image, ...)` store `type: :image`; `Dspy.Signature.validate_inputs/2` accepts only `%Dspy.Image{}` (single or non-empty all-image list) on `:image` fields and rejects everything else (incl. `[]`) with `{:invalid_input_value, name, :invalid_image}`. The pre-existing escape-hatch clauses in `validate_input_values/2` now route `:image`-typed fields through type validation; `:string` (and all other types) keep byte-identical accept behaviour. Image input documented in README (bullet + 3 playground examples), OVERVIEW (new section 6), PROVIDERS (`image_url` part), COMPATIBILITY (`dspy.Image` row), `Dspy.Attachments` moduledoc disambiguation. Verification: `test/dspy/image_field_type_test.exs` 12/12 (was 6/12 red at baseline), consumer_contract 33/33, full suite 961 passed, compile clean, `mix format --check-formatted` clean (also swept pre-existing formatter drift from 0d7b0d1 in `lib/dspy/signature/adapters/{chat,two_step}.ex`, `lib/dspy/signature/adapter{,_pipeline}.ex`, `lib/dspy/signature/adapter/pipeline.ex`, `lib/dspy/image.ex`, `test/dspy/image_*_test.exs`).
- **2026-10-10**: Open loop persisted from closing stale pane `w2J:p1` (image-saga session 2026-10-03): **Consumer (wE:p4) migration status unknown** — the consumer pane closed before confirming whether the `do_real_lm_request` → first-class `:image` field migration finished; the "constraint lifted" fact lives in `plan/research/consumer_raw_seam_outrage_2026-10-03.md` where the consumer's next session will find it. Also: `tmp/` in the repo still holds scratch pages/scripts from the image saga; sweep once the consumer side confirms.
- **2026-10-04**: Image input shipped (`0d7b0d1` on main): first-class `:image` signature field type with marker-free inline splicing (`Dspy.Image.new/2` for path/URI, `new_data/2` for raw bytes), `AdapterPipeline.merge_media/3` splice + sentinel-mismatch warning, offline + real-model e2e examples (`examples/playground/image_input_real_*.exs`). 949 tests green, clean compile. Root-cause record: `plan/research/consumer_raw_seam_outrage_2026-10-03.md` — the 35B llama.cpp judge's multi-image drop is upstream build bug #27313 (fixed in #27348); the 27B SGLang endpoint has no such limit. Consumer (wE:p4) migration handoff delivered. Follow-up: llama.cpp on sparky is being updated; re-verify multi-image on the judge afterwards (2-image raw probe must scale prompt_tokens past 224, then re-run the multimage e2e pointed at the judge). **DONE 2026-10-04:** build 10507 (95c409c13, #27348 fix) — probe tokens scale 219/413/607, multimage e2e on the judge ALL PASS.
- **2026-05-17**: Coverage hardening slice 4: ran `mix test --cover` (325 tests passing, 8 excluded, 66.23% total line coverage, 90% threshold not met), classified 0%/near-0% modules by support status, and persisted recommendations in `plan/COVERAGE_AUDIT_2026-05.md`.
- **2026-05-17**: Coverage hardening slice 3: added adapter pipeline edge-case tests for invalid adapter request shapes, attachment merge failures before LM calls, LM transport retries, and malformed native tool calls; fixed `Dspy.LM.choice_from_response/1` to preserve malformed non-nil `tool_calls` so the pipeline returns explicit normalization errors. Verification: `mix test test/adapter_pipeline_edge_cases_test.exs test/lm/req_llm_multimodal_test.exs test/signature/adapter_native_tool_calling_test.exs`, `mix test`.
- **2026-05-17**: Coverage hardening slice 2 / R3.2 teleprompter parity: added deterministic tests for BootstrapFewShot `metric_threshold` + `seed: -1`, MIPROv2 deterministic demo-selection guard, and GEPA finite-candidate supported subset; implemented minimal BootstrapFewShot fixes (`metric_threshold`, seed -1 natural order, chunk order preservation); documented MIPROv2 as partial/not directly applicable and GEPA as divergent/covered subset. Verification: `mix test test/r3_2_teleprompter_parity_test.exs`, `mix test test/teleprompt test/bootstrap_few_shot_smoke_test.exs test/r3_2_teleprompter_parity_test.exs`.
- **2026-05-17**: Coverage hardening slice 1: added parameter/state safety tests for malformed JSON/payloads, unsupported program handling, invalid apply no-mutation, and file persistence errors. No implementation fixes required. Verification: `mix test test/parameter_state_safety_test.exs`.
- **2026-05-17**: R3.1 Core Contract Hardening: added test-first upstream parity coverage for duplicate signature fields (including cross input/output collisions like `value -> value`), typed input validation (with `%Dspy.Attachments{}` preserved as multimodal escape hatch), ChainOfThought rationale/reasoning semantics, empty/nil LM responses, and JSON non-ASCII output preservation; implemented minimal Signature validation fixes. Verification: `mix test test/r3_1_core_contract_hardening_test.exs`, focused affected tests, `mix test`.
- **2026-02-13**: Typed structured outputs reliability: added bounded retry-on-output-parse/validation failure (`max_output_retries`) for `Predict` + `ChainOfThought`; added deterministic tests; documented usage in `docs/OVERVIEW.md` + `docs/COMPATIBILITY.md`. Verification: `./precommit.sh`.
- **2026-02-11**: Planning: added proposal doc for Pydantic-like typed structured outputs in signatures (`plan/PYDANTIC_MODELS_IN_SIGNATURES.md`) + reprioritized `dspy-intro` coverage accordingly. Verification: `mix test`.
- **2026-02-10**: Adoption UX: added `Dspy.call/2` + `call!/2` aliases (closer to Python “call the program” mental model) and updated docs to prefer `Dspy.call/2`. Verification: `mix test`.
- **2026-02-10**: Adoption UX: added a small `Dspy` facade (`forward/2`, `forward!/2`, `configure!/1`) and updated README + compatibility/overview docs to use it. Verification: `mix test`.
- **2026-02-10**: Docs: `docs/OVERVIEW.md` now links to `docs/TOOLS_REACT.md` from the Tools maturity row (easier discovery). Verification: `mix test`.
- **2026-02-10**: Cut tag `v0.3.36` (overview tools link).

- **2026-02-10**: Docs: added an evidence-backed Tools/ReAct guide (`docs/TOOLS_REACT.md`) with a D2 diagram; linked it from `docs/COMPATIBILITY.md`. Verification: `mix test`.
- **2026-02-10**: Cut tag `v0.3.35` (tools doc).

- **2026-02-10**: Docs: refreshed `docs/OVERVIEW.md` retrieval section to point at the built-in `InMemoryRetriever`, included full proof list, and mentioned `scripts/verify_examples.sh` for running all offline examples. Verification: `mix test`.
- **2026-02-10**: Cut tag `v0.3.34` (overview refresh).

- **2026-02-10**: Adoption UX: added an offline example demonstrating how `Dspy.configure/1` defaults propagate into request maps; included it in `scripts/verify_examples.sh`. Verification: `scripts/verify_examples.sh`.
- **2026-02-10**: Cut tag `v0.3.33` (request defaults example).

- **2026-02-10**: Provider docs: documented global `max_completion_tokens` defaults and clarified `max_tokens` vs `max_completion_tokens` guidance with evidence pointers. Verification: `mix test`.
- **2026-02-10**: Cut tag `v0.3.32` (providers docs).

- **2026-02-10**: Determinism: tightened `Dspy.Trainset` moduledoc to avoid overpromising; added deterministic tests for sampling strategies (`:diverse`, `:hard`, `:uncertainty`, `bootstrap_sample/3`). Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.31` (Trainset determinism).

- **2026-02-10**: Retrieval reliability: `DocumentProcessor` now ensures embedding provider modules are loaded before checking `embed_batch` (fixes silent nil embeddings in scripts); retrieval docs/examples were updated; deterministic proof added. Verification: `scripts/verify_examples.sh`, `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.30` (RAG indexing reliability).

- **2026-02-10**: Tools docs hygiene: clarified `builtin_tools/0` tool descriptions (no fake “internet” claims) and aligned metadata return types; added deterministic test to lock behavior. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.29` (builtin tools honesty).

- **2026-02-10**: Provider ergonomics: global settings now support `:max_completion_tokens` (via `Dspy.configure/1` + `Dspy.Settings`) and `Dspy.LM.generate/1` applies it to request maps when missing; added deterministic tests. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.28` (max_completion_tokens defaults).

- **2026-02-10**: Examples reliability: added `scripts/verify_examples.sh` to run the official deterministic (offline) examples and catch drift early. Verification: `scripts/verify_examples.sh`.
- **2026-02-10**: Cut tag `v0.3.27` (verify offline examples).

- **2026-02-10**: Retrieval adoption: added `Dspy.Retrieve.InMemoryRetriever` (GenServer-backed cosine retriever) + deterministic acceptance proof; offline RAG examples were fixed/updated to run. Proof: `test/acceptance/retrieve_rag_in_memory_retriever_acceptance_test.exs`, `examples/retrieve_rag_genserver_offline.exs`. Verification: `mix run examples/retrieve_rag_genserver_offline.exs`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.26` (InMemoryRetriever).

- **2026-02-10**: Retrieval safety: `Dspy.Retrieve.VectorStore` now returns `{:error, :vector_store_not_started}` instead of crashing with `:noproc` when used without `start_link`; added deterministic tests. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.25` (VectorStore safety).

- **2026-02-10**: Docs: added the official offline Tools/ReAct example to `README.md` for discoverability. Verification: `mix test`.
- **2026-02-10**: Cut tag `v0.3.24` (README tools example).

- **2026-02-10**: Tools safety: ToolRegistry API (`register_tool/get_tool/list_tools/search_tools`) now starts the registry on-demand to avoid `:noproc` crashes. Proof: `test/tools_registry_autostart_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.23` (ToolRegistry auto-start).

- **2026-02-10**: Retrieval safety: `Dspy.Retrieve.ColBERTv2` is now an explicit placeholder (no `VectorStore` crash if not started); Retriever behaviour callback types allow structured `term()` error reasons. Proof: `test/retrieve/colbert_stub_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.22` (safe placeholder retriever).

- **2026-02-10**: Tools: `Dspy.Tools.React.run/3` now forwards `max_tokens`, `max_completion_tokens`, and `temperature` into LM request maps (per-run overrides). Proof: `test/tools_request_map_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.21` (ReAct request-map options).

- **2026-02-10**: Tools: `Dspy.Tools.React` now executes tool functions in a `Task` and enforces each tool’s `timeout` (callbacks receive a `:timeout` error shape); added deterministic tests. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.20` (ReAct tool timeouts).

- **2026-02-10**: Retrieval ergonomics: `Dspy.Retrieve.RAGPipeline` now accepts retriever documents as maps (atom or string keys) for `content`/`source`/`score`; added proof test. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.19` (RAG doc shapes).

- **2026-02-10**: Determinism: `Dspy.Trainset.stratified_sample/3` now iterates groups in stable order, making `Trainset.sample(..., strategy: :balanced, seed: ...)` deterministic; added proof test. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.18` (balanced sampling determinism).

- **2026-02-10**: Docs/truth-by-evidence polish: clarified Tools/Retrieve moduledocs (stable vs placeholder); added Tools+Retrieve offline example commands to `docs/OVERVIEW.md`; added contributor troubleshooting for the Hex cache ETS warning. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.17` (docs polish).

- **2026-02-10**: Request-map ergonomics + retrieval safety: `Dspy.LM.generate_text/3`, `Dspy.Tools.FunctionCalling`, and `Dspy.Retrieve.RAGPipeline` now forward `:max_completion_tokens`; `DocumentProcessor.chunk_text/2` validates chunking opts and `process_documents/2` falls back on invalid chunk config (prevents hangs). Proof: `test/lm/request_defaults_test.exs`, `test/tools_request_map_test.exs`, `test/acceptance/retrieve_rag_with_embeddings_acceptance_test.exs`, `test/retrieve/document_processor_chunk_text_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.16` (max_completion_tokens + safe chunking).

- **2026-02-10**: Adoption UX: added official offline ReAct + tool-callback example; documented `max_completion_tokens` and ReqLLM’s token-limit normalization for OpenAI reasoning models; ignored a local scratch note file. Proof: `examples/react_tool_logging_offline.exs`, `docs/PROVIDERS.md`. Verification: `mix run examples/react_tool_logging_offline.exs`, `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.15` (tools+providers docs/examples).

- **2026-02-10**: Interface familiarity: `Dspy.Module.forward/2` now accepts `%Dspy.Example{}` inputs (converted via `Dspy.Example.inputs/1`), pairing naturally with `Example.with_inputs/2`. Proof: `test/module_forward_example_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.14` (forward accepts Example).

- **2026-02-10**: Quiet-by-default provider UX: `Dspy.LM.ReqLLM` maps token limits to `max_completion_tokens` for OpenAI reasoning models (avoids `req_llm` warning spam); `GEPA.compile/3` skips baseline evaluation when no candidates are provided (prevents accidental LM calls and speeds up the loop). Proof: `test/lm/req_llm_token_limits_test.exs`, `test/teleprompt/gepa_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.13` (quiet ReqLLM token limits).

- **2026-02-10**: Interface familiarity: added `Dspy.Example.with_inputs/2` + `Dspy.Example.inputs/1` and updated `Evaluate` + key teleprompt flows to forward only configured input keys (DSPy-like example semantics). Proof: `test/example_with_inputs_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.12` (Example.with_inputs).

- **2026-02-10**: Evaluation ergonomics: added deterministic proof tests for built-in `Dspy.Metrics` and corrected docs examples to match `Example`/`Prediction` access. Proof: `test/metrics_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.11` (metrics proven).

- **2026-02-10**: Interface familiarity: `Dspy.Module.forward/2` now accepts keyword-list inputs (kwargs-like) in addition to maps. Proof: `test/predict_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.10` (keyword-list inputs).

- **2026-02-10**: Interface familiarity: `Dspy.Example` now implements `Access` (`ex[:question]`) and both `Example`/`Prediction` preserve string-key attrs when updating via atom keys (JSON-friendly). Proof: `test/example_prediction_access_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.9` (Example/Prediction Access).

- **2026-02-10**: Interface familiarity: accept string-key inputs in core programs (Predict + ChainOfThought) by updating `Signature.validate_inputs/2` + prompt filling/attachments extraction. Proof: `test/predict_test.exs`. Verification: `mix compile --warnings-as-errors`, `mix test`.
- **2026-02-10**: Cut tag `v0.3.8` (string-key inputs).

- **2026-02-10**: Provider parity: added opt-in multi-provider ReqLLM network smoke tests (Predict + embeddings) and clarified provider-key docs. Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`.
- **2026-02-10**: Cut tag `v0.3.7` (ReqLLM provider parity smoke tests).

- **2026-02-10**: MIPROv2 now supports `%Dspy.ChainOfThought{}` (deterministic improvement proof) and an offline CoT + persistence demo was added. Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`, `mix run examples/chain_of_thought_mipro_v2_persistence_offline.exs`.
- **2026-02-10**: Cut tag `v0.3.6` (MIPROv2 for ChainOfThought).
- **2026-02-10**: MIPROv2 teleprompt proven + promoted back into core (Predict-only), with deterministic improvement proof + error-shape coverage; added offline MIPROv2 + persistence demo; fixed `Trainset.sample(..., strategy: :diverse)` runtime warning for `num_samples <= 1`. Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`, `mix run examples/predict_mipro_v2_persistence_offline.exs`.
- **2026-02-10**: Cut tag `v0.3.5` (MIPROv2 proven + offline demo).
- **2026-02-10**: Added offline COPRO + persistence demo example (`mix run examples/chain_of_thought_copro_persistence_offline.exs`). Verification: `mix run examples/chain_of_thought_copro_persistence_offline.exs`.
- **2026-02-10**: Cut tag `v0.3.4` (offline COPRO + persistence demo).
- **2026-02-10**: COPRO now supports `%Dspy.ChainOfThought{}` (deterministic improvement proof for both Predict + CoT). Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`.
- **2026-02-10**: Cut tag `v0.3.3` (COPRO for ChainOfThought).
- **2026-02-10**: COPRO teleprompt proven + promoted back into core (deterministic improvement proof + error-shape coverage). Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`.
- **2026-02-10**: Cut tag `v0.3.2` (COPRO proven + promoted).
- **2026-02-10**: Core scope audit quarantine: moved unproven/experimental modules out of core `lib/` into `extras/dspy_extras/unsafe/quarantine/`; removed COPRO/MIPROv2 from core teleprompt factory; curated examples into `examples/experimental/`; updated `dspy_extras` to compile quarantine modules. Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`.
- **2026-02-10**: Cut tag `v0.3.0` (core scope quarantine + examples curation).
- **2026-02-10**: Signature core-slimming: removed the large predefined signature catalog from core `Dspy.Signature` (focus on DSL + prompt formatting + output parsing). Verification: `mix compile --warnings-as-errors`, `mix test`, `scripts/verify_all.sh`.
- **2026-02-10**: Cut tag `v0.3.1` (Signature core-slimming).

- **2026-02-09**: Hardened evaluation: `return_all: true` per-example items; `cross_validate/4` quiet-by-default; added deterministic `Trainset.split/2` + `Trainset.sample/3` tests; added deterministic `SIMBA` improvement acceptance test; updated `docs/OVERVIEW.md`. Verification: `mix test`, `./precommit.sh`.
- **2026-02-09**: Standardized teleprompter error shapes (no bare strings); added contract tests. Verification: `mix test`.
- **2026-02-09**: Added explicit program parameter persistence helpers (`export_parameters/1` + `apply_parameters/2`) + roundtrip test. Verification: `mix test`.
- **2026-02-09**: Added ChainOfThought end-to-end acceptance test + docs update. Verification: `mix test`.
- **2026-02-09**: Added unit tests for `Dspy.Teleprompt.Util.set_parameter/4`. Verification: `mix test`.
- **2026-02-09**: Rewrote `Dspy` moduledoc to match the adoption-first slices (avoid overpromising). Verification: `mix test`.
- **2026-02-09**: Provider wiring: apply `Dspy.Settings` defaults (`temperature`/`max_tokens`) to request maps; added offline ReqLLM+Predict acceptance and opt-in real-provider smoke test; updated `docs/PROVIDERS.md`. Verification: `mix test`.
- **2026-02-09**: JSON-friendly parameter persistence: `Dspy.Parameter.encode_json!/1` + `decode_json/1` + roundtrip tests; docs update. Verification: `mix test`.
- **2026-02-09**: Parameter persistence file helpers (`write_json!/2`, `read_json!/1`) + tests + offline demo. Verification: `mix test`.
- **2026-02-09**: ChainOfThought parity: arrow signatures + attachments request parts + teleprompt parameter callbacks. Verification: `mix test`.
- **2026-02-09**: LabeledFewShot now supports `%Dspy.ChainOfThought{}` (via `predict.examples`) + docs update to reflect Predict-like teleprompters. Verification: `mix test`.
- **2026-02-09**: SIMBA proven for `%Dspy.ChainOfThought{}` (seeded improvement via `predict.instructions`); documented BootstrapFewShot in overview. Verification: `mix test`.
- **2026-02-09**: BootstrapFewShot + GEPA proven for `%Dspy.ChainOfThought{}` (seeded improvements via `predict.examples` / `predict.instructions`); updated docs and SIMBA moduledoc. Verification: `mix test`.
- **2026-02-09**: Added offline demo: ChainOfThought + LabeledFewShot + JSON parameter persistence. Verification: `mix run examples/chain_of_thought_teleprompt_persistence_offline.exs`, `mix test`.
- **2026-02-09**: Fixed Ensemble teleprompt: returns a struct program (no runtime modules) + deterministic tests. Verification: `mix test`.
- **2026-02-09**: Ensemble proven for `%Dspy.ChainOfThought{}` and teleprompt docs clarified proven vs experimental teleprompters. Verification: `mix test`.
- **2026-02-09**: Added offline Ensemble teleprompt demo script. Verification: `mix run examples/ensemble_offline.exs`.
- **2026-02-09**: Teleprompt support hardening: GEPA + BootstrapFewShot now fail fast on unsupported programs; extended error-shape tests. Verification: `mix test`.
- **2026-02-09**: Added offline SIMBA + persistence demo (ChainOfThought optimized via SIMBA; JSON save/restore). Verification: `mix run examples/chain_of_thought_simba_persistence_offline.exs`.
- **2026-02-09**: BootstrapFewShot error-shape cleanup: internal bootstrapping errors are tagged tuples (no bare strings). Verification: `mix test`.
- **2026-02-09**: CoT parameter JSON persistence proven (SIMBA improvement preserved through encode/decode/apply). Verification: `mix test`.
- **2026-02-09**: LabeledFewShot generalized: supports any program exposing `predict.examples` (not only Predict/CoT structs). Verification: `mix test`.
- **2026-02-09**: Cut tag `v0.2.18` (LabeledFewShot generalization).
- **2026-02-09**: Cut tag `v0.2.17` (CoT parameter persistence proven).
- **2026-02-09**: Cut tag `v0.2.16` (BootstrapFewShot error-shape cleanup).
- **2026-02-09**: Cut tag `v0.2.15` (offline SIMBA + persistence demo).
- **2026-02-09**: Cut tag `v0.2.14` (teleprompt support hardening: GEPA + BootstrapFewShot).
- **2026-02-09**: Cut tag `v0.2.13` (offline Ensemble demo).
- **2026-02-09**: Cut tag `v0.2.12` (Ensemble proven for ChainOfThought; teleprompt docs clarity).
- **2026-02-09**: Cut tag `v0.2.11` (Ensemble teleprompt fixed; no runtime modules).
- **2026-02-09**: Cut tag `v0.2.10` (offline workflow demo: CoT teleprompt + persistence).
- **2026-02-09**: Cut tag `v0.2.9` (BootstrapFewShot + GEPA proven for ChainOfThought).
- **2026-02-09**: Cut tag `v0.2.8` (SIMBA proven for ChainOfThought).
- **2026-02-09**: Cut tag `v0.2.7` (LabeledFewShot supports ChainOfThought; docs clarify Predict-like teleprompters).
- **2026-02-09**: Cut tag `v0.2.6` (ChainOfThought parity: arrow sigs + attachments + parameters).
- **2026-02-09**: Cut tag `v0.2.5` (dependency slimming: remove Bumblebee/Nx/EXLA deps from core).
- **2026-02-09**: Cut tag `v0.2.4` (parameter persistence file helpers + demo).
- **2026-02-09**: Cut tag `v0.2.3` (JSON-friendly parameter persistence).
- **2026-02-09**: Cut tag `v0.2.2` (ReqLLM wiring + Predict acceptance + Settings-driven request defaults).
- **2026-02-09**: Cut tag `v0.2.1` (Evaluate `return_all`, SIMBA improvement, teleprompt error-shape standardization, parameter persistence, CoT acceptance).
- **2026-02-08**: Clarified public landing docs: `README.md` + `docs/OVERVIEW.md` now emphasize usable slices, offline quick start, and pinning via semver tags.
- **2026-02-08**: Added `docs/RELEASES.md` with tag-pinned evidence links; cut and pushed tag `v0.1.0`.
- **2026-02-08**: Added additional acceptance slices (contracts + transcription), made app startup library-first by gating optional services, and added determinism regression coverage; cut and pushed tag `v0.1.1`.
- **2026-02-08**: Further reduced noise and hardened determinism; cut and pushed tag `v0.1.2`.
- **2026-02-08**: Extracted optional Phoenix/"godmode"/GenStage/legacy HTTP modules into `extras/dspy_extras`; removed those deps from core; cut and pushed tag `v0.2.0`.
- **2026-01-21**: Initialized `plan/WORKFLOW.md` (originally `docs/INSTRUCTIONS.md`) with guidelines on maintaining documentation. Added `Log` section to `plan/current/STATUS.md` (originally `docs/STATUS.md`) to track project evolution.
- **2026-01-21**: Unblocked compilation by adding missing deps/config for in-tree web modules; established “req_llm for providers, Jido v2 optional later”; added checklist to support small iterative commits.
- **2026-01-21**: Made `mix compile --warnings-as-errors` + `./precommit.sh` pass; added a regression test for `Dspy.LM.generate/3` request-map normalization.
- **2026-01-21**: Checkpointed current repo health so we can iterate in smaller, test-driven commits.
- **2026-01-21**: Added `Dspy.LM.ReqLLM` adapter and tests; resolved `mix.lock` conflict by removing a stale locked `req` version so `req_llm` could resolve.
- **2026-01-21**: Repaired legacy call sites by making `Dspy.LM.generate/3` return text (and added coverage).
- **2026-01-21**: Migrated remaining internal LM call sites (`Dspy.Tools`, `Dspy.Retrieve`) to use request maps + `Dspy.LM.text_from_response/1`; added focused unit tests; `./precommit.sh` remains green.
- **2026-01-21**: Tightened `./precommit.sh` checks to reduce noise: skip asset compilation when `assets.deploy` task is unavailable and only scan TODO/FIXME/XXX in comments.
- **2026-01-21**: Added `Predict.parameters/1` + `Predict.update_parameters/2` and a deterministic `Predict` → `Evaluate` golden-path test to anchor Phase 1 success criteria.
- **2026-01-21**: Repaired `BootstrapFewShot` to produce candidate programs via `update_parameters/2` (no dynamic modules) and added a deterministic toy-dataset smoke test that shows score improvement.

## 2026-09-26 — Autonomous parity slices started (see plan/SLICE_LOOP.md, plan/current/PARITY_QUEUE.md)
- S0 consumer contract suite (33 tests), S0b consumer canary (5 consumers; 2 WARN-BASELINE with consumer-owned warnings), P0 `Dspy.context/2` → `v0.3.40`.
- Note: VERSION 0.3.39 was never tagged (consumers pin commits 1afadc8 / f20db7e); tagging resumes at v0.3.40.
- P1 `Dspy.BestOfN` + rollout-aware LM cache → `v0.3.41`.
- P2 `Dspy.Parallel` → `v0.3.42`. Worker output was rejected (overrides didn't reach forward/2; tests enshrined the bug); lead rewrote core with `Task.async_stream` + `reduce_while`.
- P3 `Dspy.MultiChainComparison` → `v0.3.43` (lead-implemented; small slice).
- Process: plan/HOW_WE_WORK.md (Greta co-sign, Clarity Gate). Rule: Python DSPy is the behavioral reference.
- NOW: H0 (process context) in rework under controller Judith; H0b (crash/timeout) in groundwork; then P4 save/load, P5 inspect_history.
- H0 `Dspy.Context` (13 spawn sites) → `v0.3.44`. Team Judith/Benjamin/Clara; outside verdict Greta PASS-WITH-FIXES (vacuous crash tests fixed); Horst re-ran restore mutation (12/15 RED → 15 GREEN, checksum OK).
  - Note: controller reported format ✓ but final test/context/context_test.exs was unformatted; Horst ran mix format (whitespace only) before release.
- M1-d LM-judged metrics (SemanticF1, CompleteAndGrounded, threshold_metric, JudgeError) → `v0.4.4` (2026-10-02). Frieda built; Greta BLOCK (5 findings, 3 repeats of written rules); Lene fix round; Greta PASS (re-broke harness); Horst fixed one vacuous assert in dummy_lm_test, ran 812/0, ci_docker, canary.
- H15 string-key audit (one accessor `Dspy.Attrs`, silent blank-demo bug + loud metric bug) → `v0.4.5` (2026-10-02). Greta contract; Rita built (21 sweeps, two lead steers); Greta BLOCK on padded `also` lists; Sami trimmed; Horst verified also == observed (0/15 mismatches). Also: CI was red 5369372..8b5d4c2 (test_helper.exs formatting on Elixir 1.19) because I skipped ci_docker on a tooling commit; fixed by this release.
- M1-e Dataset/DataLoader + Dspy.Random → `v0.4.6` (2026-10-03). Three phases; controllers Uwe/Vera (P1), Wanda/Xena/Yuri/Zoe/Abel (P2), Bruno/Carla/Dora (P3); attempt 1 (Tara) quarantined for a self-generated fixture and fabricated files. Completes H15 (fetch/2 delegation gap found by row 28). 61/61 mutations, CONTRACT_IDS enforced.
