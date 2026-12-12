# 02 fir engine

**Objective** — Implement the reusable single-band FIR.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — model/golden.py model/low.mem model/high.mem docs/golden.md

Only these repository files may be created or modified:

- `rtl/fir_engine.sv`
- `tb/tb_fir_engine.sv`
- `docs/fir_engine.md`
- `results/simulation/fir_engine.md`

Implement only `fir_engine`, its standalone self-checking bench and listed notes and evidence. Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Use the contracted S to F mapping, local taps, independent histories and LANES parallel products per group. Preserve precision across groups. Document schedule, tap access and stall handling.

## Verification

Regenerate model traces and compare every value and tag for both bands at 1, 4 and 16 lanes. Exercise impulse, isolated and interleaved channels, extremes, reset mid-group, consecutive frames and output stalls. Check accepted counts, payload stability during stalls and reset behavior. Use a bounded timeout and fail on discrepancies.

## Evidence and acceptance

Require exact trace lengths and values. Report measured cycles per sample and show where parallel operations occur. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
