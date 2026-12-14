# AXI4-Stream input decoder evidence (prompt 05)

**PASS** in the [baseline regression](regression_summary.txt) with [xsim 2026.1, seed 6463](tools.txt). The summary retains pass status. The [bench](../../tb/tb_axis_input.sv) defines the checks below.

| Item | Value |
|---|---|
| Sources | `rtl/axis_input.sv`, `tb/tb_axis_input.sv` |
| Stimulus | 11 legal frames, 7 malformed requests (opcode, length, header TLAST, reserved bit, channel order, early TLAST, missing TLAST), one mid-frame reset |
| FIFO model | independent random `lo_ready`/`hi_ready`, asymmetric stall rates (0/0, 20/60, 70/10, 25/25 %) |
| Seed | `+SEED`, default 6463 |

See [design and coverage](../../docs/axis_input.md) and [RTL](../../rtl/axis_input.sv). Reproduce from the repository root with `bash scripts/simulate.sh --sim xsim --bench axis_input --seed 6463`.
