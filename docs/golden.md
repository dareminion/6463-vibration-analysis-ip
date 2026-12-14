# Golden model (prompt 01)

[`model/golden.py`](../model/golden.py) is the bit-accurate integer oracle for the accelerator.
It also owns the frozen coefficient files [`model/low.mem`](../model/low.mem) and
[`model/high.mem`](../model/high.mem), and it generates every RTL test vector. It uses only the
Python standard library and uses Python 3.11 for the recorded regression. Evidence from running it is in
[`results/simulation/golden.md`](../results/simulation/golden.md).

## Arithmetic implemented

These follow [plans/interfaces.md § Arithmetic](../plans/interfaces.md#arithmetic) exactly.

| Step | Rule | Function |
|---|---|---|
| Real to Q1.15 (samples and taps) | `x·32768`, nearest, exact halves away from zero, clip to [−32768, 32767]. Uses `Fraction`, so floats that sit just below a half do not round up. | `to_q15` |
| Products and sum | signed 16×16 → signed 32, exact sum checked to fit signed 40 bits (true maximum magnitude is 2^34) | `fir_sum` |
| FIR output | `Q(A) = clip(sign(A)·floor((|A|+16384)/32768))` | `q_round` |
| Energy | exact `y²` (≤ 2^30), summed per channel and band; checked < 2^48 (true maximum 2^37) | `energy_stream` |
| Decision | `LOW` (1) if `E_low > E_high`, `HIGH` (2) if `E_high > E_low`, else `TIE` (0); unsigned compare | `classify` |

### Block-level references

The model is organized as the same chain of blocks as the RTL, so each RTL bench can compare
against the matching stage:

| Model function | RTL block | Behaviour |
|---|---|---|
| `build_request` / `decode_request` | `axis_input` | Header `{opcode 1, frame_id, length 128}`, then 256 alternating-channel sample words. Produces 256 S tokens with `start_of_frame` on word 1 and `window_end` on words 255–256. Raises an error on any contract violation. |
| `fir_stream` | `fir_engine` | One F per S. `start_of_frame` clears **both** channel histories before the new sample is inserted. Each channel keeps its own 16-sample history (tap 0 = newest). |
| `energy_stream` | `energy_accumulator` | Squares and adds per channel. On `window_end` it emits `{frame_id, channel, band, energy}` and clears that channel. |
| `format_response` | `axis_output` | Requires exactly one matching low/high token per channel with one frame ID, then emits ten words (TLAST on word 9). |

## Coefficient design (frozen)

Method (`design_bandpass`): an ideal bandpass impulse response
`(sin(2π f₂ t) − sin(2π f₁ t)) / (π t)`, with `t = n − 7.5`, f₁/f₂ = 20/90 Hz (low) or
160/240 Hz (high) at fs = 1 kHz. It is multiplied by a symmetric Hamming window, mirrored
exactly for symmetry, and scaled so that `|H|` is exactly 1 at the band centre (55 Hz and 200 Hz).
The result is quantized with `to_q15`. The pair was frozen with `python model/golden.py taps --write`.
The unit test `test_mem_files_are_frozen_design` and the command `python model/golden.py taps`
recheck that the design still reproduces both files.

Both files hold 16 lines of four lowercase hex digits in two's complement, tap 0 first.

| k | low (int) | low (hex) | high (int) | high (hex) |
|---:|---:|---:|---:|---:|
| 0, 15 | −322 | febe | −355 | fe9d |
| 1, 14 | −405 | fe6b | −199 | ff39 |
| 2, 13 | −455 | fe39 | 1173 | 0495 |
| 3, 12 | 41 | 0029 | 2263 | 08d7 |
| 4, 11 | 1469 | 05bd | −1399 | fa89 |
| 5, 10 | 3715 | 0e83 | −6330 | e746 |
| 6, 9 | 6081 | 17c1 | −2419 | f68d |
| 7, 8 | 7607 | 1db7 | 7019 | 1b6b |

Quantization (measured with `python model/golden.py response`):

- The largest error between designed and quantized taps is 0.388 LSB (low) and 0.339 LSB (high), so both are within the half-LSB bound. Both sets are exactly symmetric.
- `Σ|h|` is 1.2265 (low) and 1.2913 (high). Both exceed 1.0, so a full-scale input with matching signs saturates the filter output. The `clip` vector case does this deliberately.
- 14 of the 16 taps in each band are odd, and odd taps of both signs occur. An input of ±16384 therefore lands exactly on a rounding half step (the `impulse_half` case).

### Measured response of the quantized taps

The table lists `|H|` in dB re unity, for the floating-point design and the frozen integer
taps. It is an excerpt from `python model/golden.py response`; the full table is in the
evidence file.

| f (Hz) | low (float) | low (quantized) | high (float) | high (quantized) | low − high |
|---:|---:|---:|---:|---:|---:|
| 0 | 0.69 | 0.69 | −36.49 | −36.43 | +37.12 |
| 20 | 0.64 | 0.64 | −38.89 | −38.83 | +39.48 |
| 50 | 0.17 | 0.17 | −39.26 | −39.28 | +39.45 |
| 55 | −0.00 | −0.00 | −35.02 | −35.03 | +35.03 |
| 90 | −2.53 | −2.53 | −18.29 | −18.29 | +15.76 |
| 125 | −8.36 | −8.36 | −8.26 | −8.26 | −0.10 |
| 160 | −18.97 | −18.97 | −2.32 | −2.32 | −16.65 |
| 200 | −37.46 | −37.51 | −0.00 | 0.00 | −37.51 |
| 240 | −51.81 | −51.71 | −2.29 | −2.29 | −49.42 |
| 300 | −49.07 | −49.20 | −15.08 | −15.08 | −34.12 |
| 400 | −39.94 | −39.96 | −38.07 | −38.08 | −1.88 |

Half-power bands of the quantized taps (0.5 Hz scan): the low filter's −3 dB band is
0.0–88.0 Hz (peak +0.69 dB at DC). The high filter's is 154.5–245.5 Hz (peak 0.00 dB at 200 Hz).

The tone separation below was measured through the integer model over one 128-sample window:

| Tone | Amplitude | E_low | E_high | E_low/E_high | Decision |
|---:|---:|---:|---:|---:|---|
| 50 Hz | 0.5 | 16753092938 | 7175473 | +33.68 dB | LOW |
| 50 Hz | 0.05 | 167524657 | 72461 | +33.64 dB | LOW |
| 200 Hz | 0.5 | 38192692 | 15891879097 | −26.19 dB | HIGH |
| 200 Hz | 0.05 | 382341 | 158888372 | −26.19 dB | HIGH |

### Design decision and known limitation

No refinement of the starting design was needed: after quantization, 50 Hz and 200 Hz tones are
separated by more than 26 dB at both amplitudes. The high band closely matches its 160–240 Hz
target. The low band cannot: 16 taps at 1 kHz give a frequency resolution of about 62.5 Hz, so
the 20 Hz lower edge is not realizable. The low filter therefore behaves as a 0–88 Hz lowpass
and passes DC with +0.69 dB gain. Consequently, constant inputs (the `extreme_dc` case) are
classified LOW. Above about 350 Hz both filters sit near −40 dB, so tones there would be close
to a tie. The requirements specify no ripple or rejection limits, so these limits are recorded
rather than changed.

## Vectors

`python model/golden.py vectors` writes `build/vectors/` (ignored by git). Every file holds one
fixed-width, zero-padded, lowercase hex token per line:

| File (per case directory) | Lines | Hex digits | Token |
|---|---:|---:|---|
| `request.hex` | 257 | 9 | `{TLAST, TDATA[31:0]}`: header, then 256 samples |
| `s.hex` | 256 | 7 | S (27 bits). The decoder sends identical copies to the low and high paths. |
| `f_lo.hex`, `f_hi.hex` | 256 | 7 | F (26 bits) for band 0 / band 1 |
| `e_lo.hex`, `e_hi.hex` | 2 | 15 | E (58 bits): channel 0, then channel 1 |
| `response.hex` | 10 | 9 | `{TLAST, TDATA[31:0]}` |

`build/vectors/all/` holds each stream concatenated over all cases in `cases.txt` order, plus
`count.txt` (the number of cases), so benches can run every frame back to back.
`manifest.json` records each case's description, parameters, expected energies and decisions,
saturation counts, peak accumulator magnitude and per-file SHA-256.

| Case | Frame ID | Stimulus |
|---|---|---|
| `silence` | 0x00 | zeros on both channels |
| `tone50_tone200` | 0x11 | ch0 50 Hz, ch1 200 Hz, amplitude 0.5 |
| `tone200_tone50` | 0x12 | swapped tones |
| `mix` | 0x13 | ch0 0.45·50 Hz + 0.20·200 Hz; ch1 0.20·50 Hz + 0.45·200 Hz |
| `isolated_ch0` / `isolated_ch1` | 0x14 / 0x15 | one channel toned, the other silent |
| `impulse_full` | 0x16 | ch0 +32767 at n=0; ch1 −32768 at n=5 |
| `impulse_half` | 0x17 | ±16384 impulses: exact rounding half steps on odd taps |
| `clip` | 0x18 | full-scale tap-sign patterns that saturate each band |
| `extreme_dc` | 0x19 | constant +32767 / −32768 |
| `alternating` | 0x1A | 500 Hz and 250 Hz full-scale square waves |
| `noise` | 0x1B | full-scale uniform noise, xorshift32 seed `0x00006463` |
| `noise_small` | 0x1C | 9-bit uniform noise, xorshift32 seed `0x08457341` |
| `tie_impulse` | 0x1D | impulse amplitude found by search (3 for the frozen taps) giving equal nonzero energies |
| `both_low_id_ff` | 0xFF | frame ID 0xFF; 50 Hz 0.9 amplitude (phase π/3) and 60 Hz 0.25 |

Tones use `math.sin` and `to_q15`. Noise uses the model's own `XorShift32` (Marsaglia 13/17/5),
so vectors never depend on Python's `random` implementation. Seeds are the constants above.

### Alternative tap sets for RTL benches

Symmetric taps cannot reveal a reversed tap order, and small taps cannot stress the accumulator
width. `python model/golden.py testtaps --kind order|extreme --out DIR` writes test tap files,
and `vectors --taps-dir DIR --out DIR2` regenerates every trace with them:

- `order`: distinct, asymmetric taps including 32767 and −32768.
- `extreme`: all −32768 taps (low band) and alternating 32767/−32768 taps (high band). These reach |A| = 2^34 and window energies within 0.05% of 2^37.

These files are only for benches. The canonical design always uses `model/*.mem`.

## Reproduction

From the repository root:

```bash
python model/golden.py taps                         # frozen .mem files match the design
python -B -m unittest discover -s model -v          # 26 deterministic tests (-B keeps model/ free of __pycache__)
python model/golden.py vectors                      # writes build/vectors/
python model/golden.py response                     # quantized response and tone separation
python model/golden.py cases                        # expected energies/decisions table
python model/golden.py testtaps --kind order --out build/testtaps/order
python model/golden.py vectors --taps-dir build/testtaps/order --out build/vectors_order
```

Use Python 3.11 for reproduction. 3.11.9 and 3.14.7 were both tested and produce
byte-identical vectors.

## What the unit tests check

[`model/test_golden.py`](../model/test_golden.py) computes expected values with its own helpers:
`ref_q` (exact `Fraction` rounding) and `ref_filter` (a direct convolution with negative indices
treated as zero). It covers:

- Q1.15 conversion, including the float just below a half step.
- Q half steps and saturation edges, plus 20,000 random accumulators against `ref_q`, and 40-bit overflow detection.
- Unsigned compares and ties.
- The frozen `.mem` file format and contents, tap symmetry, the ≤ 0.5 LSB quantization bound, unity gain at the band centres and >20 dB tone selectivity.
- Impulse order (asymmetric taps), impulse alignment (frozen taps), signed half steps and channel isolation.
- History clear on `start_of_frame`, with a negative control showing the check would notice stale history.
- Reachable clipping, and every case against the direct reference.
- The 2^37 maximum energy and its response packing, emission order and per-channel clear.
- Swapped tones, mixtures and isolated channels.
- Request, S, F, E and response counts, tags and TLAST for every case.
- Rejection of nine malformed request types and of mismatched energy sets.
- Byte-identical regeneration, file shapes and concatenations, a file round trip through every block reference, and in-range alternative tap sets.

## Limitations

- Tones and the tap design use the platform's `math.sin`/`cos`. Vectors were byte-identical across the two local interpreters, but other operating systems were not tested. The frozen `.mem` files remain canonical, and `golden.py taps` detects any drift.
- The model describes **what** each block must output, not cycle timing. Latency and throughput are reported in the [system results](../results/simulation/system.md).
- Malformed requests are covered by the decoder reference's rejections; RTL error benches build their own malformed stimulus.
