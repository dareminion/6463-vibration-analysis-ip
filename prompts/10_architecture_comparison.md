# 10 architecture comparison

**Objective** — Optionally evaluate FIR parallelism without changing RTL.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — rtl/*.sv scripts/simulate.sh scripts/synthesize.tcl docs/verification.md docs/synthesis.md results/simulation/system.md results/synthesis/baseline.md and their model and bench inputs

Only these repository files may be created or modified:

- `scripts/compare.sh`
- `docs/comparison.md`
- `results/simulation/lanes.md`
- `results/synthesis/lanes.md`

Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Reuse existing flows at 1, 4 and 16 lanes per band in separate build directories. Keep tool, device, constraints, FIFO depth, vectors and seeds fixed. Capture report excerpts keyed by lane count.

## Verification

Repeat correctness, stalls and continuous multi-frame measurements for each setting. Confirm actual parameter overrides and inspect inferred parallel resources. Exclude failed runs from rankings.

## Evidence and acceptance

Require measured cycles, timing, throughput assumptions and resource tables for all three before claiming a complete comparison. Explain bottlenecks and area tradeoffs. Label missing variants incomplete. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
