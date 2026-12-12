# Interface contract

The [initial plan](initial_plan.md) fixes the stream widths, ordering, computations and functional split. Names, bit positions, exact rounding, flow control details and error policy below are implementation decisions.

## Port notation

Every module takes scalar inputs `clk` and `rst_n`. Rising edge, synchronous active-low reset, reset wins over transfers. Clear pending transactions, errors, counters, histories and sums. Deassert output valids during reset and restart at a header. All ports are unsigned packed logic unless a signed field is specified. No other ports.

Each row below expands prefixes literally. A sink P:T has input P_valid, output P_ready (one bit each), input P_data[W-1:0] for type T of width W. A source reverses those directions. Exception AX uses P_tvalid, P_tready, P_tdata[31:0] and P_tlast (one bit in the data direction). No optional sidebands.

| Module | Parameters | Sinks | Sources | Extra ports |
|---|---|---|---|---|
| vibration_top | LANES, FIFO_DEPTH | s_axis:AX | m_axis:AX | output protocol_error |
| axis_input | none | s_axis:AX | lo:S, hi:S | input frame_done, output protocol_error |
| stream_fifo | WIDTH, DEPTH | in:WIDTH | out:WIDTH | none |
| fir_engine | BAND, LANES | in:S | out:F | none |
| energy_accumulator | BAND | in:F | out:E | none |
| axis_output | none | lo:E, hi:E | m_axis:AX | output frame_done |

Extra ports are scalar. Integer parameters default to LANES=4 (allowed 1,4,16), FIFO_DEPTH=4, DEPTH=4 (both depths ≥2), WIDTH=27 (positive), BAND=0 (low, 1 high). No shared package. Fixed token layouts, MSB first:

| Type | Width | Fields |
|---|---:|---|
| S | 27 | [26:19] frame_id, [18] channel_id, [17] start_of_frame, [16] window_end, [15:0] signed sample |
| F | 26 | [25:18] frame_id, [17] channel_id, [16] window_end, [15:0] signed filtered sample |
| E | 58 | [57:50] frame_id, [49] channel_id, [48] band_id, [47:0] energy |

## Wire packets

All reserved bits must be zero. Word numbers count transfers starting at zero.

- Request word 0 has [31:24] opcode 1, [23:16] arbitrary frame_id, [15:0] length 128. Words 1…256 have [31:17] reserved, [16] channel_id alternating 0,1 and [15:0] signed sample. TLAST only on 256. S.start_of_frame only on word 1 (clear both histories before inserting it). S.window_end on 255 and 256.
- Response words 0…4 describe channel 0 and 5…9 channel 1. At each record offset 0 use [31:24] echoed frame_id, [23] channel_id, [22:21] decision (0 TIE, 1 LOW, 2 HIGH, 3 unused), [20:0] reserved. Offsets 1 and 2 carry low energy bits [31:0] then zero-extended [47:32]. Offsets 3 and 4 repeat for high energy. TLAST only on word 9.

## Flow and ownership

- A transfer requires valid and ready on the same edge. Hold valid, payload and last through stalls. Advance token state only on transfer. Computation may proceed internally while busy.
- axis_input accepts one header, then broadcasts each legal sample atomically. For samples, s_axis_tready requires both FIFO readies. Assert both enqueue valids only together when both ready and a legal valid sample is present. This exception relies on FIFO readiness independent of input valid. Check header, reserved bits, order and TLAST on acceptance. On violation suppress the offending token, latch protocol_error and block requests until reset. Discard partial work by resetting the whole IP. No error packet. Legal frames alone can complete both windows.
- stream_fifo stores tokens in order without combinational bypass. Input ready iff space exists before edge, output valid iff nonempty outside reset. Allow simultaneous push/pop when partially occupied.
- vibration_top connects lo and hi each through its own WIDTH=27 FIFO (DEPTH=FIFO_DEPTH), FIR then accumulator directly to corresponding formatter sink. Forward LANES and matching BAND values. Wire error out and frame_done back to decoder. No new header until the cycle after final response transfer. IDs may repeat.
- fir_engine consumes S once, updates only that channel after any frame clear, processes LANES taps per group and emits one ordered F. energy_accumulator includes the final square before emitting E, clearing that channel for reuse. Buffer pending results or stall upstream. Never overwrite stalled output.
- axis_output accepts each band independently into one slot per band/channel, backpressures occupied slots and checks band and matching frame/channel tags across all four tokens before serialization. Never emit mismatched sets. Internal mismatches indicate upstream bugs, hold until reset. Pulse frame_done combinationally on final response handshake only, then release slots.

## Arithmetic

Convert real samples and coefficients by multiplying by 32768, rounding nearest with exact halves away from zero, then clipping to [−32768,32767]. Model owns canonical files model/low.mem and model/high.mem, each 16 lines of four hex digits in two’s complement, tap 0 first (newest sample). FIR uses the same files via build staging or repository-relative paths.

Multiply signed 16×16 to signed 32, sign extend and sum exactly in signed 40 bits. For sum A, Q = clip(sign(A) × floor((abs(A)+16384)/32768)) with the same limits. Widen before magnitude and rounding. Square the clipped integer exactly, zero extend the unsigned 32-bit square into the 48-bit sum with 30 fractional bits. No rescaling. Maximum window energy is 2^37.
