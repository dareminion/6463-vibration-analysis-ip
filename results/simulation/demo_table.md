| Case | Input | ch0 expected (E_low / E_high / decision) | ch0 observed | ch1 expected | ch1 observed | word mismatches |
|---|---|---|---|---|---|---:|
| silence | All-zero samples on both channels | 0 / 0 / TIE | 0 / 0 / TIE | 0 / 0 / TIE | 0 / 0 / TIE | 0 |
| tone50_tone200 | ch0 50 Hz, ch1 200 Hz, amplitude 0.5 | 16753092938 / 7175473 / LOW | 16753092938 / 7175473 / LOW | 38192692 / 15891879097 / HIGH | 38192692 / 15891879097 / HIGH | 0 |
| tone200_tone50 | Swapped: ch0 200 Hz, ch1 50 Hz, amplitude 0.5 | 38192692 / 15891879097 / HIGH | 38192692 / 15891879097 / HIGH | 16753092938 / 7175473 / LOW | 16753092938 / 7175473 / LOW | 0 |
| mix | ch0 0.45*50 Hz + 0.20*200 Hz; ch1 0.20*50 Hz + 0.45*200 Hz | 13608101179 / 2540346164 / LOW | 13608101179 / 2540346164 / LOW | 2743625568 / 12866459490 / HIGH | 2743625568 / 12866459490 / HIGH | 0 |
| isolated_ch0 | ch0 50 Hz amplitude 0.5, ch1 silent | 16753092938 / 7175473 / LOW | 16753092938 / 7175473 / LOW | 0 / 0 / TIE | 0 / 0 / TIE | 0 |
| isolated_ch1 | ch0 silent, ch1 200 Hz amplitude 0.5 | 0 / 0 / TIE | 0 / 0 / TIE | 38192692 / 15891879097 / HIGH | 38192692 / 15891879097 / HIGH | 0 |
| impulse_full | ch0 +32767 impulse at n=0, ch1 -32768 impulse at n=5 | 222561222 / 207613494 / LOW | 222561222 / 207613494 / LOW | 222561222 / 207613494 / LOW | 222561222 / 207613494 / LOW | 0 |
| impulse_half | ch0 +16384, ch1 -16384 impulses at n=0 (exact half steps on odd taps) | 55660082 / 51918204 / LOW | 55660082 / 51918204 / LOW | 55660082 / 51918204 / LOW | 55660082 / 51918204 / LOW | 0 |
| clip | Full-scale tap-sign patterns: ch0 drives low taps, ch1 drives high taps | 80247332263 / 8276357961 / LOW | 80247332263 / 8276357961 / LOW | 10429288111 / 78093089362 / HIGH | 10429288111 / 78093089362 / HIGH | 0 |
| extreme_dc | ch0 constant +32767, ch1 constant -32768 | 128759489322 / 196622745 / LOW | 128759489322 / 196622745 / LOW | 128767371425 / 196622745 / LOW | 128767371425 / 196622745 / LOW | 0 |
| alternating | ch0 +32767/-32768 every sample (500 Hz), ch1 period 4 (250 Hz) | 58137696 / 82927353 / HIGH | 58137696 / 82927353 / HIGH | 257335437 / 56542936408 / HIGH | 257335437 / 56542936408 / HIGH | 0 |
| noise | Uniform full-scale noise, xorshift32 seed 0x00006463, interleaved | 7053485332 / 10252294420 / HIGH | 7053485332 / 10252294420 / HIGH | 9187359348 / 7940616539 / LOW | 9187359348 / 7940616539 / LOW | 0 |
| noise_small | Uniform 9-bit noise (+-256), xorshift32 seed 0x08457341 | 477678 / 641200 / HIGH | 477678 / 641200 / HIGH | 660007 / 581656 / LOW | 660007 / 581656 / LOW | 0 |
| tie_impulse | Impulses +3 (ch0) and -3 (ch1): equal nonzero band energies | 4 / 4 / TIE | 4 / 4 / TIE | 4 / 4 / TIE | 4 / 4 / TIE | 0 |
| both_low_id_ff | Frame ID 0xFF; ch0 50 Hz 0.9 phase pi/3, ch1 60 Hz 0.25 | 54134960109 / 110725037 / LOW | 54134960109 / 110725037 / LOW | 3809306876 / 4794868 / LOW | 3809306876 / 4794868 / LOW | 0 |

Total word mismatches in the continuous pass: 0 (frames observed: 15 of 15)
