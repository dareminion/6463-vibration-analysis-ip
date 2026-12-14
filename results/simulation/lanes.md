# LANES comparison: simulation (prompt 10, optional)

**Status: INCOMPLETE, NOT RUN.** No simulator exists on the development machine
([docs/environment.md](../../docs/environment.md)). No variant has correctness or cycle data,
so none may be ranked.

| LANES | Regression | Override confirmed | Latency (cycles) | Frame spacing P (cycles) | Throughput at an assumed 100 MHz |
|---:|---|---|---|---|---|
| 1 | not run | — | — | — | — |
| 4 | not run | — | — | — | — |
| 16 | not run | — | — | — | — |

To fill this table, run `bash scripts/compare.sh --seed 6463` (or add `--skip-synth`) and copy
the `SUMMARY`/`ACTIVITY` excerpts for each lane count from `build/compare/lanes_summary.md`.
Keep the seed, FIFO depth and simulator identical across the three runs.
