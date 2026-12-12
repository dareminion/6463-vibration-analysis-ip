# 09 synthesis

**Objective** — Evaluate the verified baseline on an FPGA target.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — rtl/*.sv model/low.mem model/high.mem docs/integration.md results/simulation/system.md

Only these repository files may be created or modified:

- `scripts/synthesize.tcl`
- `docs/synthesis.md`
- `results/synthesis/baseline.md`
- `results/synthesis/timing.rpt`
- `results/synthesis/utilization.rpt`

Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Create a reproducible noninteractive FPGA synthesis flow for vibration_top with selectable LANES, part, clock period and build directory. Include tap files. Run four lanes. Keep raw output in build/ and select concise real reports. Document invocation for 10.

## Verification

Check top, parameter resolution, initialized taps, clock coverage, unconstrained paths, missing modules, optimized-away logic and critical warnings. Check report values against summaries including negative slack.

## Evidence and acceptance

Require measured synthesis reports, target and tool details, timing and resource interpretation per requirements. Combine verified cycle counts with labeled frequency assumptions. Separate synthesis estimates from routed timing and flag missed goals. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
