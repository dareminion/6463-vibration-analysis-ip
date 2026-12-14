# Energy accumulator evidence (prompt 03)

**Status: NOT RUN.** The RTL and the self-checking bench were written on a machine without a
SystemVerilog simulator ([docs/environment.md](../../docs/environment.md)). Nothing has been
compiled or simulated, and no result below is a measurement.

| Item | Value |
|---|---|
| Sources | `rtl/energy_accumulator.sv`, `tb/tb_energy_accumulator.sv` |
| Configurations | BAND 0 and BAND 1 in one run |
| Stimulus / reference | generated in the bench (eight patterns), independent 64-bit scoreboard; no model files |
| Seed | `+SEED`, default 6463 |
| Pass criterion | log contains `TEST PASSED: tb_energy_accumulator` |
| Expected counts per pass | 16/16/8/16 frames → 4,096/4,096/2,048/4,096 accepted F tokens and 32/32/16/32 E tokens per band |
| Maximum energy | pass 1 must observe an E token equal to 2^37 |
| Observed results | not available |

## How to produce the evidence

Run the commands in [docs/energy_accumulator.md](../../docs/energy_accumulator.md#commands),
or `bash scripts/simulate.sh --bench energy_accumulator --seed 6463`. Record:

- the simulator and version;
- the four `pass N` lines and the per-band summary lines (accepted/produced counts, maximum-energy flag);
- the final `TEST PASSED`/`TEST FAILED` line.

## Limitations

- Unverified until the run above is recorded.
- The bench checks behaviour at the module boundary; it does not inspect internal sums directly.
