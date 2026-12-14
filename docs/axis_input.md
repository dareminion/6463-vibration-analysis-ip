# AXI4-Stream input decoder (prompt 05)

RTL: [`rtl/axis_input.sv`](../rtl/axis_input.sv) · Bench: [`tb/tb_axis_input.sv`](../tb/tb_axis_input.sv) ·
Evidence: [`results/simulation/axis_input.md`](../results/simulation/axis_input.md)

> **Status: written, not yet simulated** (no simulator on the development machine; see [environment](environment.md)).

## Role

`axis_input` turns a 257-word request on `s_axis` into 256 S tokens. Each token is offered to
the low-band FIFO (`lo`) and the high-band FIFO (`hi`) **in the same cycle**. The module also
owns all request checking, the sticky `protocol_error`, and the rule that a new header waits for
`frame_done` from the output formatter.

## State machine

| State | `s_axis_tready` | Leaves on |
|---|---|---|
| `ST_HEADER` | 1 | accepted word: legal header → `ST_SAMPLES` (frame ID latched); illegal → `ST_ERROR` |
| `ST_SAMPLES` | `lo_ready && hi_ready` | accepted word: legal → count, and after word 256 → `ST_WAIT`; illegal → `ST_ERROR` |
| `ST_WAIT` | 0 | `frame_done` high, so the next header is accepted in the following cycle |
| `ST_ERROR` | 0 | reset only (`protocol_error` stays 1) |

All readies and valids are ANDed with `rst_n`. Synchronous reset returns the module to
`ST_HEADER` with the error cleared.

## Checks (performed on the accepted word)

| Word | Legal when | Violation example covered by the bench |
|---|---|---|
| header (word 0) | opcode `[31:24] = 1`, length `[15:0] = 128`, TLAST = 0. Frame ID is arbitrary, and repeats are allowed. | opcode 2, length 127, TLAST on the header |
| sample k (words 1–256) | `[31:17] = 0`, channel `[16] = (k−1) mod 2`, TLAST = 1 iff k = 256 | reserved bit 20 set, swapped channel, TLAST on word 100, no TLAST on word 256 |

A violating word completes its handshake but is **suppressed**: no enqueue valid is raised.
`protocol_error` is registered and becomes 1 in the next cycle; it then blocks every later word
until reset. Partial work already in the pipeline is discarded only by resetting the whole IP,
as the contract specifies, and no error packet is produced.

## Atomic fan-out and tagging

- `lo_valid = hi_valid = rst_n && ST_SAMPLES && s_axis_tvalid && lo_ready && hi_ready && legal`. The two copies are therefore raised only together, only when both FIFOs are ready, and never for an illegal word.
- `lo_data = hi_data = {frame_id, channel, start_of_frame, window_end, sample}`:
  - `start_of_frame` = 1 only for word 1, which makes each FIR clear both histories.
  - `window_end` = 1 for words 255 and 256 (the last sample of each channel).
- This forwarding is combinational from `s_axis` to `lo`/`hi`. The contract allows it because a FIFO's `in_ready` never depends on its `in_valid`, so no combinational loop can form.

## Verification plan (bench as written)

The bench instantiates no FIFOs. It drives `lo_ready` and `hi_ready` from independent random
streams, with configurable and asymmetric stall rates plus random 20-cycle holds. It emulates
`frame_done` 3–39 cycles after each legal frame's last sample. Sample values are derived from
the frame ID and word number, so the expected S token is computed independently.

Sequence:

1. Three legal frames: symmetric readiness; a repeated frame ID 0x21 with 20%/60% stalls; reversed 70%/10% stalls with 50% source gaps. Each next header is presented immediately, so it must be held until `frame_done`.
2. The seven malformed requests from the table. After each one, the bench checks the error stays latched and an attempted new header is not accepted within 100 cycles, then resets and sends a legal frame.
3. A reset after 120 samples of a frame, then a legal frame.

The monitor checks every cycle:

- `lo_valid == hi_valid`, identical data, and both readies present whenever valid;
- no enqueue without an accepted input word;
- the exact token for every legal word, and no enqueue for headers or offending words;
- the number of tokens forwarded before an offending word (k − 1);
- `protocol_error` equal to the expected sticky value, with no `tready` while it is set;
- no header acceptance before `frame_done`;
- quiet outputs during reset.

The final summary requires 11 complete legal frames, each with exactly 256 transfers on both
paths, 7 detected violations and 7 blocked requests.

### Commands

```bash
mkdir -p build/sim/axis_input && cd build/sim/axis_input
iverilog -g2012 -s tb_axis_input -o sim.vvp ../../../rtl/axis_input.sv ../../../tb/tb_axis_input.sv && vvp -n sim.vvp +SEED=6463
# or: xvlog -sv <same files> && xelab tb_axis_input -s tb_axis_input && xsim tb_axis_input -R -testplusarg SEED=6463
# or: verilator --binary --timing -Wno-fatal --top-module tb_axis_input <same files> && ./obj_dir/Vtb_axis_input +SEED=6463
```

`bash scripts/simulate.sh --bench axis_input` (prompt 08) runs the same flow.
