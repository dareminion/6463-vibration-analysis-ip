# FPGA synthesis flow (prompt 09)

Script: [`scripts/synthesize.tcl`](../scripts/synthesize.tcl) · Evidence: [`results/synthesis/baseline.md`](../results/synthesis/baseline.md)

> **Status: written, not yet run.** Vivado is not installed on the development machine
> ([environment](environment.md)). No synthesis, timing or utilization number exists yet, and
> `results/synthesis/timing.rpt` / `utilization.rpt` will only be created by a real run with
> `-publish 1`.

## Target and constraints

| Item | Choice | Reason |
|---|---|---|
| Tool | AMD Vivado (batch, non-project) | the course toolchain ([course note](https://sdrangan.github.io/hwdesign/docs/support/amd/fpga_part.html)) |
| Part | `xc7z020clg400-1` (PYNQ-Z2) | one of the two class boards; selectable with `-part` (for example `xczu48dr-ffvg1517-2-e` for the RFSoC 4x2) |
| Clock | `create_clock -period 10.0` on `clk` (100 MHz) | proposal from [environment.md](environment.md); selectable with `-period` |
| I/O | `set_input_delay 0` / `set_output_delay 0` against `clk` on all other ports | every path is constrained, so `check_timing` should report no unconstrained endpoints |
| Mode | `synth_design -mode out_of_context` | the accelerator is an IP block; no I/O buffers are inserted, so utilization is the IP alone |
| Generics | `-generic LANES=<n> -generic FIFO_DEPTH=<n>` | baseline LANES = 4, FIFO_DEPTH = 4; prompt 10 reuses the flow with LANES 1 and 16 |
| Taps | `model/low.mem` and `model/high.mem` copied into the build directory, which is the working directory for `$readmemh`; also passed to `read_mem` when that command is available | the FIR ROMs read `"low.mem"`/`"high.mem"` by bare name, the same build staging the simulation flow uses |

## Invocation

```bash
mkdir -p build/synth/L4
vivado -mode batch -nojournal -log build/synth/L4/vivado.log -source scripts/synthesize.tcl \
       -tclargs -lanes 4 -period 10.0 -build build/synth/L4 -impl 1 -publish 1
```

On Windows, run the same command from the Vivado Tcl shell or a terminal with Vivado on
`PATH`. For prompt 10, use one build directory per lane count and leave `-publish 0` so the
baseline reports in `results/synthesis/` are not overwritten:

```bash
for L in 1 4 16; do
  mkdir -p build/compare/synth_L$L
  vivado -mode batch -nojournal -log build/compare/synth_L$L/vivado.log -source scripts/synthesize.tcl \
         -tclargs -lanes $L -build build/compare/synth_L$L -impl 1
done
```

## Outputs (in the build directory)

| File | Content |
|---|---|
| `summary.txt` | Vivado version, part, period, LANES, resolved module name of every instance, DSP48/RAMB cell counts, WNS/WHS, LUT/FF/DSP/BRAM, Fmax estimate (synthesis, and routed when `-impl 1`) |
| `timing_synth.rpt`, `timing_routed.rpt` | `report_timing_summary` (setup and hold, 10 worst paths, unconstrained paths, verbose check_timing) |
| `utilization_synth.rpt`, `utilization_routed.rpt`, `utilization_hier_*.rpt` | flat and per-instance utilization |
| `check_timing_*.rpt`, `clocks.rpt`, `drc_synth.rpt` | constraint coverage and design-rule checks |
| `vivado.log` | full log (raw; not committed) |

With `-publish 1`, the final-stage timing and utilization reports (routed if `-impl 1`) are
copied to `results/synthesis/timing.rpt` and `utilization.rpt`.

## Checks to perform on a real run

| Check | Where to look | Expected |
|---|---|---|
| Top and parameter resolution | `vivado.log`: `synthesizing module 'fir_engine' … Parameter LANES bound to: 4`; `summary.txt` instance lines | LANES and BAND as requested; every instance found |
| Initialized taps | `vivado.log` must have no `could not open $readmem data file`; DSP/LUT counts nonzero | taps loaded from the staged `.mem` files |
| Clock coverage and unconstrained paths | `check_timing_*.rpt`, and the "unconstrained" section of the timing report | no `no_clock`, `unconstrained_internal_endpoints`, `no_input_delay` or `no_output_delay` |
| Missing modules / black boxes | `vivado.log` (`module … not found`, black-box warnings) | none |
| Optimized-away logic | `utilization_hier_*.rpt`; `summary.txt` instance lines | every FIR, accumulator, FIFO, decoder and formatter instance uses logic |
| Critical warnings | `grep "CRITICAL WARNING" vivado.log` | none, or each explained in `results/synthesis/baseline.md` |
| Timing | WNS/WHS in `summary.txt` against `timing_*.rpt` | WNS ≥ 0 at 10 ns. A negative WNS must be reported as a missed goal, with the achievable Fmax = 1000 / (period − WNS) |

Post-synthesis timing is an estimate. Only the routed numbers (`-impl 1`) count as
implementation timing, and the two must be labeled separately in the results.

## Interpreting throughput

Throughput combines a measured cycle count with a frequency:

`throughput = 256 · f / P`

- P is the frame spacing measured by `tb_system` ([verification.md](verification.md)).
- f is the routed Fmax, or the 100 MHz constraint if timing closes.

The requirement is 2,000 samples/s. Any f above roughly P × 7.8 Hz meets it, so the margin is
expected to be very large; the actual numbers must come from the two real runs. Area is read
from LUT, FF, DSP and BRAM. Each FIR is expected to use `LANES` 16×16 multipliers, which may map
to DSP48E1 slices or, for constant coefficients at LANES = 16, to LUT logic. Each energy
accumulator adds one 16×16 squarer. Small register-based FIFOs and delay lines should need no
BRAM. These are structural expectations to confirm against the reports, not results.
