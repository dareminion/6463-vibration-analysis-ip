# Stream FIFO evidence (prompt 04)

**Status: NOT RUN.** The RTL and bench were written without access to a SystemVerilog simulator
([docs/environment.md](../../docs/environment.md)). Nothing has been compiled or simulated.

| Item | Value |
|---|---|
| Sources | `rtl/stream_fifo.sv`, `tb/tb_stream_fifo.sv` |
| Tested configurations (as written) | WIDTH 27 × DEPTH 2/3/4 and WIDTH 58 × DEPTH 2/3/4 |
| Reference | cycle-exact queue model inside the bench |
| Seed | `+SEED`, default 6463 |
| Pass criterion | log contains `TEST PASSED: tb_stream_fifo` |
| Transfer counts per configuration | not available. The bench prints pushes, pops, simultaneous, full-and-held, empty-read and reset-while-full counts |

## How to produce the evidence

Run the commands in [docs/stream_fifo.md](../../docs/stream_fifo.md#commands) or
`bash scripts/simulate.sh --bench stream_fifo --seed 6463`. Record:

- the simulator and version;
- the six `fifo[i] WIDTH=… DEPTH=…` count lines;
- the final `TEST PASSED`/`TEST FAILED` line.

## Limitations

Unverified until that run is recorded.
