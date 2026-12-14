# System verification

**PASS** · [baseline summary](system_summary.txt) · [expected and observed demo](demo_table.md) · [testbench](../../tb/tb_system.sv)

At LANES=4 and FIFO_DEPTH=4, seed 6463, all 15 continuous frames matched with zero word mismatches. The 50 Hz / 200 Hz case returned LOW / HIGH and swapping tones reversed the decisions. Silence and equal nonzero energies returned TIE.

Across [all phases](../../docs/verification.md), the monitor counted 40/40 responses (400 words), including recovery after malformed requests and reset. The continuous pass measured 1,551 cycles for both latency and spacing, equivalent to 15.510 µs at an assumed 100 MHz. See [activity by configuration](lanes.md) and [timing limitations](../synthesis/baseline.md).
