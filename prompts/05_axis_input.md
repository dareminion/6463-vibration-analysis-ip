# 05 axis input

**Objective** — Implement request decoding and atomic fanout.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — No other RTL required.

Only these repository files may be created or modified:

- `rtl/axis_input.sv`
- `tb/tb_axis_input.sv`
- `docs/axis_input.md`
- `results/simulation/axis_input.md`

Implement only `axis_input`, its standalone self-checking bench and listed notes and evidence. Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Own header and sample checks, S tagging, protocol_error and frame_done gating. Model each FIFO ready independently in the bench without instantiating FIFOs.

## Verification

Check both copies against expected tokens through asymmetric stalls and gaps. Exercise repeated IDs, premature headers held while busy, invalid opcode, length, reserved bits, channel order, early or missing TLAST and reset recovery. Check accepted counts, payload stability during stalls and reset behavior. Use a bounded timeout and fail on discrepancies.

## Evidence and acceptance

Require 256 identical transfers per path per legal frame and no offending enqueue. Show sticky error and restart behavior. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
