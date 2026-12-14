# System verification evidence (prompt 08)

**Status: NOT RUN.** `tb/tb_system.sv` and `scripts/simulate.sh` were written on a machine
without a SystemVerilog simulator ([docs/environment.md](../../docs/environment.md)). No RTL
has been compiled or simulated, so there are **no measured counts, cycles or mismatch totals
yet**.

## What to run

```bash
bash scripts/simulate.sh --bench all --lanes 4 --seed 6463
```

Copy the following into this file:

- `build/sim/L4_s6463/tools.txt`: simulator and version.
- `build/sim/L4_s6463/summary.txt`: PASS/FAIL per bench.
- From `build/sim/L4_s6463/system/sim.log`: the `TIMING`, `ACTIVITY` and `SUMMARY` lines.
- `build/sim/L4_s6463/system/demo_table.md`, which replaces the table below.

## Demo table (expected values from the model; observed values pending)

The expected values come from `python model/golden.py cases` (see
[results/simulation/golden.md](golden.md)). The observed columns will be filled from
`demo_table.md` after a real run.

| Case | Input | ch0 expected E_low / E_high / decision | ch1 expected E_low / E_high / decision | Observed | Word mismatches |
|---|---|---|---|---|---|
| silence | all-zero samples | 0 / 0 / TIE | 0 / 0 / TIE | not run | — |
| tone50_tone200 | ch0 50 Hz, ch1 200 Hz, amplitude 0.5 | 16753092938 / 7175473 / LOW | 38192692 / 15891879097 / HIGH | not run | — |
| tone200_tone50 | swapped tones | 38192692 / 15891879097 / HIGH | 16753092938 / 7175473 / LOW | not run | — |
| mix | 0.45·50 Hz + 0.20·200 Hz; 0.20·50 Hz + 0.45·200 Hz | 13608101179 / 2540346164 / LOW | 2743625568 / 12866459490 / HIGH | not run | — |
| isolated_ch0 | ch0 50 Hz, ch1 silent | 16753092938 / 7175473 / LOW | 0 / 0 / TIE | not run | — |
| isolated_ch1 | ch0 silent, ch1 200 Hz | 0 / 0 / TIE | 38192692 / 15891879097 / HIGH | not run | — |
| impulse_full | +32767 at n=0; −32768 at n=5 | 222561222 / 207613494 / LOW | 222561222 / 207613494 / LOW | not run | — |
| impulse_half | ±16384 at n=0 | 55660082 / 51918204 / LOW | 55660082 / 51918204 / LOW | not run | — |
| clip | full-scale tap-sign patterns | 80247332263 / 8276357961 / LOW | 10429288111 / 78093089362 / HIGH | not run | — |
| extreme_dc | constant +32767 / −32768 | 128759489322 / 196622745 / LOW | 128767371425 / 196622745 / LOW | not run | — |
| alternating | 500 Hz / 250 Hz full-scale squares | 58137696 / 82927353 / HIGH | 257335437 / 56542936408 / HIGH | not run | — |
| noise | full-scale noise, seed 0x00006463 | 7053485332 / 10252294420 / HIGH | 9187359348 / 7940616539 / LOW | not run | — |
| noise_small | 9-bit noise, seed 0x08457341 | 477678 / 641200 / HIGH | 660007 / 581656 / LOW | not run | — |
| tie_impulse | ±3 impulses | 4 / 4 / TIE | 4 / 4 / TIE | not run | — |
| both_low_id_ff | frame ID 0xFF; 50 Hz 0.9, 60 Hz 0.25 | 54134960109 / 110725037 / LOW | 3809306876 / 4794868 / LOW | not run | — |

## Timing and activity (pending)

| Quantity (LANES = 4, FIFO_DEPTH = 4) | Measured |
|---|---|
| Latency, header to final response (cycles, min/max) | not run |
| Frame spacing P (cycles, min/avg/max) | not run |
| Throughput at an assumed 100 MHz (256·f/P) | not run |
| FIR busy cycles (low/high/both) | not run |
| Samples loaded while a FIR is busy | not run |
| Transfer counts (decoder / FIR in / accumulator in / E tokens / words) | not run (expected 256/256/256/4/10 per frame) |
| Seeds used | 6463 (default) |

## Limitations

- Until the run above is recorded, the system is unverified and the throughput target cannot be claimed.
- The 100 MHz used for throughput conversion is an assumption. Prompt 09 must report the synthesized timing before any frequency is claimed.
