# System verification (prompt 08)

Bench: [`tb/tb_system.sv`](../tb/tb_system.sv) · Automation: [`scripts/simulate.sh`](../scripts/simulate.sh) ·
Evidence: [`results/simulation/system.md`](../results/simulation/system.md)

> **PASS** · [9/9 runs](../results/simulation/regression_summary.txt) and [40/40 system responses per lane configuration](../results/simulation/lanes.md).

## Verification layers

| Layer | What it checks | Where |
|---|---|---|
| Python golden model | integer arithmetic, taps, tone winners, packet formats; 26 unit tests (run and passing) | [docs/golden.md](golden.md), [results/simulation/golden.md](../results/simulation/golden.md) |
| Block benches | each RTL block against the contract, with stalls, resets and malformed input | [fir_engine](fir_engine.md), [energy_accumulator](energy_accumulator.md), [stream_fifo](stream_fifo.md), [axis_input](axis_input.md), [axis_output](axis_output.md) |
| Smoke bench | integrated wiring with two model frames, a held header, an output stall and resets | [integration.md](integration.md) |
| System bench | full regression, timing and stage activity (this page) | `tb/tb_system.sv` |

## Automation: `scripts/simulate.sh`

```bash
bash scripts/simulate.sh --sim xsim --bench all                         # every bench, LANES 4, seed 6463
bash scripts/simulate.sh --sim xsim --bench system --lanes 4 --seed 6463 # regression + timing only
bash scripts/simulate.sh --sim xsim --bench system --lanes 16 --seed 6463 --build build/compare/sim_L16   # reused by prompt 10
```

For each run the script:

1. Uses the selected Python 3.11 environment (`--python` or `$PYTHON`) and a simulator. With `--sim auto` it tries Icarus Verilog (`iverilog`/`vvp`), then Vivado xsim (`xvlog`/`xelab`/`xsim`, including `.bat` on Windows), then Verilator 5 (`--binary --timing`).
2. Regenerates the model vectors (`model/golden.py vectors`) into `<build>/vectors/`. For the FIR bench it also generates the `order` and `extreme` test-tap sets.
3. Creates one isolated run directory per bench under `<build>` (default `build/sim/L<lanes>_s<seed>/`) and stages `low.mem`, `high.mem` and the needed `*.hex`/`count.txt` files into it. Benches open these files by bare name.
4. Compiles with `-g2012` (Icarus), `xvlog -sv` or `verilator --binary --timing`. `LANES` and `FIFO_DEPTH` are overridden only for the integrated benches, via `-P`, `-generic_top` or `-G`. Every bench gets `+SEED=<n>`.
5. Saves `sim.log`, requires `TEST PASSED` with no `TEST FAILED`, and writes `<build>/summary.txt` plus `<build>/tools.txt` (tool versions and options).
6. For the system bench, writes `demo_table.md` by joining the bench's `RESULT phase=1` lines with the model manifest.

`build/` is ignored by git; curated excerpts belong in `results/simulation/`.

## Measurement definitions (shared with prompts 09 and 10)

Every quantity below is a cycle count at the bench clock. A frequency is applied only when
converting to throughput, and it is labeled as assumed.

| Quantity | Definition in `tb_system` |
|---|---|
| Latency | cycles from the accepted header handshake to the final response handshake, inclusive: `rsp_cyc − hdr_cyc + 1` |
| Frame spacing P | cycles between successive accepted header handshakes in the uninterrupted pass (continuous source, always-ready sink) |
| Throughput | `256 · f / P` samples/s at an **assumed** f = 100 MHz (requirement: ≥ 2,000 samples/s) |
| First FIR output | cycles from the header to the first low-band FIR → accumulator handshake |
| Last input | cycles from the header to the input TLAST handshake |
| Stage activity | over the uninterrupted pass: cycles each FIR engine is busy (`in_ready` low), cycles both are busy, samples loaded while a FIR is busy (load/compute overlap), and transfers per internal interface |

All three [continuous runs](../results/simulation/lanes.md) gave P = 256 × (16 / LANES + 2) + 15 cycles. Latency equaled spacing because each new header followed the final response immediately. See the measured load and FIR counters in the linked table.

## Verification fixes

- Vivado compatibility required explicit `input wire logic` net declarations on [RTL ports](../rtl/vibration_top.sv). Testbench task arguments retain ordinary task input declarations.
- The [FIFO bench](../tb/tb_stream_fifo.sv) renamed the reserved SystemVerilog identifier `checker` to `scoreboard_checker`. It counts entries discarded by reset so the final comparison checks pushes against pops plus discards.
- In [run_unit](../scripts/simulate.sh#L167-L169), Bash initializes `name` before expanding it in `dir`. Combining both local declarations could expand an unset variable.
- The recorded flow uses the [Python 3.11 environment](environment.md) for model tests and vector generation.

## `tb_system` phases

| Phase | Traffic | Checks beyond word-exact responses |
|---|---|---|
| 1 | all model frames (15) back to back, continuous source, always-ready sink | latency, spacing, throughput, stage activity. Exact transfer counts: 256 per frame on the decoder, FIR inputs and accumulator inputs; 4 E tokens and 10 response words per frame |
| 2 | the same frames with 30% source gaps, 40% sink stalls and random 40-cycle stalls (seeded) | stability under stalls |
| 3 | frame 1 sent twice (repeated frame ID) | identical responses |
| 4 | seven malformed requests built from frame 2: opcode, length, header TLAST, reserved bit (word 50), channel order (word 7), early TLAST (word 100), missing TLAST (word 256) | `protocol_error` latched within 3 cycles; the next request is blocked for 2,000 cycles with no response words; reset clears it and a legal frame then passes |
| 5 | reset after 150 sample words, then a legal frame | clean recovery |

Every cycle the monitor checks:

- `{TLAST, TDATA}` against the model stream, with any word beyond the expected stream reported as an error;
- TLAST exactly on the tenth word of each response;
- stable output while stalled;
- `s_axis_tready` and `m_axis_tvalid` low during reset;
- `protocol_error` low except after an intentional violation.

At the end the bench requires 2N + 10 responses (40 for N = 15) and 10 words per response. A
bounded wait per word (500,000 cycles) and a global watchdog prevent hangs.

## Coverage against the requirements

| Requirement ([requirements.md](../plans/requirements.md)) | Covered by |
|---|---|
| silence, isolated and swapped tones, mixtures, extremes | model cases `silence`, `isolated_ch0/1`, `tone50_tone200`, `tone200_tone50`, `mix`, `clip`, `extreme_dc`, `alternating`, `impulse_*` (phases 1–2) |
| successive frames, repeated IDs | phases 1–3 |
| stalls | phase 2, plus every block bench |
| reset | phases 4–5, smoke bench, block benches |
| malformed input | phase 4, plus `tb_axis_input` |
| exact words, counts, tags, ordering, TLAST | system monitor, plus block benches |
| timeouts and extra-output detection | every bench |
| demo table of inputs, expected and observed results, mismatch counts | `demo_table.md` from `simulate.sh` |

## Four-lane timing experiment

Run from the repository root with Vivado 2026.1. The [implementation script](../scripts/synthesize.tcl) defaults to `-hold_opt 0` for the original comparison. The following commands enable physical optimization in a separate directory. `-publish 0` preserves the original reports.

```bash
out=build/synth/L4_holdfix
mkdir -p "$out"
vivado -mode batch -nojournal -log "$out/vivado.log"   -source scripts/synthesize.tcl -tclargs -lanes 4 -fifo_depth 4   -part xc7z020clg400-1 -period 10.0 -build "$out" -impl 1 -hold_opt 1 -publish 0
vivado -mode batch -nojournal -log "$out/check_hold.log" -source scripts/check_hold.tcl
```

Compare `summary.txt` and `timing_routed.rpt` in that directory with the saved [optimized summary](../results/synthesis/holdfix_summary.txt) and [timing report](../results/synthesis/timing_holdfix.rpt). [check_hold.tcl](../scripts/check_hold.tcl) opens `build/synth/L4_holdfix/post_route.dcp` and reports up to ten minimum-delay paths each for [internal registers](../results/synthesis/hold_internal.rpt), [paths from inputs](../results/synthesis/hold_input.rpt) and [paths to outputs](../results/synthesis/hold_output.rpt). Use the global setup summary and the worst hold slack in each report for the [timing assessment](../results/synthesis/baseline.md#optional-physical-optimization).
