# Routed architecture comparison

| LANES | Latency / spacing (cycles) | µs at 100 MHz | Samples/s at 100 MHz | LUT | FF | DSP | BRAM | WNS ns | WHS ns | Setup Fmax est. MHz |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 4,623 | 46.230 | 5,537,529.7 | 1,320 | 1,697 | 4 | 0 | +1.330 | −0.441 | 115.3 |
| **4** | **1,551** | **15.510** | **16,505,480.3** | 1,712 | 1,742 | 10 | 0 | +1.402 | −0.441 | 116.3 |
| 16 | 783 | 7.830 | 32,694,763.7 | 2,424 | 2,583 | 34 | 0 | −0.256 | −0.432 | 97.5 |

Each row combines 15 continuous xsim frames (seed 6463, FIFO_DEPTH=4) with Vivado 2026.1 post-route results for `xc7z020clg400-1` at 10 ns. Inclusive latency and header spacing P were identical. Time and aggregate rate (256 × 100 MHz / P) are projections from simulation. Setup-only Fmax is 1000 / (10 − WNS in ns).

**No configuration achieved full timing closure.** All have negative hold slack. LANES=16 also misses setup at 100 MHz, so its 32.69 million samples/s is a nominal projection only.

**Why LANES=4?** It delivers 4,623 / 1,551 ≈ 2.98× the nominal throughput of one lane while meeting the 100 MHz setup constraint. It uses 10 DSPs versus 34 for sixteen lanes. Its projected capacity exceeds the 2,000 samples/s target by about 8,253×.

See the [combined run](lanes_summary.md), individual Vivado summaries for [1](L1_summary.txt), [4](L4_summary.txt) and [16](L16_summary.txt) lanes, [simulation counters](../simulation/lanes.md) and [baseline hold analysis](baseline.md).
