# 07 top level integration

**Objective** — Wire the baseline accelerator and smoke-test it.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — rtl/{axis_input,stream_fifo,fir_engine,energy_accumulator,axis_output}.sv and their passing results/simulation/ summaries, model/golden.py model/low.mem model/high.mem docs/golden.md

Only these repository files may be created or modified:

- `rtl/vibration_top.sv`
- `tb/tb_vibration_top.sv`
- `docs/integration.md`
- `results/simulation/integration.md`

Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Instantiate existing modules exactly as in Flow and ownership. Forward parameters, reset and handshake signals. Add no replacement logic or changes to child modules. Document the connection diagram and actual overlap opportunities.

## Verification

Compile and run a short model-driven smoke bench at default settings with silence then distinct tones, a held next header, output stall and reset. Check for unconnected signals and handshake loops. Check accepted counts, payload stability during stalls and reset behavior. Use a bounded timeout and fail on discrepancies.

## Evidence and acceptance

Require two complete matching responses and clean reset. Record elaboration diagnostics and response counts. Leave broad regression to 08. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
