# FIR engine evidence (prompt 02)

**Status: NOT RUN.** No SystemVerilog simulator exists on the development machine (see
[docs/environment.md](../../docs/environment.md)). The RTL and bench were written but have
**not been compiled or simulated**, so this file contains no measured results. The team will
run the bench on a machine with Icarus Verilog, Vivado xsim or Verilator and record the
outcome here.

| Item | Value |
|---|---|
| Sources | `rtl/fir_engine.sv`, `tb/tb_fir_engine.sv` |
| Configurations in one run | BAND 0/1 × LANES 1/4/16 (six DUT instances) |
| Stimulus | `build/vectors/all/s.hex` (15 model cases, 3,840 S tokens), seeded stalls (`+SEED`, default 6463) |
| Reference | `build/vectors/all/f_lo.hex`, `f_hi.hex` from `model/golden.py` |
| Tap sets to run | canonical `model/*.mem`, model `order` test taps, model `extreme` test taps |
| Pass criterion | log contains `TEST PASSED: tb_fir_engine` |
| Compile/elaboration diagnostics | not available |
| Measured cycles per sample | not available. The design value is G + 2 = 18 / 6 / 3, which the bench asserts in pass 1 |
| Accepted / produced counts | not available (3,840 / 3,840 expected per pass) |

## How to produce the evidence

The step-by-step commands are in [docs/fir_engine.md](../../docs/fir_engine.md#commands-to-run-on-a-machine-with-a-simulator).
Once prompt 08's script exists, the single command is
`bash scripts/simulate.sh --bench fir_engine --seed 6463`.

Record:

- the simulator name and version;
- the per-configuration lines printed by the bench (accepted/produced counts, cycles per sample, first-output latency);
- the final `TEST PASSED`/`TEST FAILED` line for each tap set.

Copy any compile errors verbatim.

## Limitations

- No result exists yet for any configuration, so stage 07 integration should not treat this block as verified.
- The bench uses `$readmemh`/`$fscanf` with files staged in the working directory. A missing file is reported as `ERROR ... vectors missing`.
