# AXI4-Stream output formatter evidence (prompt 06)

**Status: NOT RUN.** Written without a SystemVerilog simulator
([docs/environment.md](../../docs/environment.md)). Nothing has been compiled or simulated.

| Item | Value |
|---|---|
| Sources | `rtl/axis_output.sv`, `tb/tb_axis_output.sv` |
| Scenarios | skewed bands, reversed channels, back-to-back sets with occupied slots, stall before every word, mid-response reset, mismatched frame IDs, wrong band |
| Seed | `+SEED`, default 6463 |
| Pass criterion | log contains `TEST PASSED: tb_axis_output` |
| Expected summary line | `legal sets 9, completed responses 9, response words 94` or `95` (9 × 10, plus the 4–5 words sent before the mid-response reset) |
| Observed results | not available |

## How to produce the evidence

Run the commands in [docs/axis_output.md](../../docs/axis_output.md#commands) or
`bash scripts/simulate.sh --bench axis_output --seed 6463`. Record:

- the simulator and version;
- the summary line;
- the final `TEST PASSED`/`TEST FAILED` line.

## Limitations

- Unverified until that run is recorded.
- The word total in the summary line depends on whether a fifth word completes in the cycle the reset is requested. Only the completed-response count is asserted.
