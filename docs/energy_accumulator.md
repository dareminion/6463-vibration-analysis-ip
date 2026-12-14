# Energy accumulator (prompt 03)

RTL: [`rtl/energy_accumulator.sv`](../rtl/energy_accumulator.sv) · Bench: [`tb/tb_energy_accumulator.sv`](../tb/tb_energy_accumulator.sv) ·
Evidence: [`results/simulation/energy_accumulator.md`](../results/simulation/energy_accumulator.md)

> **Status: written, not yet simulated** (no simulator on the development machine; see [environment](environment.md)).

## Interface and behaviour

`energy_accumulator #(BAND)` has a sink `in` carrying F tokens (26 bits) and a source `out`
carrying E tokens (58 bits). `BAND` is 0 or 1 and is copied into E bit 48.

Each accepted F token updates the sum of its own channel:

- If `window_end = 0`, the sum becomes `sum[ch] + y²`.
- If `window_end = 1`, the module emits `{frame_id, ch, BAND, sum[ch] + y²}` (the final square is included) and resets `sum[ch]` to zero for the next window.

The other channel's sum is untouched. In the contract's frame layout, channel 0 ends on word
255 and channel 1 on word 256, so each band emits E(ch0) and then E(ch1) once per frame.

## Square width and final addition

| Quantity | Width | Bound |
|---|---|---|
| filtered sample `y` | signed 16 | [−32768, 32767] |
| `y²` (`square_s`) | signed 32, always ≥ 0 | ≤ 2^30 (at y = −32768) |
| `square` | 48, zero-extended | ≤ 2^30 |
| `sum0`, `sum1`, `total` | unsigned 48 | ≤ 128 · 2^30 = 2^37 per window, so the top 10 bits stay zero |

The emitted value is the exact integer sum; per the contract it carries 30 fractional bits and
is never rescaled. The square, the add and the output-register load all happen in the cycle the
token is accepted, so there is no square pipeline register. A token can be accepted every cycle
while the output is free.

## Flow control

- `in_ready = rst_n && (!out_valid_q || out_ready)`. While an emitted E token is stalled, the
  module stalls **all** input instead of buffering, so a pending result can never be overwritten.
  This is the contract's "stall upstream" option. Its cost is that stalls on the output (at most
  two E tokens per frame) briefly stop accumulation of the following samples. That is
  negligible, because the FIR in front produces at most one token every three cycles.
- `out_valid` and `in_ready` are gated by `rst_n`. Reset clears both sums and the output
  register, so a window interrupted by reset is discarded.

## Verification plan (bench as written)

[`tb/tb_energy_accumulator.sv`](../tb/tb_energy_accumulator.sv) instantiates BAND = 0 and
BAND = 1 harnesses. Neither reads model files; stimulus is generated in the bench, with frame f
using one of eight patterns:

- zeros;
- constant −32768, which gives the 2^37 maximum;
- constant +32767;
- alternating ±12345 within each channel;
- a last-sample-only impulse (tests inclusion of the final square);
- random full-scale values;
- channel 0 at maximum with channel 1 at 1;
- random 9-bit values.

The scoreboard is independent and 64 bits wide. It sums the squares of the tokens actually
accepted and queues the expected E token at each window end; it also checks that every total
fits in 48 bits.

| Pass | Frames | Traffic | Extra check |
|---|---:|---|---|
| 1 | 16 | continuous input, always-ready output | an E token equal to 2^37 must appear |
| 2 | 16 | 30% input gaps, 50% output stalls, random 30-cycle stalls | — |
| 3 | 8 | output blocked 90% of cycles plus long stalls (adjacent channel ends must wait) | — |
| 4 | 16 | reset after ≥ 300 accepted tokens (inside frame 1), then a clean restart | sums must restart from zero |

Every pass checks:

- exact E tokens (frame ID, channel, band, energy) in order;
- exactly two E tokens per frame and `accepted = 256 × frames`;
- no unexpected outputs;
- stable output while stalled;
- quiet valid and ready during reset;
- a bounded timeout.

### Commands

From the repository root (no vector files are needed):

```bash
mkdir -p build/sim/energy_accumulator && cd build/sim/energy_accumulator
iverilog -g2012 -s tb_energy_accumulator -o sim.vvp ../../../rtl/energy_accumulator.sv ../../../tb/tb_energy_accumulator.sv && vvp -n sim.vvp +SEED=6463
# or: xvlog -sv <same files> && xelab tb_energy_accumulator -s tb_energy_accumulator && xsim tb_energy_accumulator -R -testplusarg SEED=6463
# or: verilator --binary --timing -Wno-fatal --top-module tb_energy_accumulator <same files> && ./obj_dir/Vtb_energy_accumulator +SEED=6463
```

`bash scripts/simulate.sh --bench energy_accumulator` (prompt 08) runs the same flow.
