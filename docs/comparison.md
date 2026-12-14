# FIR parallelism comparison (prompt 10)

Script: [`scripts/compare.sh`](../scripts/compare.sh) · Evidence:
[`results/simulation/lanes.md`](../results/simulation/lanes.md),
[`results/synthesis/lanes.md`](../results/synthesis/lanes.md)

> All three system runs passed. Vivado 2026.1 synthesized, placed and routed each configuration.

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
bash scripts/compare.sh --sim xsim --seed 6463                 # simulation and synthesis
bash scripts/compare.sh --skip-synth                # simulation only (no Vivado)
```

## Measured tradeoff

The [FIR schedule](fir_engine.md) uses 16 / LANES product groups plus two cycles per accepted sample in steady state. The [measured periods](../results/simulation/lanes.md) fit 256 such intervals plus 15 cycles for framing, fill, drain and serialization. The fixed overhead limits gains as more multipliers operate in parallel.

Moving from one to four lanes cuts spacing from 4,623 to 1,551 cycles (2.98× throughput) for six more DSPs. Moving from four to sixteen cuts spacing to 783 cycles (1.98× nominal gain) for 24 more DSPs. Sixteen lanes miss setup after routing despite positive synthesis WNS (+0.294 ns).

Four lanes meet setup at 100 MHz and project 16.51 million samples/s against 2,000 required. One lane also has ample capacity and uses the fewest resources. Four lanes retain more processing headroom without the sixteen-lane setup miss. See [all routed metrics](../results/synthesis/lanes.md). Negative hold slack prevents claiming timing closure for any variant.
