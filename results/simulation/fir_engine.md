# FIR engine evidence (prompt 02)

**PASS** in the [baseline regression](regression_summary.txt) with [xsim 2026.1, seed 6463](tools.txt). The summary retains pass status. The [bench](../../tb/tb_fir_engine.sv) defines the checks below.

| Item | Value |
|---|---|
| Sources | `rtl/fir_engine.sv`, `tb/tb_fir_engine.sv` |
| Configurations in one run | BAND 0/1 × LANES 1/4/16 (six DUT instances) |
| Stimulus | `build/vectors/all/s.hex` (15 model cases, 3,840 S tokens), seeded stalls (`+SEED`, default 6463) |
| Reference | `build/vectors/all/f_lo.hex`, `f_hi.hex` from `model/golden.py` |
| Tap sets passed | canonical `model/*.mem`, model `order` test taps, model `extreme` test taps |

See [design and coverage](../../docs/fir_engine.md) and [RTL](../../rtl/fir_engine.sv). Reproduce from the repository root with `bash scripts/simulate.sh --sim xsim --bench fir_engine --seed 6463`.
