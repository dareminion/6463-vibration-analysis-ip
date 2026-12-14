# Integration smoke evidence (prompt 07)

**Status: NOT RUN.** `rtl/vibration_top.sv` and `tb/tb_vibration_top.sv` were written on a
machine without a SystemVerilog simulator ([docs/environment.md](../../docs/environment.md)).
The prerequisite block results (prompts 02–06) are also NOT RUN, so the acceptance gate for
this stage, two complete matching responses plus a clean reset, is **not yet met**.

| Item | Value |
|---|---|
| Sources | `rtl/*.sv` (6 modules), `tb/tb_vibration_top.sv` |
| Configuration | LANES = 4, FIFO_DEPTH = 4 (defaults) |
| Stimulus / reference | `build/vectors/all/request.hex`, `response.hex` (cases `silence` and `tone50_tone200`) |
| Pass criterion | log contains `TEST PASSED: tb_vibration_top`, with summary `responses 5, response words 50` |
| Elaboration diagnostics | not available (no compiler run) |
| Response counts | not available |

## How to produce the evidence

Run the commands in [docs/integration.md](../../docs/integration.md#commands) or
`bash scripts/simulate.sh --bench vibration_top --seed 6463`. Record:

- the simulator and version;
- elaboration warnings, especially unconnected ports, implicit nets and width mismatches;
- the `responses … words …` line;
- the final `TEST PASSED`/`TEST FAILED` line.
