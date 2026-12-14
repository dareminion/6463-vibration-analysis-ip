# Two-Channel, Two-Band Vibration Analysis Accelerator

ECE-GY 6463 Advanced Hardware Design · Darren Kuo, Andy Deng, and Khaliduzzaman Mredul

A SystemVerilog streaming accelerator that, for each of two interleaved vibration channels,
filters 128 samples through a low-band and a high-band 16-tap FIR filter, accumulates the energy
of each band, and reports both energies and the dominant band over AXI4-Stream. A bit-accurate
Python model generates every test vector and expected result.

> **Status.** The design is fully written: RTL, self-checking benches, simulation and synthesis
> automation, and documentation. The **Python golden model is verified**: 26 unit tests pass,
> and vectors regenerate byte-identically ([evidence](results/simulation/golden.md)).
> **No RTL simulation or FPGA synthesis has been run yet**, because the development machine has
> no simulator and no Vivado ([environment](docs/environment.md)). Every RTL result file is
> marked NOT RUN, and no measured cycle, timing or resource number is claimed. The readiness
> audit in [docs/final.md](docs/final.md) lists exactly what is missing.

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
| LANES comparison (optional) | [docs/comparison.md](docs/comparison.md) · [simulation](results/simulation/lanes.md) · [synthesis](results/synthesis/lanes.md) |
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
| [axis_input](rtl/axis_input.sv) | parses and checks requests, tags samples, broadcasts each sample to both bands | each legal word is forwarded combinationally in the cycle it is accepted, to both FIFOs at once ([`forward`](rtl/axis_input.sv#L46)); one word per cycle |
| [stream_fifo](rtl/stream_fifo.sv) ×2 | decouples the decoder from each FIR | registered storage; [ready from occupancy only](rtl/stream_fifo.sv#L40-L41); push and pop in one cycle |
| [fir_engine](rtl/fir_engine.sv) ×2 | 16-tap FIR per band, two channel histories | `LANES` parallel multipliers ([`g_lane`](rtl/fir_engine.sv#L93)), a product register, a balanced adder tree ([tree](rtl/fir_engine.sv#L105)) and a 40-bit accumulator ([L151](rtl/fir_engine.sv#L151)); register delay lines, so no memory reads; local tap ROM ([L40](rtl/fir_engine.sv#L40)). G + 2 cycles per sample, G = 16/LANES |
| [energy_accumulator](rtl/energy_accumulator.sv) ×2 | squares and sums per channel; emits E at each window end | square, add and emit in the cycle of acceptance ([L42-L44](rtl/energy_accumulator.sv#L42-L44)); one token per cycle |
| [axis_output](rtl/axis_output.sv) | pairs tokens, compares, serializes 10 words | one slot per band/channel with backpressure ([L31](rtl/axis_output.sv#L31)); tag check before sending ([L38](rtl/axis_output.sv#L38)); `frame_done` on the final handshake ([L53](rtl/axis_output.sv#L53)) |

**Task-level overlap.** The blocks form a streaming dataflow connected by ready/valid streams,
and no block waits for a whole frame to be buffered. Within a frame, the decoder loads sample
*n + k* while each FIR computes sample *n* and each accumulator adds the square of sample
*n − 1*. The low and high engines process the same sample at the same time. The contract forbids
overlap *between* frames: the next header is accepted only after the previous response's final
handshake (`frame_done`). The frame period is therefore about 256·(G + 2) cycles plus a small
fixed overhead, with the FIR engines as the bottleneck (6 cycles per sample at LANES = 4,
against one word per cycle elsewhere). `tb_system` measures this period and the stage overlap
([definitions](docs/verification.md#measurement-definitions-shared-with-prompts-09-and-10)).
The measurements are pending. Details: [docs/integration.md](docs/integration.md).

**Design alternatives.** The plan considered one MAC per filter (small, 16 groups), sixteen MACs
(fast, larger) and four (the baseline). The same RTL supports all three through `LANES`, and
[docs/comparison.md](docs/comparison.md) defines a like-for-like comparison flow, which has not
been run yet.

## 3. Verification and evaluation

| Layer | Bench / evidence | What it checks | Status |
|---|---|---|---|
| Golden model | [model/test_golden.py](model/test_golden.py) | integer rules, taps, tone winners, packets, regeneration | **PASS**: 26/26 on Python 3.11.9 and 3.14.7 ([results](results/simulation/golden.md)) |
| FIR | [tb/tb_fir_engine.sv](tb/tb_fir_engine.sv) | both bands × LANES 1/4/16 against model traces, stalls, mid-group reset, G + 2 schedule, test-tap sets | NOT RUN |
| Energy | [tb/tb_energy_accumulator.sv](tb/tb_energy_accumulator.sv) | independent 64-bit scoreboard, 2^37 maximum, blocked output, partial reset | NOT RUN |
| FIFO | [tb/tb_stream_fifo.sv](tb/tb_stream_fifo.sv) | depths 2/3/4 × widths 27/58 against a queue model, with coverage counters | NOT RUN |
| Decoder | [tb/tb_axis_input.sv](tb/tb_axis_input.sv) | atomic fan-out under asymmetric stalls, seven malformed requests, sticky error, held headers | NOT RUN |
| Formatter | [tb/tb_axis_output.sv](tb/tb_axis_output.sv) | skew, reversed channels, occupied slots, mismatches, stalls on every word | NOT RUN |
| Integration | [tb/tb_vibration_top.sv](tb/tb_vibration_top.sv) | model frames, held header, output stall, resets | NOT RUN |
| System | [tb/tb_system.sv](tb/tb_system.sv) | 15 model frames continuous and randomized, repeated IDs, malformed requests, mid-frame reset; latency, spacing, stage activity, demo table | NOT RUN |
| Synthesis | [scripts/synthesize.tcl](scripts/synthesize.tcl) | xc7z020clg400-1 at 10 ns; timing, utilization, constraint checks | NOT RUN |

Every bench is self-checking: it compares exact values and tags, counts outputs, detects extra
words and stalled-data changes, has bounded timeouts, and prints a single `TEST PASSED` or
`TEST FAILED` line. The expected energies and decisions for all 15 demo cases are tabulated in
[results/simulation/system.md](results/simulation/system.md); the observed columns are pending.

## 4. Reproducing the results (organization and automation)

Prerequisites:

- Python 3.8+, standard library only.
- One SystemVerilog simulator: Icarus Verilog 12+, Vivado xsim, or Verilator 5 (which also needs a C++ toolchain).
- bash (Linux, macOS or Git Bash).
- Vivado for synthesis.

```bash
python3 -B -m unittest discover -s model -v            # golden model tests
python3 model/golden.py vectors                        # build/vectors/ (also done by simulate.sh)
bash scripts/simulate.sh --bench all --seed 6463       # every bench, LANES 4 -> build/sim/L4_s6463/
bash scripts/simulate.sh --bench system --lanes 16     # system regression for another lane count
mkdir -p build/synth/L4 && vivado -mode batch -nojournal -log build/synth/L4/vivado.log \
    -source scripts/synthesize.tcl -tclargs -lanes 4 -build build/synth/L4 -impl 1 -publish 1
bash scripts/compare.sh --seed 6463                    # optional LANES 1/4/16 comparison
```

| Path | Content |
|---|---|
| `rtl/` | the six synthesizable modules |
| `tb/` | seven self-checking benches |
| `model/` | golden model, its tests, frozen taps |
| `scripts/` | `simulate.sh`, `synthesize.tcl`, `compare.sh` |
| `docs/` | design notes per block, flows, final audit |
| `results/simulation/`, `results/synthesis/` | curated evidence (currently only the golden model has real results) |
| `build/` | generated vectors, simulation and synthesis outputs (git-ignored) |

## 5. Deviations from the plan and limitations

- **Low band shape.** A 16-tap filter at 1 kHz cannot realize the planned 20 Hz lower edge. The low filter is effectively a 0–88 Hz lowpass that passes DC (+0.69 dB). The 50/200 Hz classification still separates by more than 26 dB ([golden.md](docs/golden.md#design-decision-and-known-limitation)).
- **No overlap between frames.** Per the interface contract, a frame cannot start until the previous response finishes. Overlap is within a frame and across bands.
- **Fixed parameters.** Window length 128, opcode 1 and the coefficients are fixed at build time. There is no runtime configuration, DMA or board integration, as the requirements specify.
- **Errors.** No error packet is returned; `protocol_error` stays set until reset.
- **Unverified RTL.** Until the benches and synthesis are run, the RTL, its timing and its resources remain unverified.

## Implementation prompts

The work followed [AGENTS.md](AGENTS.md) and the prompts below. Stages 02–11 were written in
one session at the team's request. Their RTL simulation and synthesis checks remain open.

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
