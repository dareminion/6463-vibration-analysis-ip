# AXI4-Stream output formatter evidence (prompt 06)

**PASS** in the [baseline regression](regression_summary.txt) with [xsim 2026.1, seed 6463](tools.txt). The summary retains pass status. The [bench](../../tb/tb_axis_output.sv) defines the checks below.

| Item | Value |
|---|---|
| Sources | `rtl/axis_output.sv`, `tb/tb_axis_output.sv` |
| Scenarios | skewed bands, reversed channels, back-to-back sets with occupied slots, stall before every word, mid-response reset, mismatched frame IDs, wrong band |
| Seed | `+SEED`, default 6463 |

See [design and coverage](../../docs/axis_output.md) and [RTL](../../rtl/axis_output.sv). Reproduce from the repository root with `bash scripts/simulate.sh --sim xsim --bench axis_output --seed 6463`.
