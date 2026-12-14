# FIR engine (prompt 02)

RTL: [`rtl/fir_engine.sv`](../rtl/fir_engine.sv) · Bench: [`tb/tb_fir_engine.sv`](../tb/tb_fir_engine.sv) ·
Evidence: [`results/simulation/fir_engine.md`](../results/simulation/fir_engine.md)

> **Status: written, not yet simulated.** No SystemVerilog simulator was available on the
> development machine ([environment](environment.md)). Everything below describes the code as
> written; no cycle count in this file is a measurement.

## Interface

`fir_engine #(BAND, LANES)` has a sink `in` carrying an S token (27 bits) and a source `out`
carrying an F token (26 bits). Both use `valid`/`ready`/`data` names, as specified in
[plans/interfaces.md](../plans/interfaces.md). `BAND` is 0 (low.mem) or 1 (high.mem); `LANES`
is 1, 4 or 16, with 4 the default. Other values stop simulation with an error.

| S field | Use | F field |
|---|---|---|
| [26:19] frame_id | copied | [25:18] |
| [18] channel_id | selects the delay line, copied | [17] |
| [17] start_of_frame | clears **both** delay lines before the sample is inserted | — |
| [16] window_end | copied | [16] |
| [15:0] sample | inserted as the newest history element | [15:0] = Q(Σ h[k]·x[n−k]) |

## Architecture

- **Coefficient ROM.** `taps[0:15]` is loaded with `$readmemh` from `low.mem` (BAND 0) or `high.mem` (BAND 1) in the working directory. The model's canonical files are staged there by the flow (build staging), and tap 0 multiplies the newest sample.
- **Delay lines.** Two 256-bit registers, `hist0` and `hist1` (16 × 16-bit, element k at bits `[16k +: 16]`), one per channel. A channel's line shifts only when that channel's sample is accepted, so channels never mix. `start_of_frame` zeroes both lines and then writes the new sample.
- **Parallel multipliers.** The `g_lane` generate loop creates `LANES` signed 16×16 → 32-bit multipliers. In group `g`, lane `l` reads tap and history element `g·LANES + l` (`tap_index`). With LANES = 16 the index is constant, so each multiplier has a fixed coefficient.
- **Product register.** `prod_q` holds the products, cutting the multiply → add path.
- **Balanced adder tree and accumulator.** A heap-indexed adder tree (log₂ LANES levels) sums the registered products, sign-extended to 40 bits. The 40-bit `acc` adds one group per cycle. No rounding happens between groups, so the sum is exact, as the contract requires.
- **Rounding.** `q15()` applies the contract's Q(A): it widens to 41 bits, takes the magnitude, adds 16384, shifts right by 15, restores the sign and saturates to [−32768, 32767].
- **Output register.** `out_valid_q`/`out_data_q` hold the F token stable until `out_ready`.

### Schedule

For one sample, assuming the output register is free:

| Cycle edge | Action |
|---|---|
| 0 | accept S token, update the delay line, clear `acc` |
| 1 … G | multiply group 0 … G−1 into `prod_q` (G = 16 / LANES) |
| 2 … G+1 | add the previous group into `acc` (overlaps the next multiply) |
| G+2 | load Q(acc) into the output register; the next sample may be accepted at this same edge |

The design therefore takes G + 2 cycles between accepted samples. The table gives the values
the bench asserts in its no-stall pass; they are design values, not measurements.

| LANES | Groups G | Products per cycle | Cycles per sample (design) | Multipliers per engine |
|---:|---:|---:|---:|---:|
| 1 | 16 | 1 | 18 | 1 |
| 4 | 4 | 4 | 6 | 4 |
| 16 | 1 | 16 | 3 | 16 |

Parallelism happens in three places:

- `LANES` products are formed in the same cycle (`g_lane`).
- The multiply of group g+1 overlaps the accumulation of group g (`prod_q` → `acc`).
- In the integrated design the low and high engines run the same sample concurrently, each with its own FIFO.

The requirement of four tap groups per sample per engine (LANES = 4, control excluded) is met:
4 product cycles plus 2 control/pipeline cycles.

### Stall handling and reset

- `in_ready = rst_n && (!busy || (acc_done && !out_valid_q))`. It never depends on `out_ready`, so no combinational path runs from the downstream accumulator to the upstream FIFO.
- A finished sample moves into the output register only when that register is empty or draining (`finish = acc_done && (!out_valid_q || out_ready)`). A stalled F token is never overwritten. While it waits, the next sample can finish computing but is held in `acc`, and no further input is accepted.
- An early accept (taking the next sample at the same edge the result is registered) is allowed only into an empty output register.
- `out_valid` and `in_ready` are ANDed with `rst_n`, so no handshake can complete during reset. Synchronous reset clears both delay lines, the accumulator, the pipeline flags and the output register.

## Verification plan (bench as written)

[`tb/tb_fir_engine.sv`](../tb/tb_fir_engine.sv) instantiates six harnesses: BAND 0/1 × LANES 1/4/16.
Each harness has its own `fir_engine`, an independent seeded xorshift32 stimulus, and an
in-order scoreboard against the model's F trace (`f_lo.hex` or `f_hi.hex`). All 15 model cases
(3,840 S tokens) run back to back, which covers consecutive frames, impulse, isolated channels,
interleaved channels, saturation and extreme inputs. Three passes run in turn:

1. **Continuous input and always-ready output.** Every interval between accepted samples must equal G + 2 (18, 6 or 3).
2. **Random stalls.** 30% input gaps, 40% output stalls, plus random 24-cycle output stalls.
3. **Reset in flight.** Reset is asserted while the LANES = 1 and LANES = 4 instances are busy (mid-group), then a full pass runs from token 0.

Every pass checks:

- Exact token values and tags, in order.
- Accepted count = produced count = 3,840.
- No extra outputs during a 64-cycle drain.
- `out_data` and `out_valid` stable while stalled.
- `out_valid` and `in_ready` low during reset.
- A bounded pass timeout (1,000,000 cycles) and a global watchdog.

The same bench should also be rerun with the model's alternative tap sets. The frozen taps are
symmetric, so they cannot reveal a reversed tap order; the `order` set can. The `extreme` set
drives the 40-bit sum to 2^34 and the energies close to 2^37.

### Commands (to run on a machine with a simulator)

From the repository root, in bash:

```bash
python3 model/golden.py vectors --out build/vectors
mkdir -p build/sim/fir_engine && cd build/sim/fir_engine
cp ../../../model/low.mem ../../../model/high.mem .
cp ../../vectors/all/{s.hex,f_lo.hex,f_hi.hex,count.txt} .
# Icarus Verilog 12+
iverilog -g2012 -s tb_fir_engine -o sim.vvp ../../../rtl/fir_engine.sv ../../../tb/tb_fir_engine.sv && vvp -n sim.vvp +SEED=6463
# or Vivado xsim
xvlog -sv ../../../rtl/fir_engine.sv ../../../tb/tb_fir_engine.sv && xelab tb_fir_engine -s tb_fir_engine && xsim tb_fir_engine -R -testplusarg SEED=6463
# or Verilator 5
verilator --binary --timing -Wno-fatal --top-module tb_fir_engine ../../../rtl/fir_engine.sv ../../../tb/tb_fir_engine.sv && ./obj_dir/Vtb_fir_engine +SEED=6463
```

For the test-tap variants, generate `python3 model/golden.py testtaps --kind order --out build/testtaps/order`
and `python3 model/golden.py vectors --taps-dir build/testtaps/order --out build/vectors_order`.
Then stage `build/testtaps/order/*.mem` and `build/vectors_order/all/*` into a fresh directory
and rerun. Repeat with `--kind extreme`. `scripts/simulate.sh --bench fir_engine` (prompt 08)
automates all three runs.

A passing run ends with `TEST PASSED: tb_fir_engine (seed …)` and prints one line per
configuration with the measured cycles per sample.
