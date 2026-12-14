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

## Optional physical optimization

This separate four-lane experiment kept the original 10 ns clock and zero I/O delays. The [Vivado flow](../../scripts/synthesize.tcl) ran `phys_opt_design -directive ExploreWithAggressiveHoldFix` after placement and before routing. The [architecture comparison](lanes.md) retains the original run.

| Routed run | WNS ns | WHS ns | Setup Fmax estimate | LUT | FF | DSP |
|---|---:|---:|---:|---:|---:|---:|
| [Original](baseline_summary.txt) | +1.402 | −0.441 | 116.3 MHz | 1,712 | 1,742 | 10 |
| [Optimized](holdfix_summary.txt) | +1.648 | −0.441 | 119.7 MHz | 1,718 | 1,742 | 10 |

Setup slack improved by 0.246 ns at a cost of six LUTs. The [optimized timing report](timing_holdfix.rpt) shows zero setup failures and 42 failing hold endpoints. The [checkpoint analysis](../../scripts/check_hold.tcl) identifies the worst hold slack in each path group.

| Path group | Worst hold slack | Reported path |
|---|---:|---|
| [Internal register-to-register](hold_internal.rpt) | +0.088 ns | Low FIFO write pointer to memory write address |
| [Input boundary](hold_input.rpt) | −0.441 ns | `s_axis_tdata[16]` to `u_input/frame_id_q_reg[0]/D` |
| [Output boundary](hold_output.rpt) | +0.830 ns | `rst_n` to `s_axis_tready` |

The analyzed internal register-to-register paths meet setup and hold at 100 MHz. The external input path still determines global WHS under the zero-delay out-of-context model. Full IP and board timing closure remain unproven. See the [reproduction commands](../../docs/verification.md#four-lane-timing-experiment).
