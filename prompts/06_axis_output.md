# 06 axis output

**Objective** — Implement result matching, comparison and serialization.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — No other RTL required.

Only these repository files may be created or modified:

- `rtl/axis_output.sv`
- `tb/tb_axis_output.sv`
- `docs/axis_output.md`
- `results/simulation/axis_output.md`

Implement only `axis_output`, its standalone self-checking bench and listed notes and evidence. Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Collect E tokens independently and implement response packing and frame_done per Flow and Wire packets. Document slot occupancy and release.

## Verification

Drive skewed bands, reversed channel arrival, mismatched IDs, wrong bands and occupied slots. Check reset recovery, equal and unequal unsigned energies, high bits, back-to-back sets and stalls on every word including last. Check accepted counts, payload stability during stalls and reset behavior. Use a bounded timeout and fail on discrepancies.

## Evidence and acceptance

Require exact ten-word legal responses, one completion handshake each and no response for mismatched sets. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
