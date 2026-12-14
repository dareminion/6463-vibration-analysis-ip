# Four-lane implementation

[Vivado 2026.1 summary](baseline_summary.txt) · [comparison rerun](L4_summary.txt) · [Tcl flow](../../scripts/synthesize.tcl)

`vibration_top` ran out of context on `xc7z020clg400-1` at 10 ns with FIFO_DEPTH=4.

| Stage | LUT | FF | DSP | BRAM | WNS ns | WHS ns | Setup Fmax estimate |
|---|---:|---:|---:|---:|---:|---:|---:|
| Synthesis | 1,747 | 1,742 | 10 | 0 | +2.405 | −0.432 | 131.7 MHz |
| Routed | 1,712 | 1,742 | 10 | 0 | +1.402 | −0.441 | 116.3 MHz |

[Utilization](utilization.rpt) shows 3.22% of LUTs, 1.64% of registers and 4.55% of DSPs. The [hierarchy](utilization_hier.rpt) assigns four DSPs to each FIR and one to each energy accumulator.

[Timing](timing.rpt) reports zero setup failures (TNS 0 ns), 48 failing hold endpoints (THS −18.084 ns), zero unclocked register/latch pins and zero ports missing input or output delays. **Hold remains unresolved.** The [worst hold path](hold_boundary_path.txt) runs from external `s_axis_tdata[16]` to `u_input/frame_id_q_reg[0]/D` with 0 ns input delay, 0.924 ns data delay and 0.973 ns clock skew. Integration must recheck hold with actual upstream timing and clock routing. The boundary path alone cannot establish the cause of every violation.

[Measured spacing](../simulation/system_summary.txt) of 1,551 cycles implies 16,505,480.3 samples/s at an assumed 100 MHz. Neither this projection nor the [setup estimate](lanes.md) demonstrates board performance. Full Vivado warning logs are outside the retained evidence.
