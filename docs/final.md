# Final grading audit

Reviewed December 14, 2026 against the [course rubric](https://sdrangan.github.io/hwdesign/docs/projects/final.html) and [requirements](../plans/requirements.md). Start at the [README](../README.md). The tracked evidence supports functional grading and an implementation comparison. Timing closure remains open.

| Category | Evidence and assessment |
|---|---|
| IP interface definition (4) | [Equations and packets](../plans/interfaces.md), [integer model](../model/golden.py), [top ports](../rtl/vibration_top.sv). The contract defines reset, stalls, channel order, TLAST and malformed requests. |
| IP design (6) | [Connections](integration.md), [parallel products and reduction](../rtl/fir_engine.sv#L93-L112), [activity](../results/simulation/lanes.md). Both FIRs were busy together for 19,200 baseline cycles. Loading overlapped computation within frames. The [final handshake](../rtl/axis_output.sv#L53) gates the next frame. |
| Verification and evaluation (7) | [26 Python tests](../results/simulation/python_tests.txt), [nine RTL passes](../results/simulation/regression_summary.txt), [reset, stall and error coverage](verification.md), [15-frame demo](../results/simulation/demo_table.md), [40/40 responses](../results/simulation/system_summary.txt), [routed comparison](../results/synthesis/lanes.md). |
| Organization and documentation (3) | [Environment](environment.md), [simulation](../scripts/simulate.sh), [Vivado flow](../scripts/synthesize.tcl) and [comparison](../scripts/compare.sh). Git tracks the original comparison summaries and reports. No generated projects, raw logs, journals, caches or large temporary files appeared in the tracked inventory. |

## Limits of the evidence

- The [baseline report](../results/synthesis/baseline.md) shows positive setup slack and a boundary hold violation. Every variant fails hold and LANES=16 fails setup. Rates use simulated spacing at an assumed clock. No board measurement is claimed.
- In the [additional four-lane experiment](../results/synthesis/baseline.md#optional-physical-optimization), the [setup report](../results/synthesis/timing_holdfix.rpt) and [internal hold report](../results/synthesis/hold_internal.rpt) show that analyzed register-to-register paths meet setup and hold at 100 MHz. Physical optimization improved setup, but the [external input](../results/synthesis/hold_input.rpt) still sets global WHS at −0.441 ns under zero-delay out-of-context constraints. Full IP and board-level timing closure remain unproven. See [reproduction](verification.md#four-lane-timing-experiment).
- The [quantized low filter](golden.md#design-decision-and-known-limitation) passes DC. The simulated PS drives fixed frames without DMA or board integration.
- The regression summary preserves pass decisions. Detailed per-block logs and full Vivado warning logs remain outside the submission. Detailed timing and utilization reports cover the baseline, with summaries for the other configurations.

## Submission

Review and commit the documentation changes, then push the intended revision. Confirm that the public GitHub URL opens without authentication and that the README diagrams and linked reports render. Submit the public repository URL to the course grader, retain the preset model and allow at least 100 seconds. Public access and the submitted revision have not been verified here.
