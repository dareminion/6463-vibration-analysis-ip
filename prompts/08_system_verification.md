# 08 system verification

**Objective** — Measure integrated correctness and throughput.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — rtl/*.sv model/golden.py model/low.mem model/high.mem docs/golden.md docs/integration.md results/simulation/integration.md

Only these repository files may be created or modified:

- `tb/tb_system.sv`
- `scripts/simulate.sh`
- `docs/verification.md`
- `results/simulation/system.md`

Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Automate vector regeneration, compilation and self-checking simulation with selectable LANES, seed and isolated build directory. Document command for reuse by 10. Monitor all accepted words, stability and completion. Measure latency, frame spacing and stage activity using the shared definitions.

## Verification

Run baseline demo cases, channel isolation, extremes, randomized gaps and backpressure, repeated IDs, consecutive frames, malformed requests and mid-frame reset. Include uninterrupted multi-frame timing. Fail on timeout, extra or missing words and any mismatch.

## Evidence and acceptance

Require actual measured counts, cycles, seeds and zero unexpected mismatches. Include input descriptions, expected and observed energies and decisions in a demo table. Explain measured overlap and bottlenecks. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
