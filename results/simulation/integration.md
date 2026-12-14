# Integration smoke evidence (prompt 07)

**PASS** in the [baseline regression](regression_summary.txt) with [xsim 2026.1, seed 6463](tools.txt). The summary retains pass status. The [bench](../../tb/tb_vibration_top.sv) defines the checks below.

| Item | Value |
|---|---|
| Sources | `rtl/*.sv` (6 modules), `tb/tb_vibration_top.sv` |
| Configuration | LANES = 4, FIFO_DEPTH = 4 (defaults) |
| Stimulus / reference | `build/vectors/all/request.hex`, `response.hex` (cases `silence` and `tone50_tone200`) |

See [design and coverage](../../docs/integration.md) and [RTL](../../rtl/vibration_top.sv). Reproduce from the repository root with `bash scripts/simulate.sh --sim xsim --bench vibration_top --seed 6463`.
