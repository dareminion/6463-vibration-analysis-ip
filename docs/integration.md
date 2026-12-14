# Top-level integration (prompt 07)

RTL: [`rtl/vibration_top.sv`](../rtl/vibration_top.sv) · Smoke bench: [`tb/tb_vibration_top.sv`](../tb/tb_vibration_top.sv) ·
Evidence: [`results/simulation/integration.md`](../results/simulation/integration.md)

> **Status: written, not yet simulated.** The child blocks are also unsimulated
> ([results/simulation/](../results/simulation/)). The integration follows the contract, but
> nothing here has been compiled.

## Connection diagram

```mermaid
flowchart LR
    PS["PS / testbench"] -- "s_axis (AXI4-Stream 32b)" --> IN[axis_input]
    IN -- "lo: S 27b" --> FL["stream_fifo lo<br/>WIDTH 27, DEPTH FIFO_DEPTH"]
    IN -- "hi: S 27b" --> FH["stream_fifo hi<br/>WIDTH 27, DEPTH FIFO_DEPTH"]
    FL --> RL["fir_engine<br/>BAND 0, LANES"]
    FH --> RH["fir_engine<br/>BAND 1, LANES"]
    RL -- "F 26b" --> AL["energy_accumulator<br/>BAND 0"]
    RH -- "F 26b" --> AH["energy_accumulator<br/>BAND 1"]
    AL -- "lo: E 58b" --> OUT[axis_output]
    AH -- "hi: E 58b" --> OUT
    OUT -- "m_axis (AXI4-Stream 32b)" --> PS
    OUT -. frame_done .-> IN
    IN -. protocol_error .-> PS
```

| Instance | Module and parameters | Sink ← driver | Source → load |
|---|---|---|---|
| `u_input` | `axis_input` | `s_axis` ← top ports | `lo` → `u_fifo_lo`, `hi` → `u_fifo_hi`; `protocol_error` → top port |
| `u_fifo_lo` / `u_fifo_hi` | `stream_fifo #(WIDTH 27, DEPTH FIFO_DEPTH)` | `dec_*` | `fir_*_in_*` |
| `u_fir_lo` / `u_fir_hi` | `fir_engine #(BAND 0/1, LANES)` | `fir_*_in_*` | `acc_*_in_*` |
| `u_acc_lo` / `u_acc_hi` | `energy_accumulator #(BAND 0/1)` | `acc_*_in_*` | `fmt_*` |
| `u_output` | `axis_output` | `lo`/`hi` ← `fmt_*` | `m_axis` → top ports; `frame_done` → `u_input` |

- `LANES` (default 4; 1, 4 or 16 allowed) is forwarded to both FIR engines with matching `BAND` values. `FIFO_DEPTH` (default 4) is forwarded to both FIFOs.
- `clk` and `rst_n` go to every instance. One synchronous reset clears the whole IP, which is how the contract discards partial work after a protocol error or a mid-frame abort.
- The top contains no logic beyond the instances. Every file uses `` `default_nettype none ``, so an undeclared or misspelled connection is an elaboration error.

## Handshake loops

The design has no combinational loop. The only combinational ready/valid paths are:

- **Decoder.** `s_axis_tvalid/tdata` → `axis_input` → `lo_valid`/`hi_valid`. The FIFO `in_ready` signals depend only on FIFO occupancy, not on valid.
- **Accumulator.** `axis_output.lo_ready` (slot flags plus the token's channel bit, both registered) → `energy_accumulator.in_ready` → `fir_engine.out_ready` → the FIR's `finish` term. The FIR's `in_ready` is registered state only, so the chain stops there.
- **Completion.** `m_axis_tready` → `frame_done` → the `axis_input` state register only.

No path runs from `m_axis_tready` to `s_axis_tready` or to any output port.

## Where the stages actually overlap

- **Within a frame.** All stages run concurrently on different samples. While the decoder accepts sample *n + k* (bounded by the FIFO depth), each FIR engine computes sample *n*, and each accumulator adds the square of sample *n − 1*.
- **Between bands.** The two FIR/accumulator paths process the same sample at the same time, each fed by its own FIFO. The decoder enqueues each sample once into both FIFOs.
- **Within each FIR.** `LANES` multipliers work in parallel, and the multiply of group *g + 1* overlaps the accumulation of group *g* ([fir_engine.md](fir_engine.md)).
- **Not between frames.** The contract forbids a new header until the cycle after the final response handshake (`frame_done`). Loading frame *i + 1* therefore never overlaps the tail of frame *i*. The frame period is the sum of the streaming time, set by the FIR rate of G + 2 cycles per sample per band, plus fill/drain and the 10-word response. The expected frame period is about 256·(G + 2) cycles plus a small constant. Prompt 08 measures it; it is not measured here.
- **Bottleneck.** The FIR engines: 6 cycles per sample at LANES = 4, against one word per cycle for the decoder and accumulators. The FIFOs smooth the decoder's bursts but cannot raise the steady rate.

## Smoke bench (as written)

[`tb/tb_vibration_top.sv`](../tb/tb_vibration_top.sv) runs at the default `LANES = 4`,
`FIFO_DEPTH = 4`. Both can be overridden at elaboration. It uses model vectors from
`build/vectors/all`: case 0 is silence and case 1 is ch0 50 Hz with ch1 200 Hz.

1. Frame 0 then frame 1, with the second header presented immediately. The bench fails if any header is accepted before the previous response's final handshake.
2. Frame 1 with `m_axis_tready` held low for 300 cycles. The response must stay stable, and no new header may be accepted.
3. Reset while idle, then frame 1.
4. 100 sample words of frame 0, a reset, then frame 1.

Every response word is compared, including TLAST. The bench also checks:

- stability during stalls and no unexpected words;
- `protocol_error` stays 0;
- `s_axis_tready` and `m_axis_tvalid` stay low during reset;
- exactly 5 responses and 50 words in total.

### Commands

```bash
python3 model/golden.py vectors --out build/vectors
mkdir -p build/sim/vibration_top && cd build/sim/vibration_top
cp ../../../model/low.mem ../../../model/high.mem .
cp ../../vectors/all/{request.hex,response.hex,count.txt} .
iverilog -g2012 -s tb_vibration_top -o sim.vvp ../../../rtl/*.sv ../../../tb/tb_vibration_top.sv && vvp -n sim.vvp +SEED=6463
# or: xvlog -sv ../../../rtl/*.sv ../../../tb/tb_vibration_top.sv && xelab tb_vibration_top -s tb_vibration_top && xsim tb_vibration_top -R -testplusarg SEED=6463
# or: verilator --binary --timing -Wno-fatal --top-module tb_vibration_top ../../../rtl/*.sv ../../../tb/tb_vibration_top.sv && ./obj_dir/Vtb_vibration_top +SEED=6463
```

Check the elaboration log for unconnected-port, implicit-net or width warnings; these are the
"unconnected signals" check. `verilator --lint-only -Wall ../../../rtl/*.sv --top-module vibration_top`
gives a stricter lint if Verilator is available. `bash scripts/simulate.sh --bench vibration_top`
(prompt 08) automates the run.
