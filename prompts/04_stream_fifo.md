# 04 stream fifo

**Objective** — Implement the synchronous stream buffer.

## Prerequisites and scope

Read AGENTS.md and follow plans/requirements.md and plans/interfaces.md, including the applicable acceptance targets and port conventions. Read docs/environment.md for tool context. Additional inputs (read only) — No other RTL required.

Only these repository files may be created or modified:

- `rtl/stream_fifo.sv`
- `tb/tb_stream_fifo.sv`
- `docs/stream_fifo.md`
- `results/simulation/stream_fifo.md`

Implement only `stream_fifo`, its standalone self-checking bench and listed notes and evidence. Inspect available tools first. Keep disposable outputs in ignored build/ directories. Preserve existing verified functionality.

## Work

Follow FIFO flow rules. Handle non-power-of-two wrap and concurrent operations. Document occupancy, storage and ready generation.

## Verification

Compare against a queue at depths 2, 3 and 4 with WIDTH 27 and another width. Cover empty reads, full writes held until ready, simultaneous transfers, wrap, random stalls and reset while full. Check accepted counts, payload stability during stalls and reset behavior. Use a bounded timeout and fail on discrepancies.

## Evidence and acceptance

Require no loss, duplication, reordering or unstable stalled data. Report tested configurations and transfer counts. Document design choices and reproduction steps in the listed docs file. Record actual commands, versions, configurations, outcomes and limitations in the listed results files. Never fabricate results or present predictions as measurements.

## Stop

Stop after the listed checks and deliverables. If a required input, tool or interface blocks completion, report the specific gap and unverified checks. Do not change dependencies, commit, push or start another prompt.
