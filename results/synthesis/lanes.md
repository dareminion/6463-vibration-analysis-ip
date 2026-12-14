# LANES comparison: synthesis (prompt 10, optional)

**Status: INCOMPLETE, NOT RUN.** Vivado is not installed on the development machine
([docs/environment.md](../../docs/environment.md)). No timing or resource data exists for any
lane count.

| LANES | Run status | WNS post-route (ns) | Fmax (MHz) | LUT | FF | DSP | BRAM | Critical warnings |
|---:|---|---|---|---|---|---|---|---|
| 1 | not run | — | — | — | — | — | — | — |
| 4 | not run | — | — | — | — | — | — | — |
| 16 | not run | — | — | — | — | — | — | — |

Fixed settings for the runs: part `xc7z020clg400-1`, 10 ns clock, 0 ns I/O delays, FIFO_DEPTH 4,
out-of-context synthesis with place and route (`scripts/compare.sh`). Copy each
`build/compare/synth_L<n>/summary.txt` here after a real run.
