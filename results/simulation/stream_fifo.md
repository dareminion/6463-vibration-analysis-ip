# Stream FIFO evidence (prompt 04)

**PASS** in the [baseline regression](regression_summary.txt) with [xsim 2026.1, seed 6463](tools.txt). The summary retains pass status. The [bench](../../tb/tb_stream_fifo.sv) defines the checks below.

| Item | Value |
|---|---|
| Sources | `rtl/stream_fifo.sv`, `tb/tb_stream_fifo.sv` |
| Tested configurations | WIDTH 27 × DEPTH 2/3/4 and WIDTH 58 × DEPTH 2/3/4 |
| Reference | cycle-exact queue model inside the bench |
| Seed | `+SEED`, default 6463 |

See [design and coverage](../../docs/stream_fifo.md) and [RTL](../../rtl/stream_fifo.sv). Reproduce from the repository root with `bash scripts/simulate.sh --sim xsim --bench stream_fifo --seed 6463`.
