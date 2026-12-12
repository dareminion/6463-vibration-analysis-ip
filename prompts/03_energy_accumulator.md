# 03 energy accumulator

**Objective** — Implement one band’s window reduction.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — No other RTL required.

Only these repository files may be created or modified:

- `rtl/energy_accumulator.sv`
- `tb/tb_energy_accumulator.sv`
- `docs/energy_accumulator.md`
- `results/simulation/energy_accumulator.md`

Implement only `energy_accumulator`, its standalone self-checking bench and listed notes and evidence. Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Consume F and emit E per contract. Maintain two independent sums and preserve pending tokens under stalls. Document square width and final addition.

## Verification

Use an independent wide scoreboard for both BAND settings. Test zero, constant −32768, alternating signs, last-only impulse, adjacent channel ends, blocked output, partial reset and repeated windows. Check accepted counts, payload stability during stalls and reset behavior. Use a bounded timeout and fail on discrepancies.

## Evidence and acceptance

Require exactly two matching tagged totals per complete frame including maximum energy. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
