# Energy accumulator evidence (prompt 03)

**PASS** in the [baseline regression](regression_summary.txt) with [xsim 2026.1, seed 6463](tools.txt). The summary retains pass status. The [bench](../../tb/tb_energy_accumulator.sv) defines the checks below.

| Item | Value |
|---|---|
| Sources | `rtl/energy_accumulator.sv`, `tb/tb_energy_accumulator.sv` |
| Configurations | BAND 0 and BAND 1 in one run |
| Stimulus / reference | generated in the bench (eight patterns), independent 64-bit scoreboard; no model files |
| Seed | `+SEED`, default 6463 |
| Expected counts per pass | 16/16/8/16 frames → 4,096/4,096/2,048/4,096 accepted F tokens and 32/32/16/32 E tokens per band |
| Maximum energy | pass 1 must observe an E token equal to 2^37 |

See [design and coverage](../../docs/energy_accumulator.md) and [RTL](../../rtl/energy_accumulator.sv). Reproduce from the repository root with `bash scripts/simulate.sh --sim xsim --bench energy_accumulator --seed 6463`.
