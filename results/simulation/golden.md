# Golden model evidence (prompt 01)

Recorded 2026-12-13 on Windows 11 Enterprise 10.0.26200 (see [docs/environment.md](../../docs/environment.md)).
Interpreters: Python 3.11.9 (`python`) and Python 3.14.7 (`py -3.14`). Only the standard
library was used. Design notes are in [docs/golden.md](../../docs/golden.md).

**Outcome: PASS.** All 26 unit tests pass on both interpreters. Every deliberate model bug in
the mutation check was caught. Vectors regenerate byte-identically, and the tone winners are
correct.

## Commands and outcomes

All commands were run from the repository root.

| Command | Outcome |
|---|---|
| `python model/golden.py taps --write` | Froze `model/low.mem` and `model/high.mem` (run once). |
| `python model/golden.py taps` | `low.mem: matches the Hamming bandpass design`; `high.mem: matches ...`; exit 0. |
| `python -B -m unittest discover -s model -v` | `Ran 26 tests in 7.944s` / `OK` (Python 3.11.9). |
| `py -3.14 -B -m unittest discover -s model` | `Ran 26 tests in 5.573s` / `OK` (Python 3.14.7). |
| `python model/golden.py vectors` | `wrote 15 cases to ...\build\vectors` (115 files). |
| `python model/golden.py vectors --out build/regen_a` and `--out build/regen_b`, then `diff -r build/regen_a build/regen_b` | exit 0 (identical). |
| `diff -r build/vectors build/regen_a` | exit 0 (identical). |
| `py -3.14 model/golden.py vectors --out build/regen_py314`, then `diff -r build/regen_a build/regen_py314` | exit 0 (identical across interpreters). |
| `python model/golden.py testtaps --kind order/extreme ...` and `vectors --taps-dir ...` | 15 cases each. The extreme set reaches peak \|A\| = 2^34 (also asserted by the test). |
| `python -B build/scratch/mutate_golden.py` (disposable script in ignored `build/`) | 8 of 8 mutants killed (table below). |

The SHA-256 hashes below were produced by Git Bash `sha256sum`:

| File | SHA-256 |
|---|---|
| `model/low.mem` | `67c027f9c20e60c8928cf4fe1a32287fdfcb6109f0de0bbba09c068f27cb73f8` |
| `model/high.mem` | `faf835bc43bf9ea844344a3f5cfbc092cf9ef8c9357a9e1d8d979ebdf283d05b` |
| `build/vectors/manifest.json` (all three regenerations) | `d80c251268f14e17d1301ba3e923e5b471efbbb2aa55f056fdaf30391bc3eac9` |
| `build/vectors/all/request.hex` | `d3d268ae5c663a1807159fdf8265aa42658874227ed3d5c81edb9b70814b9186` |
| `build/vectors/all/response.hex` | `2ef640ec1d1ff6a943bbb4c308222f645810dba1c013b7deb5915dcbd8046fc5` |

## Unit test summary (26 tests, all `ok`)

| Group | Tests |
|---|---|
| Arithmetic (4) | Q1.15 conversion halves and clipping; Q half steps and saturation; 20,000 random sums against the exact reference; unsigned compare and ties |
| Taps (3) | frozen `.mem` format and contents; symmetry and ≤ 0.5 LSB error; unity at band centre and >20 dB selectivity at 50/200 Hz |
| Filter (7) | asymmetric impulse order; frozen-tap impulse alignment; signed half steps; channel isolation; `start_of_frame` clear (with negative control); clipping reached; all 15 cases against the direct reference |
| Energy (3) | 2^37 maximum and its packing; emission order and per-channel clear; zero and nonzero ties |
| Tones (2) | swapped 50/200 Hz tones; mixture and isolated channels |
| Packets (3) | counts, tags and TLAST for every case; nine malformed request types rejected; mismatched energy sets rejected |
| Vectors (4) | byte-identical regeneration; file shapes and `all/` concatenation; file round trip through every block reference; alternative tap sets in range |

### Mutation check

Each line is a deliberate bug injected into the model; the count is how many tests then failed.

| Mutant | Failing tests |
|---|---:|
| Q truncates instead of rounding | 24 |
| Q rounds half to even | 5 |
| taps applied in reverse order | 1 (only the asymmetric-tap test can see this) |
| energy not cleared after emission | 1 |
| `start_of_frame` on word 2 | 30 |
| LOW/HIGH codes swapped | 16 |
| Q1.15 conversion uses banker's rounding | 2 |
| 32-bit accumulator wraps | 2 |

## Measured filter response (`python model/golden.py response`)

- low: Σ|h| = 40190 (1.2265), largest quantization error 0.3880 LSB, symmetric, 14 odd taps.
- high: Σ|h| = 42314 (1.2913), largest quantization error 0.3393 LSB, symmetric, 14 odd taps.
- Half-power bands: low 0.0–88.0 Hz (peak +0.69 dB at 0 Hz); high 154.5–245.5 Hz (peak 0.00 dB at 200 Hz).

| f (Hz) | low float | low quantized | high float | high quantized | low − high (quantized) |
|---:|---:|---:|---:|---:|---:|
| 0 | 0.69 | 0.69 | -36.49 | -36.43 | +37.12 |
| 10 | 0.68 | 0.68 | -37.02 | -36.97 | +37.65 |
| 20 | 0.64 | 0.64 | -38.89 | -38.83 | +39.48 |
| 30 | 0.57 | 0.57 | -43.54 | -43.47 | +44.04 |
| 40 | 0.42 | 0.42 | -66.38 | -67.11 | +67.54 |
| 50 | 0.17 | 0.17 | -39.26 | -39.28 | +39.45 |
| 55 | -0.00 | -0.00 | -35.02 | -35.03 | +35.03 |
| 60 | -0.21 | -0.21 | -31.70 | -31.70 | +31.49 |
| 70 | -0.77 | -0.77 | -26.40 | -26.40 | +25.63 |
| 80 | -1.53 | -1.53 | -22.06 | -22.06 | +20.53 |
| 90 | -2.53 | -2.53 | -18.29 | -18.29 | +15.76 |
| 100 | -3.80 | -3.80 | -14.97 | -14.97 | +11.16 |
| 125 | -8.36 | -8.36 | -8.26 | -8.26 | -0.10 |
| 150 | -15.35 | -15.35 | -3.63 | -3.63 | -11.72 |
| 160 | -18.97 | -18.97 | -2.32 | -2.32 | -16.65 |
| 175 | -25.33 | -25.33 | -0.91 | -0.91 | -24.42 |
| 200 | -37.46 | -37.51 | -0.00 | 0.00 | -37.51 |
| 225 | -52.04 | -52.24 | -0.88 | -0.88 | -51.36 |
| 240 | -51.81 | -51.71 | -2.29 | -2.29 | -49.42 |
| 250 | -44.33 | -44.31 | -3.60 | -3.60 | -40.71 |
| 300 | -49.07 | -49.20 | -15.08 | -15.08 | -34.12 |
| 350 | -40.59 | -40.58 | -38.63 | -38.63 | -1.96 |
| 400 | -39.94 | -39.96 | -38.07 | -38.08 | -1.88 |
| 450 | -43.99 | -43.95 | -42.95 | -42.92 | -1.02 |
| 500 | -315.66 | -315.70 | -309.71 | -309.71 | -6.00 |

The 500 Hz entries are the structural zero that every even-length symmetric FIR has at Nyquist;
those values are floating-point noise.

## Expected results for the frozen taps (`python model/golden.py cases`)

These values are the model's expected outputs, which the RTL must later match. They are not
RTL measurements.

| Case | Frame ID | ch0 E_low | ch0 E_high | ch0 | ch1 E_low | ch1 E_high | ch1 | Saturated F (lo/hi) |
|---|---|---:|---:|---|---:|---:|---|---|
| silence | 0x00 | 0 | 0 | TIE | 0 | 0 | TIE | 0/0 |
| tone50_tone200 | 0x11 | 16753092938 | 7175473 | LOW | 38192692 | 15891879097 | HIGH | 0/0 |
| tone200_tone50 | 0x12 | 38192692 | 15891879097 | HIGH | 16753092938 | 7175473 | LOW | 0/0 |
| mix | 0x13 | 13608101179 | 2540346164 | LOW | 2743625568 | 12866459490 | HIGH | 0/0 |
| isolated_ch0 | 0x14 | 16753092938 | 7175473 | LOW | 0 | 0 | TIE | 0/0 |
| isolated_ch1 | 0x15 | 0 | 0 | TIE | 38192692 | 15891879097 | HIGH | 0/0 |
| impulse_full | 0x16 | 222561222 | 207613494 | LOW | 222561222 | 207613494 | LOW | 0/0 |
| impulse_half | 0x17 | 55660082 | 51918204 | LOW | 55660082 | 51918204 | LOW | 0/0 |
| clip | 0x18 | 80247332263 | 8276357961 | LOW | 10429288111 | 78093089362 | HIGH | 45/52 |
| extreme_dc | 0x19 | 128759489322 | 196622745 | LOW | 128767371425 | 196622745 | LOW | 236/0 |
| alternating | 0x1a | 58137696 | 82927353 | HIGH | 257335437 | 56542936408 | HIGH | 0/0 |
| noise | 0x1b | 7053485332 | 10252294420 | HIGH | 9187359348 | 7940616539 | LOW | 0/0 |
| noise_small | 0x1c | 477678 | 641200 | HIGH | 660007 | 581656 | LOW | 0/0 |
| tie_impulse | 0x1d | 4 | 4 | TIE | 4 | 4 | TIE | 0/0 |
| both_low_id_ff | 0xff | 54134960109 | 110725037 | LOW | 3809306876 | 4794868 | LOW | 0/0 |

The tone winners match the requirement: 50 Hz is LOW and 200 Hz is HIGH on either channel, with
exact mirrored energies when the tones are swapped.

## Limitations

- These checks validate the Python reference only. No RTL exists yet, and no simulator is installed on this machine ([docs/environment.md](../../docs/environment.md)).
- Byte-identical regeneration was confirmed for two interpreters on one Windows machine; other platforms were not tested.
- `build/` outputs, including the vectors and the mutation script, are disposable and not committed. The commands above regenerate them.
