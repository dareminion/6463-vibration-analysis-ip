# Shared requirements

## Proposed baseline

Sources are the [proposal](../project_proposal.md) and [graded plan](initial_plan.md). The minimum working accelerator is a SystemVerilog stream processor for comparing low and high vibration energy independently on two channels. Python supplies the reference and a simulated PS drives the IP. No board, ADC, DDR, runtime filter configuration or DMA implementation is required.

- Each independent frame contains 128 samples per channel at a demo rate of 1 kHz per channel, alternating 0 then 1. Windows do not overlap. Zero both histories before each frame.
- For channel c and band b, compute y[c,b,n] = Q(sum over k=0…15 of h[b,k] × x[c,n−k]), with negative indices zero. For each band return E = sum over n=0…127 of y². Compare unsigned energies per channel. Larger wins, equality gives TIE.
- Use two concurrent 16-tap FIR engines with four MAC lanes each, separate channel state, local coefficient storage and per-band energy accumulation. Broadcast through two FIFOs. Return both energies and the decision with each channel and frame ID over 32-bit AXI4-Stream.
- Samples and taps are signed Q1.15, products accumulate in at least 40 signed bits, Q rounds and saturates to Q1.15, energy is unsigned 48-bit. Follow [exact integer rules](interfaces.md#arithmetic).
- Offline bandpass design targets approximately 20–90 and 160–240 Hz. These are example bands with no specified ripple or rejection limits. Show actual quantized response and demonstrate 50 Hz and 200 Hz dominance.

## Implementation decisions and evaluation targets

Use the [contract](interfaces.md) for all unspecified details. Freeze one reproducible coefficient pair after model validation. Start with a symmetric Hamming-windowed bandpass design normalized at each band center. Document any refinement and check tone separation after quantization.

Target sustained 2,000 input samples/s including framing under continuous source and ready sink, equivalent to one frame per 128 ms. Four tap groups per sample per engine exclude control and stalls. Measure accepted header-to-final-response latency (inclusive cycles) and successive header spacing over multiple frames. Convert spacing P at clock f to 256f/P samples/s. Distinguish simulation cycles, assumed clock and tool estimates. No promised speedup or fixed FPGA part. Record a supported part and clock constraint before synthesis.

## Verification and synthesis

Require deterministic integer Python tests, standalone self-checking RTL benches and an integrated PS bench. Check exact words, counts, tags, ordering and TLAST, including silence, isolated and swapped tones, mixtures, extremes, successive frames, stalls, reset and malformed input. Use timeouts and detect extra output. Include a demo table or plot of inputs, expected and observed results and mismatch counts.

Evaluate the integrated baseline with FPGA synthesis. Retain tool/version, part, constraints, warnings, timing/slack and LUT, FF, DSP and BRAM reports. Interpret throughput and resource costs against targets. Mark unavailable data explicitly. Optional after baseline verification and synthesis, compare 1 and 16 lanes against 4 under identical conditions. Further pipelining or buffering is optional and requires renewed verification.

## Final grading

Follow the [course submission instructions](https://sdrangan.github.io/hwdesign/docs/projects/final.html). Submit the public GitHub URL. The grader reads the repository without running it. Include README, plans, all sources and benches, runnable automation, linked figures and committed evidence. Keep generated clutter out.

| LLM category | Points | Evidence to show |
|---|---:|---|
| IP interface definition | 4 | Computation (2), messages and connections (2) |
| IP design | 6 | Architecture (2), real stage overlap or justification (2), internal efficiency (2) |
| Verification and evaluation | 7 | Correctness including counts (4), performance and resources (3) |
| Organization and documentation | 3 | Reproduction and automation, possible one-point cleanliness deduction |

Instructor assessment adds up to 5 for 25 total. Explain deviations from the plan and link claims to specific sources and reports.
