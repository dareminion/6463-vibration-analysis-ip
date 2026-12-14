# Baseline synthesis evidence (prompt 09)

**Status: NOT RUN.** Vivado (or any other synthesis tool) is not installed on the development
machine ([docs/environment.md](../../docs/environment.md)). `scripts/synthesize.tcl` was
written but has never been executed. No timing, utilization or warning data exists, so
`timing.rpt` and `utilization.rpt` are intentionally absent from this directory. The flow
creates them with `-publish 1`.

Prerequisite gap: prompt 08's system regression is also NOT RUN
([results/simulation/system.md](../simulation/system.md)). The design should be simulated
before these numbers are interpreted.

## Configuration to run

| Item | Value |
|---|---|
| Tool / version | Vivado, version to be recorded from `summary.txt` |
| Part | `xc7z020clg400-1` (PYNQ-Z2) |
| Constraint | 10.0 ns clock on `clk`; 0 ns input/output delays on all other ports |
| Generics | LANES = 4, FIFO_DEPTH = 4 |
| Mode | out-of-context synthesis, then `opt_design` / `place_design` / `route_design` (`-impl 1`) |
| Command | `mkdir -p build/synth/L4 && vivado -mode batch -nojournal -log build/synth/L4/vivado.log -source scripts/synthesize.tcl -tclargs -lanes 4 -build build/synth/L4 -impl 1 -publish 1` |

## Results (pending a real run)

| Quantity | Post-synthesis estimate | Post-route |
|---|---|---|
| WNS / TNS (setup) | not run | not run |
| WHS (hold) | not run | not run |
| Fmax = 1000 / (10 − WNS) | not run | not run |
| Slice LUTs | not run | not run |
| Slice registers (FF) | not run | not run |
| DSP48E1 | not run | not run |
| Block RAM tiles | not run | not run |
| Critical warnings | not run | not run |
| Unconstrained paths (`check_timing`) | not run | not run |

## Throughput interpretation (pending)

The interpretation will combine P (frame spacing in cycles, from `results/simulation/system.md`)
with the routed Fmax, or with 100 MHz if timing closes: throughput = 256 · f / P against the
2,000 samples/s target. Neither input has been measured yet, so no throughput is claimed.

## Limitations

- Every number above is missing until Vivado is run.
- Out-of-context results exclude the PS, the AXI DMA and the I/O buffers of a full block design.
