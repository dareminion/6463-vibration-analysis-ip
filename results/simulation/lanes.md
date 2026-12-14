# System simulation by lane count

Each linked xsim run passed with 40/40 responses and 400 words (seed 6463, FIFO_DEPTH=4). The counters below cover only the continuous 15-frame phase.

| LANES | Latency = spacing (cycles) | Activity cycles | Low busy | High busy | Both busy | Samples loaded while busy |
|---|---:|---:|---:|---:|---:|---:|
| [1](L1_summary.txt) | 4,623 | 69,346 | 65,280 | 65,280 | 65,280 | 3,810 |
| [4](L4_summary.txt) | 1,551 | 23,266 | 19,200 | 19,200 | 19,200 | 3,810 |
| [16](L16_summary.txt) | 783 | 11,746 | 7,680 | 7,680 | 7,680 | 3,795 |

[The monitor](../../tb/tb_system.sv#L187-L190) counts busy when FIR input ready is low. Equal low, high and joint counts show concurrent occupancy. Loading counts accepted non-header words while either FIR is busy. Each run logged 3,840 decoder transfers, 3,840 inputs per FIR and per accumulator, 60 energy tokens and 150 response words. See [projected rates and timing limits](../synthesis/lanes.md).
