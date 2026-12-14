# Two-Channel, Two-Band Vibration Analysis Accelerator

ECE-GY 6463 Advanced Hardware Design · Darren Kuo, Andy Deng, and Khaliduzzaman Mredul

A SystemVerilog streaming accelerator that, for each of two interleaved vibration channels,
filters 128 samples through a low-band and a high-band 16-tap FIR filter, accumulates the energy
of each band, and reports both energies and the dominant band over AXI4-Stream. A bit-accurate
Python model generates every test vector and expected result.

**[26/26 Python tests](results/simulation/python_tests.txt) and [9/9 baseline RTL runs](results/simulation/regression_summary.txt) passed.** [System verification](results/simulation/lanes.md), synthesis and routing completed for all three lane counts. The four-lane baseline meets setup at 100 MHz. **All three configurations fail hold.** See the [grading audit](docs/final.md).

## Index

| Topic | Documents |
|---|---|
| Original scope | [project_proposal.md](project_proposal.md), [plans/initial_plan.md](plans/initial_plan.md) |
| Requirements and contract | [plans/requirements.md](plans/requirements.md), [plans/interfaces.md](plans/interfaces.md), [plans/implementation_order.md](plans/implementation_order.md) |
| Tools | [docs/environment.md](docs/environment.md) |
| Golden model and vectors | [docs/golden.md](docs/golden.md) · [results](results/simulation/golden.md) |
| Blocks | [fir_engine](docs/fir_engine.md) · [energy_accumulator](docs/energy_accumulator.md) · [stream_fifo](docs/stream_fifo.md) · [axis_input](docs/axis_input.md) · [axis_output](docs/axis_output.md) |
| Integration | [docs/integration.md](docs/integration.md) · [smoke results](results/simulation/integration.md) |
| System verification | [docs/verification.md](docs/verification.md) · [results](results/simulation/system.md) |
| Synthesis | [docs/synthesis.md](docs/synthesis.md) · [results](results/synthesis/baseline.md) |
| LANES comparison | [docs/comparison.md](docs/comparison.md) · [simulation](results/simulation/lanes.md) · [synthesis](results/synthesis/lanes.md) |
| Final audit and submission steps | [docs/final.md](docs/final.md) |

## 1. What the IP computes (interface definition)

For channel c ∈ {0, 1}, band b ∈ {low, high} and sample n = 0…127 of a frame:

- y[c,b,n] = Q( Σ_{k=0}^{15} h[b,k] · x[c,n−k] ), with x[c,m] = 0 for m < 0. Each frame starts from zeroed histories.
- E[c,b] = Σ_{n=0}^{127} y[c,b,n]²
- decision[c] = LOW (1) if E[c,low] > E[c,high], HIGH (2) if the reverse, TIE (0) if equal.

Number formats:

- Samples and taps are signed Q1.15.
- Products are exact 32-bit values, summed exactly in 40 bits.
- Q(A) = clip(sign(A)·⌊(|A| + 16384)/32768⌋) to [−32768, 32767].
- Energies are exact unsigned 48-bit integers (at most 2^37).

The taps are a frozen Hamming-windowed bandpass pair: [model/low.mem](model/low.mem) (20–90 Hz
design) and [model/high.mem](model/high.mem) (160–240 Hz). After quantization they separate a
50 Hz tone from a 200 Hz tone by more than 26 dB ([measured response](docs/golden.md#measured-response-of-the-quantized-taps)).

**Top-level ports** ([rtl/vibration_top.sv](rtl/vibration_top.sv)): `clk`, `rst_n` (synchronous,
active low); AXI4-Stream sink `s_axis_{tvalid,tready,tdata[31:0],tlast}`; AXI4-Stream source
`m_axis_{tvalid,tready,tdata[31:0],tlast}`; `protocol_error`. Parameters: `LANES` (1/4/16,
default 4) and `FIFO_DEPTH` (default 4).

| Message | Words | Layout |
|---|---|---|
| Request (PS → IP) | 257 | word 0: `[31:24]` opcode 1, `[23:16]` frame_id, `[15:0]` length 128. Words 1–256: `[31:17]` zero, `[16]` channel alternating 0,1, `[15:0]` sample. TLAST on word 256 only |
| Response (IP → PS) | 10 | words 0–4 channel 0, words 5–9 channel 1. Offset 0: `[31:24]` frame_id, `[23]` channel, `[22:21]` decision. Offsets 1–4: E_low[31:0], E_low[47:32], E_high[31:0], E_high[47:32]. TLAST on word 9 only |
| Internal S token (decoder → FIR) | 27 bits | frame_id, channel, start_of_frame, window_end, sample |
| Internal F token (FIR → accumulator) | 26 bits | frame_id, channel, window_end, filtered sample |
| Internal E token (accumulator → formatter) | 58 bits | frame_id, channel, band, energy[47:0] |

Transfer on a rising edge with valid and ready high. Hold data and TLAST stable through stalls. Reserved bits and unused upper energy bits are zero. Reset discards partial work.

A malformed request (wrong opcode or length, reserved bits set, wrong channel order, or
misplaced or missing TLAST) is dropped and latches `protocol_error` until reset. Full contract:
[plans/interfaces.md](plans/interfaces.md).

## 2. Architecture (IP design)

```mermaid
flowchart LR
    PS["PS / testbench"] -- "s_axis 32b" --> IN[axis_input]
    IN -- "S 27b" --> FL["stream_fifo (lo)"]
    IN -- "S 27b" --> FH["stream_fifo (hi)"]
    FL --> RL["fir_engine BAND 0<br/>LANES MACs"]
    FH --> RH["fir_engine BAND 1<br/>LANES MACs"]
    RL -- "F 26b" --> AL["energy_accumulator BAND 0"]
    RH -- "F 26b" --> AH["energy_accumulator BAND 1"]
    AL -- "E 58b" --> OUT[axis_output]
    AH -- "E 58b" --> OUT
    OUT -- "m_axis 32b" --> PS
    OUT -. frame_done .-> IN
```

| Block | Role | Efficiency inside the block (code) |
|---|---|---|
| [axis_input](rtl/axis_input.sv) | parses and checks requests, tags samples, broadcasts each sample to both bands | each legal sample is forwarded combinationally in the cycle it is accepted, to both FIFOs at once ([`forward`](rtl/axis_input.sv#L46)); one word per cycle |
| [stream_fifo](rtl/stream_fifo.sv) ×2 | decouples the decoder from each FIR | registered storage; [ready from occupancy only](rtl/stream_fifo.sv#L40-L41); push and pop in one cycle |
| [fir_engine](rtl/fir_engine.sv) ×2 | 16-tap FIR per band, two channel histories | `LANES` parallel multipliers ([`g_lane`](rtl/fir_engine.sv#L93)), a product register, a balanced adder tree ([tree](rtl/fir_engine.sv#L105)) and a 40-bit accumulator ([L151](rtl/fir_engine.sv#L151)); register delay lines, so no memory reads; local tap ROM ([L40](rtl/fir_engine.sv#L40)). G + 2 cycles per sample, G = 16/LANES |
| [energy_accumulator](rtl/energy_accumulator.sv) ×2 | squares and sums per channel; emits E at each window end | square and add on acceptance, registering the result at window end ([L42-L44](rtl/energy_accumulator.sv#L42-L44)); one token per cycle |
| [axis_output](rtl/axis_output.sv) | pairs tokens, compares, serializes 10 words | one slot per band/channel with backpressure ([L31](rtl/axis_output.sv#L31)); tag check before sending ([L38](rtl/axis_output.sv#L38)); `frame_done` on the final handshake ([L53](rtl/axis_output.sv#L53)) |

**Within-frame concurrency.** In 15 continuous frames, [ACTIVITY](results/simulation/system_summary.txt) recorded 19,200 busy cycles for each FIR and 19,200 for both together. The decoder accepted 3,810 of 3,840 samples while the FIRs were busy (`in_ready` low). Separate FIFOs let loading overlap computation. The baseline FIR accepts a sample every six cycles without stalls. The next header waits for the final response handshake, so frames never overlap. See [integration](docs/integration.md) and [counter definitions](docs/verification.md).

## 3. Verification and evaluation

| Layer | Bench / evidence | What it checks | Status |
|---|---|---|---|
| Golden model | [model/test_golden.py](model/test_golden.py) | integer rules, taps, tone winners, packets, regeneration | [PASS 26/26](results/simulation/python_tests.txt) |
| FIR | [tb/tb_fir_engine.sv](tb/tb_fir_engine.sv) | both bands × LANES 1/4/16 against model traces, stalls, mid-group reset, G + 2 schedule, test-tap sets | [PASS](results/simulation/fir_engine.md) |
| Energy | [tb/tb_energy_accumulator.sv](tb/tb_energy_accumulator.sv) | independent 64-bit scoreboard, 2^37 maximum, blocked output, partial reset | [PASS](results/simulation/energy_accumulator.md) |
| FIFO | [tb/tb_stream_fifo.sv](tb/tb_stream_fifo.sv) | depths 2/3/4 × widths 27/58 against a queue model, with coverage counters | [PASS](results/simulation/stream_fifo.md) |
| Decoder | [tb/tb_axis_input.sv](tb/tb_axis_input.sv) | atomic fan-out under asymmetric stalls, seven malformed requests, sticky error, held headers | [PASS](results/simulation/axis_input.md) |
| Formatter | [tb/tb_axis_output.sv](tb/tb_axis_output.sv) | skew, reversed channels, occupied slots, mismatches, stalls on every word | [PASS](results/simulation/axis_output.md) |
| Integration | [tb/tb_vibration_top.sv](tb/tb_vibration_top.sv) | model frames, held header, output stall, resets | [PASS](results/simulation/integration.md) |
| System | [tb/tb_system.sv](tb/tb_system.sv) | 15 model frames continuous and randomized, repeated IDs, malformed requests, mid-frame reset; latency, spacing, stage activity, demo table | [PASS](results/simulation/system.md) |
| Synthesis | [scripts/synthesize.tcl](scripts/synthesize.tcl) | xc7z020clg400-1 at 10 ns; timing, utilization, constraint checks | [Routed, hold fails](results/synthesis/baseline.md) |

The [system monitor](tb/tb_system.sv) checked 40/40 responses (400 words) per configuration across continuous traffic, stalls, repeated IDs, errors and resets. The [baseline demo](results/simulation/demo_table.md) shows zero mismatches across all 15 continuous frames.

### Architecture comparison

| LANES | Latency / spacing (cycles) | µs at 100 MHz | Samples/s at 100 MHz | LUT | FF | DSP | BRAM | WNS ns | WHS ns | Setup Fmax est. MHz |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 4,623 | 46.230 | 5,537,529.7 | 1,320 | 1,697 | 4 | 0 | +1.330 | −0.441 | 115.3 |
| **4** | **1,551** | **15.510** | **16,505,480.3** | 1,712 | 1,742 | 10 | 0 | +1.402 | −0.441 | 116.3 |
| 16 | 783 | 7.830 | 32,694,763.7 | 2,424 | 2,583 | 34 | 0 | −0.256 | −0.432 | 97.5 |

Each row combines 15 continuous xsim frames (seed 6463, FIFO_DEPTH=4) with Vivado 2026.1 post-route results for `xc7z020clg400-1` at 10 ns. Inclusive latency and header spacing P were identical. Time and aggregate rate (256 × 100 MHz / P) are projections from simulation. Setup-only Fmax is 1000 / (10 − WNS in ns).

**No configuration achieved full timing closure.** All have negative hold slack. LANES=16 also misses setup at 100 MHz, so its 32.69 million samples/s is a nominal projection only.

**Why LANES=4?** It delivers 4,623 / 1,551 ≈ 2.98× the nominal throughput of one lane while meeting the 100 MHz setup constraint. It uses 10 DSPs versus 34 for sixteen lanes. Its projected capacity exceeds the 2,000 samples/s target by about 8,253×.

The [baseline hold violation](results/synthesis/hold_boundary_path.txt) is an external input-to-register path under zero-delay out-of-context constraints. See [comparison method](docs/comparison.md), [combined evidence](results/synthesis/lanes_summary.md), [timing](results/synthesis/timing.rpt), [utilization](results/synthesis/utilization.rpt) and [hierarchy](results/synthesis/utilization_hier.rpt).

### Additional four-lane timing experiment

The [optional physical optimization](results/synthesis/baseline.md#optional-physical-optimization) improved [setup WNS](results/synthesis/timing_holdfix.rpt) from +1.402 to +1.648 ns. The analyzed internal register-to-register paths met setup and [hold (+0.088 ns)](results/synthesis/hold_internal.rpt) at 100 MHz. The [input boundary](results/synthesis/hold_input.rpt) still set global WHS at −0.441 ns under zero-delay out-of-context constraints. The original comparison above is unchanged. See [reproduction commands](docs/verification.md#four-lane-timing-experiment).

## 4. Reproducing the results (organization and automation)

From the repository root, use Bash, Python 3.11 as `python3` and Vivado 2026.1 with xsim on PATH ([environment](docs/environment.md)). The publication option refreshes the baseline timing and utilization reports.

```bash
python3 -B -m unittest discover -s model -v            # golden model tests
python3 model/golden.py vectors                        # build/vectors/ (also done by simulate.sh)
bash scripts/simulate.sh --sim xsim --bench all --seed 6463       # every bench, LANES 4 -> build/sim/L4_s6463/
bash scripts/simulate.sh --sim xsim --bench system --lanes 16     # system regression for another lane count
mkdir -p build/synth/L4 && vivado -mode batch -nojournal -log build/synth/L4/vivado.log \
    -source scripts/synthesize.tcl -tclargs -lanes 4 -build build/synth/L4 -impl 1 -publish 1
bash scripts/compare.sh --sim xsim --seed 6463                    # LANES 1/4/16 comparison
```

| Path | Content |
|---|---|
| `rtl/` | the six synthesizable modules |
| `tb/` | seven self-checking benches |
| `model/` | golden model, its tests, frozen taps |
| `scripts/` | `simulate.sh`, `synthesize.tcl`, `check_hold.tcl`, `compare.sh` |
| `docs/` | design notes per block, flows, final audit |
| `results/simulation/`, `results/synthesis/` | curated evidence (simulation and implementation) |
| `build/` | generated vectors, simulation and synthesis outputs (git-ignored) |

## 5. Deviations from the plan and limitations

- **Low band shape.** A 16-tap filter at 1 kHz cannot realize the planned 20 Hz lower edge. The low filter is effectively a 0–88 Hz lowpass that passes DC (+0.69 dB). The 50/200 Hz classification still separates by more than 26 dB ([golden.md](docs/golden.md#design-decision-and-known-limitation)).
- **No overlap between frames.** Per the interface contract, a frame cannot start until the previous response finishes. Overlap is within a frame and across bands.
- **Fixed parameters.** Window length 128, opcode 1 and the coefficients are fixed at build time. There is no runtime configuration, DMA or board integration, as the requirements specify.
- **Errors.** No error packet is returned; `protocol_error` stays set until reset.
## Implementation prompts

The original task descriptions record the development sequence. The [audit](docs/final.md) covers the completed runs.

- [00 environment setup](prompts/00_environment_setup.md)
- [01 golden model](prompts/01_golden_model.md)
- [02 fir engine](prompts/02_fir_engine.md)
- [03 energy accumulator](prompts/03_energy_accumulator.md)
- [04 stream fifo](prompts/04_stream_fifo.md)
- [05 axis input](prompts/05_axis_input.md)
- [06 axis output](prompts/06_axis_output.md)
- [07 top level integration](prompts/07_top_level_integration.md)
- [08 system verification](prompts/08_system_verification.md)
- [09 synthesis](prompts/09_synthesis.md)
- [10 architecture comparison](prompts/10_architecture_comparison.md)
- [11 final documentation](prompts/11_final_documentation.md)
