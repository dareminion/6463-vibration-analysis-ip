# AXI4-Stream input decoder evidence (prompt 05)

**Status: NOT RUN.** Written without a SystemVerilog simulator
([docs/environment.md](../../docs/environment.md)). Nothing has been compiled or simulated.

| Item | Value |
|---|---|
| Sources | `rtl/axis_input.sv`, `tb/tb_axis_input.sv` |
| Stimulus | 11 legal frames, 7 malformed requests (opcode, length, header TLAST, reserved bit, channel order, early TLAST, missing TLAST), one mid-frame reset |
| FIFO model | independent random `lo_ready`/`hi_ready`, asymmetric stall rates (0/0, 20/60, 70/10, 25/25 %) |
| Seed | `+SEED`, default 6463 |
| Pass criterion | log contains `TEST PASSED: tb_axis_input` |
| Expected summary line | `legal frames 11 (completed 11), violations 7, blocked checks 7, transfers lo N hi N`, with N identical on both paths |
| Observed results | not available |

## How to produce the evidence

Run the commands in [docs/axis_input.md](../../docs/axis_input.md#commands) or
`bash scripts/simulate.sh --bench axis_input --seed 6463`. Record:

- the simulator and version;
- the summary line;
- the final `TEST PASSED`/`TEST FAILED` line.

## Limitations

Unverified until that run is recorded.
