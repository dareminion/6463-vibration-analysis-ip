# Stream FIFO (prompt 04)

RTL: [`rtl/stream_fifo.sv`](../rtl/stream_fifo.sv) · Bench: [`tb/tb_stream_fifo.sv`](../tb/tb_stream_fifo.sv) ·
Evidence: [`results/simulation/stream_fifo.md`](../results/simulation/stream_fifo.md)

> **PASS** · [xsim 2026.1 regression](../results/simulation/regression_summary.txt), seed 6463.

## Behaviour

`stream_fifo #(WIDTH, DEPTH)` stores tokens in order between a sink `in` and a source `out`.
WIDTH defaults to 27 (the S token) and DEPTH to 4; any WIDTH ≥ 1 and DEPTH ≥ 2 are accepted.

| Signal | Definition in the RTL | Contract rule |
|---|---|---|
| `in_ready` | `rst_n && count != DEPTH` | ready iff space exists before the edge; independent of `in_valid` and `out_ready` |
| `out_valid` | `rst_n && count != 0` | valid iff non-empty outside reset |
| `out_data` | `mem[rd_ptr]` | registered storage; a word written at edge t is visible only after t (no combinational bypass) |

## Storage, occupancy and wrap

- `mem[0:DEPTH-1]` is a register array written only on a push (`in_valid && in_ready`). It has no reset, because valid data is tracked by `count`.
- `wr_ptr` and `rd_ptr` advance on push and pop and wrap explicitly at `DEPTH − 1`. A non-power-of-two DEPTH such as 3 therefore never indexes past the array.
- `count` (width `$clog2(DEPTH + 1)`) increments on push-only, decrements on pop-only, and holds on push+pop or idle.
- A simultaneous push and pop is possible whenever 0 < count < DEPTH. When the FIFO is full, `in_ready` stays low even if a pop happens in the same cycle, because the contract defines ready from the space before the edge. When it is empty, `out_valid` is low, so a pop cannot occur.
- Reset clears the pointers and `count`, discarding all stored tokens. Valid and ready are forced low while `rst_n = 0`.

In the integrated design, the decoder's atomic broadcast relies on `in_ready` never depending
on `in_valid` ([interfaces.md § Flow](../plans/interfaces.md#flow-and-ownership)). That holds
by construction here.

## Verification

[`tb/tb_stream_fifo.sv`](../tb/tb_stream_fifo.sv) runs six configurations in parallel: WIDTH 27
and WIDTH 58 (wider than one 32-bit word), each at DEPTH 2, 3 and 4. A reference queue checks,
**every cycle**:

- `in_ready == (count < DEPTH)`;
- `out_valid == (count > 0)`;
- `out_data` equals the queue head whenever non-empty. This also proves data stays stable during output stalls and that there is no bypass.

Traffic phases:

1. Producer faster (10% idle, 70% consumer stalls), so writes are held while full.
2. Consumer faster (70% idle, 10% stalls), so reads hit an empty FIFO.
3. Balanced random traffic (30/30).
4. Continuous traffic (simultaneous push and pop every cycle).
5. Consumer stopped until every FIFO is full, then reset; ready and valid must be low during reset and the queue empty afterwards.
6. Random traffic.
7. Drain.

Final checks:

- After draining, `pushes = pops + discarded`. Reset adds the pre-reset occupancy to `discarded` and empties the reference queue.
- Coverage: each configuration must record simultaneous transfers, held full writes, empty reads, at least one reset while full, and at least 8 × DEPTH pushes (pointer wrap). Otherwise the bench fails.

The report prints per-configuration transfer counts.

### Commands

```bash
mkdir -p build/sim/stream_fifo && cd build/sim/stream_fifo
iverilog -g2012 -s tb_stream_fifo -o sim.vvp ../../../rtl/stream_fifo.sv ../../../tb/tb_stream_fifo.sv && vvp -n sim.vvp +SEED=6463
# or: xvlog -sv <same files> && xelab tb_stream_fifo -s tb_stream_fifo && xsim tb_stream_fifo -R -testplusarg SEED=6463
# or: verilator --binary --timing -Wno-fatal --top-module tb_stream_fifo <same files> && ./obj_dir/Vtb_stream_fifo +SEED=6463
```

`bash scripts/simulate.sh --bench stream_fifo` (prompt 08) runs the same flow.
