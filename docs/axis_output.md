# AXI4-Stream output formatter (prompt 06)

RTL: [`rtl/axis_output.sv`](../rtl/axis_output.sv) · Bench: [`tb/tb_axis_output.sv`](../tb/tb_axis_output.sv) ·
Evidence: [`results/simulation/axis_output.md`](../results/simulation/axis_output.md)

> **Status: written, not yet simulated** (no simulator on the development machine; see [environment](environment.md)).

## Role

`axis_output` collects the four E tokens of a frame: low and high band, channel 0 and channel 1.
It compares the two energies of each channel and serializes the ten-word response on `m_axis`.
`frame_done` tells the input decoder that the next request may start.

## Slot occupancy and release

| Slot | Filled from | Condition | Expected tag `[49:48]` = {channel, band} |
|---|---|---|---|
| `tok_lo0` | `lo` sink | `lo_data[49] = 0` | `00` |
| `tok_lo1` | `lo` sink | `lo_data[49] = 1` | `10` |
| `tok_hi0` | `hi` sink | `hi_data[49] = 0` | `01` |
| `tok_hi1` | `hi` sink | `hi_data[49] = 1` | `11` |

- **Independent acceptance.** `lo_ready = rst_n && !full[lo_data[49]]`, and likewise for `hi`. Each band is accepted on its own, in any channel order. A token aimed at an occupied slot is backpressured. The ready depends on the token's channel bit; the source holds that bit stable while valid.
- **Matching before serialization.** `m_axis_tvalid` rises only when all four slots are full **and** every slot carries its expected band/channel tag **and** all four frame IDs are equal.
- **Mismatch.** A mismatched set is never emitted. Its slots stay full, which blocks both sinks, until reset. A mismatch can only come from an upstream bug, so the contract provides no error output.
- **Release.** `frame_done = m_axis_tvalid && m_axis_tready && m_axis_tlast` is combinational and lasts exactly the final handshake cycle. At that edge all four slots are released and the word counter returns to 0. No token can arrive during release, because every slot is full while a response is being sent.

## Response packing

Decisions use an unsigned 48-bit compare: `1` LOW if `E_low > E_high`, `2` HIGH if
`E_high > E_low`, `0` TIE otherwise.

| Word | Content |
|---|---|
| 0 / 5 | `{frame_id, channel 0/1, decision[1:0], 21'b0}` |
| 1 / 6 | `E_low[31:0]` |
| 2 / 7 | `{16'b0, E_low[47:32]}` |
| 3 / 8 | `E_high[31:0]` |
| 4 / 9 | `{16'b0, E_high[47:32]}`; TLAST only on word 9 |

`m_axis_tdata` is a multiplexer driven by the registered slots and the 4-bit `word_idx`.
`m_axis_tvalid` depends only on registers, so data, valid and last stay stable while
`m_axis_tready` is low.

## Verification plan (bench as written)

[`tb/tb_axis_output.sv`](../tb/tb_axis_output.sv) scripts E tokens per sink and computes the
expected words independently (its own `decide` function and packing). Scenarios:

1. Skewed bands: the high tokens start 40 cycles after the low tokens.
2. Reversed channel arrival on both sinks. Channel 0 has equal energies (TIE). Channel 1 has energies that differ only in the low bits of values with bit 47 set.
3. Three back-to-back sets with source gaps and 50% output stalls. Every next-set token targets an occupied slot and must wait. Energies include 2^37 vs 0, an all-zero TIE, all-ones vs all-ones − 1, and a carry across the 32-bit word boundary. A frame ID is repeated.
4. Ready asserted only every third cycle, so the response is stalled before the handshake of every word, including the last.
5. Reset after four words of a response; the rest of that response must not appear. Then a recovery set.
6. Mismatched frame IDs: the 0x99 token among 0x98 tokens must produce no response for 300 cycles; then reset and recovery.
7. Wrong band on the low sink: no response; then reset and recovery.

Every cycle the bench checks:

- `frame_done == (handshake && TLAST)`;
- stable `{TLAST, TDATA}` and valid during stalls;
- every word against the expected stream, with any unexpected word failing;
- no acceptance into an occupied slot (slot model), and readiness for a free slot;
- quiet outputs and readies during reset.

The summary requires exactly 9 completed ten-word responses, which is also the number of
`frame_done` pulses.

### Commands

```bash
mkdir -p build/sim/axis_output && cd build/sim/axis_output
iverilog -g2012 -s tb_axis_output -o sim.vvp ../../../rtl/axis_output.sv ../../../tb/tb_axis_output.sv && vvp -n sim.vvp +SEED=6463
# or: xvlog -sv <same files> && xelab tb_axis_output -s tb_axis_output && xsim tb_axis_output -R -testplusarg SEED=6463
# or: verilator --binary --timing -Wno-fatal --top-module tb_axis_output <same files> && ./obj_dir/Vtb_axis_output +SEED=6463
```

`bash scripts/simulate.sh --bench axis_output` (prompt 08) runs the same flow.
