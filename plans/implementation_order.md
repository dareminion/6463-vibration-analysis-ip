# Implementation order and acceptance gates

Use [requirements](requirements.md) and [interfaces](interfaces.md) throughout. Numbers refer to [prompts](../README.md#implementation-prompts). An empty placeholder never satisfies a prerequisite.

| Stage | Requires | Responsibility and exit check |
|---|---|---|
| 00 | Plans | Inventory tools, identify reproducible paths and record gaps |
| 01 | 00 | Reference math, taps and vectors reproduce and pass integer and tone checks |
| 02 | 01 | Both FIR configurations match model samples and tags under stalls |
| 03 | 00 | Energy tests match exact sums and counts for both channels |
| 04 | 00 | FIFO preserves ordered data across occupancy boundaries |
| 05 | 00 | Decoder duplicates exactly once and rejects malformed streams |
| 06 | 00 | Formatter pairs tags and returns ten correct words |
| 07 | 02–06 | Connect verified blocks and pass smoke frames |
| 08 | 07, 01 | Automated system regression matches all words and counts, records cycles |
| 09 | 08 | Baseline FPGA reports and timing interpretation available |
| 10 optional | 09 | Compare verified lane variants with matched measurements |
| 11 | 08, 09 and any available 10 evidence | Audit claims, links, automation and grading coverage |

After 00, stages 01 and 03–06 are independent. Start 02 when 01 is ready. Use isolated channel stimulus in 02 and 03 as the first arithmetic milestone. The minimum integrated design is the four-lane two-band path through 07. Complete 08–09 and 11 for evaluation and submission. Missing tools block only dependent checks. Record gaps even if preparing partial final documentation.
