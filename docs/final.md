# Final audit and submission checklist (prompt 11)

Audited 2026-12-13 against [plans/requirements.md § Final grading](../plans/requirements.md#final-grading)
and the [course rubric](https://sdrangan.github.io/hwdesign/docs/projects/final.html). The
grader reads the repository without running it, so every claim must point to code or a
committed result.

## Verdict: not ready for submission

Every source, bench, script and design document exists. However, the **verification and
evaluation evidence is missing** for everything except the Python golden model:

- no RTL bench has been compiled or run;
- no synthesis report exists;
- the optional LANES comparison is incomplete.

The cause is the development machine: it has no SystemVerilog simulator and no Vivado
([environment.md](environment.md)), and installing tools was out of scope. Submitting now would
forfeit most of category c, worth 7 points. Readiness is withheld until the steps in
[Remaining work](#remaining-work-in-order) are done.

## Claim-to-source audit

Status key:

- **backed**: the code or committed evidence exists and matches the claim.
- **code only**: the structure exists in code, but runtime evidence is pending.
- **missing**: no evidence exists yet.

### a. IP interface definition (4 points)

| Claim | Source | Status |
|---|---|---|
| FIR, energy and decision equations, Q1.15 formats, Q rounding and saturation, 40-bit sum, 48-bit energy | [README §1](../README.md#1-what-the-ip-computes-interface-definition), [interfaces.md § Arithmetic](../plans/interfaces.md#arithmetic); model `q_round`, `fir_sum`, `classify` in [golden.py](../model/golden.py); RTL `q15` in [fir_engine.sv](../rtl/fir_engine.sv#L78), squares in [energy_accumulator.sv](../rtl/energy_accumulator.sv#L42-L44) | backed (the model is tested; the RTL arithmetic is code only) |
| Tap design and measured quantized response | [golden.md](golden.md#measured-response-of-the-quantized-taps), [results/simulation/golden.md](../results/simulation/golden.md) | backed |
| Request and response packets, TLAST rules, error policy | README §1 table; [axis_input.sv](../rtl/axis_input.sv#L44-L50), [axis_output.sv](../rtl/axis_output.sv#L51-L53); model `build_request`, `decode_request`, `format_response` | backed by code and model tests; RTL behaviour code only |
| Internal S/F/E streams, FIFOs, top-level ports | [interfaces.md](../plans/interfaces.md), [vibration_top.sv](../rtl/vibration_top.sv) | backed |

### b. IP design (6 points)

| Claim | Source | Status |
|---|---|---|
| Top-level architecture: decoder, two FIFOs, two FIR engines, two accumulators, formatter | [vibration_top.sv](../rtl/vibration_top.sv#L34-L79), diagrams in [README §2](../README.md#2-architecture-ip-design) and [integration.md](integration.md) | backed |
| Streaming overlap within a frame and across bands; no overlap between frames (contract) | dataflow wiring in `vibration_top.sv`; header gating at [axis_input.sv `ST_WAIT`](../rtl/axis_input.sv#L85); `frame_done` at [axis_output.sv](../rtl/axis_output.sv#L53) | code only. Measured spacing and overlap (`TIMING`/`ACTIVITY` lines of `tb_system`) are **missing** |
| LANES parallel multipliers, product register, balanced adder tree, exact 40-bit accumulation | [fir_engine.sv `g_lane`](../rtl/fir_engine.sv#L93), [adder tree](../rtl/fir_engine.sv#L105), [accumulate](../rtl/fir_engine.sv#L151), [product register](../rtl/fir_engine.sv#L158) | backed by code. The G + 2 cycles per sample are asserted by `tb_fir_engine` pass 1, but the measurement is **missing** |
| `in_ready` independent of `out_ready`; no overwrite of stalled output | [fir_engine.sv L116–L117](../rtl/fir_engine.sv#L116-L117), [energy_accumulator.sv L50](../rtl/energy_accumulator.sv#L50) | code only |
| Register delay lines and local tap ROM (no host memory traffic) | [fir_engine.sv](../rtl/fir_engine.sv#L40) (ROM), [delay-line shift](../rtl/fir_engine.sv#L181) | backed |
| Alternatives (1/4/16 lanes) considered | [comparison.md](comparison.md); `LANES` parameter in RTL | code only; the comparison is **incomplete** |

### c. Verification and evaluation (7 points)

| Claim | Source | Status |
|---|---|---|
| Golden model correctness (26 tests, mutation check, byte-identical regeneration) | [results/simulation/golden.md](../results/simulation/golden.md) | backed (real commands, versions, hashes) |
| Block-level functional verification | benches in [tb/](../tb/); [fir](../results/simulation/fir_engine.md), [energy](../results/simulation/energy_accumulator.md), [fifo](../results/simulation/stream_fifo.md), [input](../results/simulation/axis_input.md), [output](../results/simulation/axis_output.md) | **missing** (NOT RUN) |
| Integrated correctness with counts, demo table, stalls, resets, malformed input | [tb_vibration_top.sv](../tb/tb_vibration_top.sv), [tb_system.sv](../tb/tb_system.sv); [integration results](../results/simulation/integration.md), [system results](../results/simulation/system.md) | **missing** (NOT RUN; only expected values are tabulated) |
| Latency, frame spacing, throughput against 2,000 samples/s | [verification.md § definitions](verification.md#measurement-definitions-shared-with-prompts-09-and-10) | **missing** |
| Timing, LUT, FF, DSP and BRAM on xc7z020 at 10 ns | [synthesis.md](synthesis.md), [results/synthesis/baseline.md](../results/synthesis/baseline.md) | **missing** (`timing.rpt` and `utilization.rpt` are not present) |

### d. Organization and documentation (3 points)

| Claim | Source | Status |
|---|---|---|
| Automated vector regeneration, compilation and self-checking simulation with selectable LANES, seed, simulator and build directory | [scripts/simulate.sh](../scripts/simulate.sh), [verification.md](verification.md#automation-scriptssimulatesh) | backed (script present; not executed against RTL) |
| Non-interactive synthesis flow with selectable LANES, part, period and build directory | [scripts/synthesize.tcl](../scripts/synthesize.tcl) | backed (not executed) |
| Optional comparison automation | [scripts/compare.sh](../scripts/compare.sh) | backed (not executed) |
| Tool prerequisites and reproduction commands | [README §4](../README.md#4-reproducing-the-results-organization-and-automation), [environment.md](environment.md) | backed |
| Clean repository | [.gitignore](../.gitignore) excludes `build/`, simulator and Vivado outputs and Python caches; generated files live only in `build/` | backed; see [Repository hygiene](#repository-hygiene) |

## Coverage checks

| Item | Where covered (as written) | Evidence |
|---|---|---|
| Reset during operation | FIR mid-group (pass 3); energy partial window (pass 4); FIFO while full; decoder mid-frame and after each error; formatter mid-response; smoke idle and mid-frame; system phases 4–5 | NOT RUN |
| Stalls | random gaps and stalls in every bench, long stalls, the formatter's stall-before-every-word mode, the smoke 300-cycle output stall, system phase 2 | NOT RUN |
| Output counts / deadlock detection | every bench counts outputs and fails on missing or extra words or on timeout | NOT RUN |
| Timing assumptions | 100 MHz is a labeled assumption in `tb_system` and [synthesis.md](synthesis.md). No frequency is claimed until a routed Vivado run exists | assumption only |
| Optional claims | the LANES comparison is described as incomplete everywhere it appears | consistent |

## Report provenance

| File | Origin |
|---|---|
| `results/simulation/golden.md` | real runs on 2026-12-13 (Python 3.11.9 / 3.14.7) |
| `results/simulation/{fir_engine,energy_accumulator,stream_fifo,axis_input,axis_output,integration,system,lanes}.md` | placeholders marked NOT RUN, with the exact commands to produce the evidence; the expected values come from the model |
| `results/synthesis/{baseline,lanes}.md` | placeholders marked NOT RUN |
| `results/synthesis/timing.rpt`, `utilization.rpt` | absent by design until `synthesize.tcl -publish 1` creates them |

## Repository hygiene

- The folder is not yet a git work tree, so tracked-file status could not be checked; it will apply once the team initializes the repository.
- Outside `build/`, the tree contains only plans, prompts, sources, benches, scripts, docs and curated results. The empty `docs/.gitkeep`, `results/simulation/.gitkeep` and `results/synthesis/.gitkeep` placeholders can be deleted when the repository is created.
- `build/` holds generated vectors and scratch files. It is git-ignored and should not be committed.

## Submission steps (documented only; nothing was published)

At the team's request, nothing has been uploaded. When the evidence is complete:

1. `git init` in the repository root, then `git add -A`. Check `git status` for anything under `build/` or tool outputs; `.gitignore` should exclude them.
2. Commit, create a **public** GitHub repository, add it as `origin`, and push.
3. Open the GitHub page and confirm that the README renders, including the Mermaid diagrams, and that the relative links and the `results/` files open.
4. In the course grader, paste the public repository URL, keep the preset model, set the timeout to at least 100 seconds, and grade.

## Remaining work (in order)

1. On a machine with a simulator, run `bash scripts/simulate.sh --bench all --seed 6463` and fix any compile or run errors in the RTL and benches.
2. Copy the real outputs into each `results/simulation/*.md`: tool version, `PASS`/`FAIL` lines, counts, and the `TIMING`/`ACTIVITY`/`SUMMARY` lines. Replace the system demo table with the generated `demo_table.md`.
3. Run the Vivado flow with `-impl 1 -publish 1`, then complete `results/synthesis/baseline.md` with WNS/WHS, Fmax, utilization and warnings, and the throughput interpretation 256·f/P.
4. Optionally, run `bash scripts/compare.sh` and fill both `lanes.md` files.
5. Update the status lines in the README and in this file, and re-audit the claims.
