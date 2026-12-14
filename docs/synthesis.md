# FPGA synthesis flow (prompt 09)

Script: [`scripts/synthesize.tcl`](../scripts/synthesize.tcl) · Evidence: [`results/synthesis/baseline.md`](../results/synthesis/baseline.md)

> [Vivado 2026.1 baseline](../results/synthesis/baseline.md) completed through routing. Setup passed and hold failed.

## Target and constraints

| Item | Choice | Reason |
|---|---|---|
| Tool | AMD Vivado (batch, non-project) | the course toolchain ([course note](https://sdrangan.github.io/hwdesign/docs/support/amd/fpga_part.html)) |
| Part | `xc7z020clg400-1` (PYNQ-Z2) | one of the two class boards; selectable with `-part` (for example `xczu48dr-ffvg1517-2-e` for the RFSoC 4x2) |
| Clock | `create_clock -period 10.0` on `clk` (100 MHz) | recorded in [environment.md](environment.md); selectable with `-period` |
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

## Interpretation

The [routed comparison](../results/synthesis/lanes.md) uses 256 × 100 MHz / P with P measured by [tb_system](verification.md). Setup-only Fmax estimates use 1000 / (10 − WNS) MHz with slack in ns. These estimates exclude hold. All three implementations report negative WHS. LANES=16 also fails setup at 100 MHz.

The [baseline timing report](../results/synthesis/timing.rpt) includes clock and delay coverage. The [worst hold path](../results/synthesis/hold_boundary_path.txt) starts at an external input modeled with zero delay. Actual boundary timing depends on integration.
