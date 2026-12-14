# FIR parallelism comparison (prompt 10, optional)

Script: [`scripts/compare.sh`](../scripts/compare.sh) · Evidence:
[`results/simulation/lanes.md`](../results/simulation/lanes.md),
[`results/synthesis/lanes.md`](../results/synthesis/lanes.md)

> **Status: incomplete, not run.** The comparison depends on the system regression (prompt 08)
> and the Vivado flow (prompt 09). Neither has been run, because no simulator or Vivado exists
> on the development machine ([environment](environment.md)). Nothing below is a measurement,
> and no variant may be ranked until all three runs pass.

## Method

The RTL is unchanged: only the `LANES` generic of `vibration_top` changes, and it is forwarded
to both FIR engines. For each of LANES = 1, 4 and 16, `scripts/compare.sh`:

1. Runs `scripts/simulate.sh --bench system --lanes L --seed S --build build/compare/sim_L<L>`. This is the full prompt-08 regression, including stalls and the uninterrupted multi-frame timing pass, so correctness is repeated for each setting.
2. Runs `scripts/synthesize.tcl -lanes L -build build/compare/synth_L<L> -impl 1` with the same part, clock period and FIFO depth. `-publish 0` keeps the baseline reports in `results/synthesis/` untouched.
3. Confirms the override actually took effect: the bench prints `tb_system: LANES=L` and `summary.txt` prints `LANES: L` along with the resolved instance names. A run whose override cannot be confirmed, or that fails, is marked EXCLUDED.
4. Collects the `SUMMARY`/`ACTIVITY` lines and the synthesis `summary.txt` into `build/compare/lanes_summary.md`.

Fixed across all three runs: tool and version, part (`xc7z020clg400-1`), constraints (10 ns,
0 ns I/O delays), FIFO_DEPTH 4, the vectors (regenerated deterministically from `model/golden.py`)
and the seed (default 6463).

```bash
bash scripts/compare.sh --seed 6463                 # simulation and synthesis
bash scripts/compare.sh --skip-synth                # simulation only (no Vivado)
```

## What the design predicts (to be confirmed or refuted by the runs)

These are design values derived from the RTL schedule ([fir_engine.md](fir_engine.md)), not
measurements:

| LANES | Product groups G | Cycles per sample per engine (G + 2) | Expected frame spacing | 16×16 multipliers per engine |
|---:|---:|---:|---|---:|
| 1 | 16 | 18 | ≈ 256 · 18 + overhead | 1 |
| 4 | 4 | 6 | ≈ 256 · 6 + overhead | 4 |
| 16 | 1 | 3 | ≈ 256 · 3 + overhead | 16 |

Expected tradeoffs to examine in the reports:

- **Throughput versus multipliers.** Going from 1 to 4 lanes should cut cycles per sample by 3× for 4× the multipliers. Going from 4 to 16 should cut them only 2×, because the fixed accept, accumulate and output-load overhead of 2 cycles becomes dominant. Every variant is expected to exceed the 2,000 samples/s requirement by orders of magnitude, so the baseline choice is about area and timing margin, not meeting the rate.
- **Coefficient access.** At LANES = 16 every multiplier has a constant coefficient, so Vivado may map multipliers to LUTs instead of DSP48E1s and the tap-ROM multiplexers disappear. At LANES = 1 and 4, the tap and history multiplexers (16:1 and 4:1 per lane) add LUTs.
- **Timing.** The registered products bound the multiply path. At LANES = 16 the log₂(16) = 4-level adder tree plus the 40-bit accumulate is the deepest path and the most likely to limit Fmax.

## Status

Missing for **all three** variants: correctness results, cycle measurements, timing and
utilization. The comparison is incomplete, and no conclusion is drawn until
`results/simulation/lanes.md` and `results/synthesis/lanes.md` hold real excerpts.
