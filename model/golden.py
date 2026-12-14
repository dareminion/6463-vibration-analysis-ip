#!/usr/bin/env python3
"""Bit-accurate golden model for the two-channel, two-band vibration analysis IP.

Implements the integer contract in plans/interfaces.md: Q1.15 conversion, a 16-tap FIR with
an exact 40-bit sum, round-half-away/saturate back to Q1.15, 48-bit windowed energy, the S/F/E
token layouts and the 32-bit AXI4-Stream request/response packets. Standard library only.

Usage (from the repository root):
    python model/golden.py vectors                  # regenerate build/vectors/
    python model/golden.py taps                     # check model/*.mem against the tap design
    python model/golden.py response                 # print the measured quantized response
    python model/golden.py cases                    # print the case table of build/vectors/
    python model/golden.py testtaps --kind order --out build/testtaps/order
"""

from __future__ import annotations

import argparse
import cmath
import hashlib
import json
import math
import sys
from dataclasses import dataclass, field
from fractions import Fraction
from pathlib import Path

FS_HZ = 1000
NTAPS = 16
WINDOW = 128                 # samples per channel per frame
FRAME_SAMPLES = 2 * WINDOW   # sample words in one request (words 1..256)
REQUEST_WORDS = FRAME_SAMPLES + 1
RESPONSE_WORDS = 10
OPCODE = 1
Q15_SCALE = 1 << 15
Q15_MIN = -(1 << 15)
Q15_MAX = (1 << 15) - 1
ACC_BITS = 40
ENERGY_BITS = 48
MAX_WINDOW_ENERGY = WINDOW * (Q15_MIN * Q15_MIN)  # 2**37

BAND_EDGES_HZ = ((20.0, 90.0), (160.0, 240.0))  # index = band_id: 0 low, 1 high
BAND_NAMES = ("low", "high")
TIE, LOW, HIGH = 0, 1, 2
DECISION_NAMES = {TIE: "TIE", LOW: "LOW", HIGH: "HIGH"}

MODEL_DIR = Path(__file__).resolve().parent
REPO_ROOT = MODEL_DIR.parent
TAP_FILES = (MODEL_DIR / "low.mem", MODEL_DIR / "high.mem")
DEFAULT_VECTOR_DIR = REPO_ROOT / "build" / "vectors"

# Vector-file token widths in bits. AX tokens are {TLAST, TDATA[31:0]}.
S_BITS, F_BITS, E_BITS, AX_BITS = 27, 26, 58, 33


def hex_digits(bits: int) -> int:
    return (bits + 3) // 4


# --------------------------------------------------------------------------- arithmetic

def clip16(value: int) -> int:
    return Q15_MIN if value < Q15_MIN else Q15_MAX if value > Q15_MAX else value


def to_q15(value: float) -> int:
    """Real -> Q1.15: multiply by 32768, nearest with exact halves away from zero, clip."""
    scaled = Fraction(value) * Q15_SCALE  # exact for any binary float
    mag = math.floor(abs(scaled) + Fraction(1, 2))
    return clip16(mag if scaled >= 0 else -mag)


def q_round(acc: int) -> int:
    """Q(A) = clip(sign(A) * floor((|A| + 16384) / 32768)) for a signed 40-bit sum A."""
    if not -(1 << (ACC_BITS - 1)) <= acc < (1 << (ACC_BITS - 1)):
        raise OverflowError(f"accumulator {acc} exceeds {ACC_BITS} signed bits")
    mag = (abs(acc) + (1 << 14)) >> 15
    return clip16(mag if acc >= 0 else -mag)


def fir_sum(history: list[int], taps: list[int]) -> int:
    """Exact sum of h[k] * x[n-k]; history[0] is the newest sample (tap 0)."""
    acc = 0
    for h, x in zip(taps, history):
        product = h * x
        if not -(1 << 31) <= product < (1 << 31):
            raise OverflowError("16x16 product exceeds signed 32 bits")
        acc += product
    return acc


def classify(e_low: int, e_high: int) -> int:
    return LOW if e_low > e_high else HIGH if e_high > e_low else TIE


# --------------------------------------------------------------------------- tap design

def freq_response(taps: list[float], f_hz: float, fs_hz: float = FS_HZ) -> complex:
    w = 2 * math.pi * f_hz / fs_hz
    return sum(h * cmath.exp(-1j * w * k) for k, h in enumerate(taps))


def design_bandpass(f_lo_hz: float, f_hi_hz: float, ntaps: int = NTAPS,
                    fs_hz: float = FS_HZ) -> list[float]:
    """Symmetric Hamming-windowed ideal bandpass with unity magnitude at the band centre."""
    m = (ntaps - 1) / 2
    f1, f2 = f_lo_hz / fs_hz, f_hi_hz / fs_hz
    half = []
    for n in range(ntaps // 2):
        t = n - m  # never zero for even ntaps
        ideal = (math.sin(2 * math.pi * f2 * t) - math.sin(2 * math.pi * f1 * t)) / (math.pi * t)
        window = 0.54 + 0.46 * math.cos(2 * math.pi * t / (ntaps - 1))  # Hamming, even in t
        half.append(ideal * window)
    taps = half + half[::-1]  # exact mirror keeps the quantized taps symmetric
    gain = abs(freq_response(taps, (f_lo_hz + f_hi_hz) / 2, fs_hz))
    return [h / gain for h in taps]


def design_taps() -> tuple[list[int], list[int]]:
    return tuple([to_q15(h) for h in design_bandpass(*edges)] for edges in BAND_EDGES_HZ)


def format_mem(taps: list[int]) -> str:
    return "".join(f"{h & 0xFFFF:04x}\n" for h in taps)


def read_mem(path: Path) -> list[int]:
    """Read a 16-line, four-hex-digit two's-complement tap file (tap 0 first)."""
    lines = Path(path).read_text().splitlines()
    if len(lines) != NTAPS or any(len(s) != 4 for s in lines):
        raise ValueError(f"{path}: expected {NTAPS} lines of four hex digits")
    values = [int(s, 16) for s in lines]
    return [v - 0x10000 if v & 0x8000 else v for v in values]


def load_taps(taps_dir: Path | None = None) -> tuple[list[int], list[int]]:
    if taps_dir is None:
        return read_mem(TAP_FILES[0]), read_mem(TAP_FILES[1])
    return read_mem(Path(taps_dir) / "low.mem"), read_mem(Path(taps_dir) / "high.mem")


# Alternative tap sets used only to expose tap-order and width bugs in RTL benches.
TEST_TAPS = {
    "order": ([32767, -1, 2, -3, 5, -8, 13, -21, 34, -55, 89, -144, 233, -377, 610, -32768],
              [1, -2, 4, -8, 16, -32, 64, -128, 256, -512, 1024, -2048, 4096, -8192, 16384, -32768]),
    "extreme": ([-32768] * NTAPS, [32767, -32768] * (NTAPS // 2)),
}


# --------------------------------------------------------------------------- tokens

def pack_s(frame_id: int, ch: int, sof: bool, wend: bool, sample: int) -> int:
    return (frame_id << 19) | (ch << 18) | (int(sof) << 17) | (int(wend) << 16) | (sample & 0xFFFF)


def unpack_s(tok: int) -> tuple[int, int, int, int, int]:
    sample = tok & 0xFFFF
    return ((tok >> 19) & 0xFF, (tok >> 18) & 1, (tok >> 17) & 1, (tok >> 16) & 1,
            sample - 0x10000 if sample & 0x8000 else sample)


def pack_f(frame_id: int, ch: int, wend: bool, y: int) -> int:
    return (frame_id << 18) | (ch << 17) | (int(wend) << 16) | (y & 0xFFFF)


def unpack_f(tok: int) -> tuple[int, int, int, int]:
    y = tok & 0xFFFF
    return (tok >> 18) & 0xFF, (tok >> 17) & 1, (tok >> 16) & 1, y - 0x10000 if y & 0x8000 else y


def pack_e(frame_id: int, ch: int, band: int, energy: int) -> int:
    return (frame_id << 50) | (ch << 49) | (band << 48) | energy


def unpack_e(tok: int) -> tuple[int, int, int, int]:
    return (tok >> 50) & 0xFF, (tok >> 49) & 1, (tok >> 48) & 1, tok & ((1 << ENERGY_BITS) - 1)


# --------------------------------------------------------------------------- block references

def build_request(frame_id: int, ch0: list[int], ch1: list[int]) -> list[tuple[int, int]]:
    """Legal request as (TDATA, TLAST) pairs: header then 256 interleaved sample words."""
    words = [((OPCODE << 24) | (frame_id << 16) | WINDOW, 0)]
    for n in range(WINDOW):
        for ch, x in ((0, ch0[n]), (1, ch1[n])):
            words.append(((ch << 16) | (x & 0xFFFF), 0))
    words[-1] = (words[-1][0], 1)
    return words


def decode_request(words: list[tuple[int, int]]) -> list[int]:
    """axis_input reference for one legal request: returns the 256 S tokens (same on both paths)."""
    if len(words) != REQUEST_WORDS:
        raise ValueError(f"request has {len(words)} words, expected {REQUEST_WORDS}")
    header, hlast = words[0]
    opcode, frame_id, length = header >> 24, (header >> 16) & 0xFF, header & 0xFFFF
    if opcode != OPCODE or length != WINDOW or hlast:
        raise ValueError("illegal header")
    tokens = []
    for i, (word, last) in enumerate(words[1:], start=1):
        ch = (word >> 16) & 1
        if word >> 17 or ch != (i - 1) % 2 or last != int(i == FRAME_SAMPLES):
            raise ValueError(f"illegal sample word {i}")
        sample = word & 0xFFFF
        tokens.append(pack_s(frame_id, ch, i == 1, i >= FRAME_SAMPLES - 1,
                             sample - 0x10000 if sample & 0x8000 else sample))
    return tokens


@dataclass
class FirStats:
    saturated: int = 0
    max_abs_acc: int = 0


def fir_stream(s_tokens: list[int], taps: list[int], stats: FirStats | None = None) -> list[int]:
    """fir_engine reference: one F per S; start_of_frame clears both histories first."""
    history = [[0] * NTAPS, [0] * NTAPS]
    out = []
    for tok in s_tokens:
        frame_id, ch, sof, wend, x = unpack_s(tok)
        if sof:
            history = [[0] * NTAPS, [0] * NTAPS]
        history[ch] = [x] + history[ch][:-1]
        acc = fir_sum(history[ch], taps)
        y = q_round(acc)
        if stats is not None:
            stats.max_abs_acc = max(stats.max_abs_acc, abs(acc))
            mag = (abs(acc) + (1 << 14)) >> 15
            stats.saturated += int((mag if acc >= 0 else -mag) != y)
        out.append(pack_f(frame_id, ch, wend, y))
    return out


def energy_stream(f_tokens: list[int], band: int) -> list[int]:
    """energy_accumulator reference: square, add, emit E on window_end, clear that channel."""
    acc = [0, 0]
    out = []
    for tok in f_tokens:
        frame_id, ch, wend, y = unpack_f(tok)
        acc[ch] += y * y
        if acc[ch] >= 1 << ENERGY_BITS:
            raise OverflowError("energy exceeds 48 bits")
        if wend:
            out.append(pack_e(frame_id, ch, band, acc[ch]))
            acc[ch] = 0
    return out


def format_response(e_low: list[int], e_high: list[int]) -> list[tuple[int, int]]:
    """axis_output reference: pair tokens per channel, compare, serialize ten words."""
    slots: dict[tuple[int, int], tuple[int, int]] = {}
    for tok in e_low + e_high:
        frame_id, ch, band, energy = unpack_e(tok)
        if (ch, band) in slots:
            raise ValueError("duplicate energy token")
        slots[(ch, band)] = (frame_id, energy)
    if len(slots) != 4 or len({fid for fid, _ in slots.values()}) != 1:
        raise ValueError("energy tokens do not form one matching set")
    words = []
    for ch in (0, 1):
        frame_id, e_lo = slots[(ch, 0)]
        _, e_hi = slots[(ch, 1)]
        words.append((frame_id << 24) | (ch << 23) | (classify(e_lo, e_hi) << 21))
        words += [e_lo & 0xFFFFFFFF, e_lo >> 32, e_hi & 0xFFFFFFFF, e_hi >> 32]
    return [(w, int(i == RESPONSE_WORDS - 1)) for i, w in enumerate(words)]


@dataclass
class Frame:
    frame_id: int
    ch: tuple[list[int], list[int]]
    request: list[tuple[int, int]]
    s: list[int]
    f: tuple[list[int], list[int]]
    e: tuple[list[int], list[int]]
    response: list[tuple[int, int]]
    stats: tuple[FirStats, FirStats]

    @property
    def energy(self) -> list[list[int]]:
        """energy[channel][band]."""
        table = [[0, 0], [0, 0]]
        for band in (0, 1):
            for tok in self.e[band]:
                _, ch, _, energy = unpack_e(tok)
                table[ch][band] = energy
        return table

    @property
    def decision(self) -> list[int]:
        return [classify(*self.energy[ch]) for ch in (0, 1)]


def simulate_frame(frame_id: int, ch0: list[int], ch1: list[int],
                   taps: tuple[list[int], list[int]]) -> Frame:
    request = build_request(frame_id, ch0, ch1)
    s = decode_request(request)
    stats = (FirStats(), FirStats())
    f = tuple(fir_stream(s, taps[band], stats[band]) for band in (0, 1))
    e = tuple(energy_stream(f[band], band) for band in (0, 1))
    return Frame(frame_id, (list(ch0), list(ch1)), request, s, f, e, format_response(*e), stats)


# --------------------------------------------------------------------------- stimulus

class XorShift32:
    """Tiny deterministic PRNG (Marsaglia xorshift32) so vectors never depend on Python's RNG."""

    def __init__(self, seed: int):
        self.state = (seed & 0xFFFFFFFF) or 0x6463

    def next(self) -> int:
        x = self.state
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= x >> 17
        x ^= (x << 5) & 0xFFFFFFFF
        self.state = x
        return x

    def sample(self, bits: int = 16) -> int:
        """Uniform signed integer with the given width (two's complement range)."""
        return (self.next() >> (32 - bits)) - (1 << (bits - 1))


def tone(freq_hz: float, amp: float, phase: float = 0.0, n: int = WINDOW) -> list[float]:
    return [amp * math.sin(2 * math.pi * freq_hz * k / FS_HZ + phase) for k in range(n)]


def quantize(values: list[float]) -> list[int]:
    return [to_q15(v) for v in values]


def mix(*parts: list[float]) -> list[float]:
    return [sum(vals) for vals in zip(*parts)]


def sign_pattern(taps: list[int]) -> list[int]:
    """Full-scale input whose 16-sample history at n = 15 (mod 16) matches the tap signs."""
    return [Q15_MAX if taps[NTAPS - 1 - j] >= 0 else Q15_MIN for j in range(NTAPS)]


def impulse(amplitude: int, at: int = 0) -> list[int]:
    return [amplitude if n == at else 0 for n in range(WINDOW)]


def find_tie_amplitude(taps: tuple[list[int], list[int]]) -> int | None:
    """Smallest impulse amplitude giving equal, nonzero low and high energies."""
    for a in range(1, Q15_MAX + 1):
        energies = [sum(q_round(h * a) ** 2 for h in band_taps) for band_taps in taps]
        if energies[0] == energies[1] > 0:
            return a
    return None


@dataclass
class Case:
    name: str
    frame_id: int
    description: str
    ch0: list[int]
    ch1: list[int]
    params: dict = field(default_factory=dict)


def build_cases(taps: tuple[list[int], list[int]]) -> list[Case]:
    zeros = [0] * WINDOW
    q = quantize
    noise = XorShift32(0x00006463)
    noise_samples = [noise.sample() for _ in range(FRAME_SAMPLES)]
    small = XorShift32(0x08457341)
    small_samples = [small.sample(9) for _ in range(FRAME_SAMPLES)]
    lo_pat, hi_pat = sign_pattern(taps[0]), sign_pattern(taps[1])
    cases = [
        Case("silence", 0x00, "All-zero samples on both channels", zeros, zeros),
        Case("tone50_tone200", 0x11, "ch0 50 Hz, ch1 200 Hz, amplitude 0.5",
             q(tone(50, 0.5)), q(tone(200, 0.5)), {"tones_hz": [50, 200], "amp": 0.5}),
        Case("tone200_tone50", 0x12, "Swapped: ch0 200 Hz, ch1 50 Hz, amplitude 0.5",
             q(tone(200, 0.5)), q(tone(50, 0.5)), {"tones_hz": [200, 50], "amp": 0.5}),
        Case("mix", 0x13, "ch0 0.45*50 Hz + 0.20*200 Hz; ch1 0.20*50 Hz + 0.45*200 Hz",
             q(mix(tone(50, 0.45), tone(200, 0.20))), q(mix(tone(50, 0.20), tone(200, 0.45)))),
        Case("isolated_ch0", 0x14, "ch0 50 Hz amplitude 0.5, ch1 silent",
             q(tone(50, 0.5)), zeros),
        Case("isolated_ch1", 0x15, "ch0 silent, ch1 200 Hz amplitude 0.5",
             zeros, q(tone(200, 0.5))),
        Case("impulse_full", 0x16, "ch0 +32767 impulse at n=0, ch1 -32768 impulse at n=5",
             impulse(Q15_MAX), impulse(Q15_MIN, 5)),
        Case("impulse_half", 0x17, "ch0 +16384, ch1 -16384 impulses at n=0 (exact half steps on odd taps)",
             impulse(1 << 14), impulse(-(1 << 14))),
        Case("clip", 0x18, "Full-scale tap-sign patterns: ch0 drives low taps, ch1 drives high taps",
             [lo_pat[n % NTAPS] for n in range(WINDOW)], [hi_pat[n % NTAPS] for n in range(WINDOW)]),
        Case("extreme_dc", 0x19, "ch0 constant +32767, ch1 constant -32768",
             [Q15_MAX] * WINDOW, [Q15_MIN] * WINDOW),
        Case("alternating", 0x1A, "ch0 +32767/-32768 every sample (500 Hz), ch1 period 4 (250 Hz)",
             [Q15_MAX if n % 2 == 0 else Q15_MIN for n in range(WINDOW)],
             [Q15_MAX if n % 4 < 2 else Q15_MIN for n in range(WINDOW)]),
        Case("noise", 0x1B, "Uniform full-scale noise, xorshift32 seed 0x00006463, interleaved",
             noise_samples[0::2], noise_samples[1::2], {"seed": "0x00006463", "bits": 16}),
        Case("noise_small", 0x1C, "Uniform 9-bit noise (+-256), xorshift32 seed 0x08457341",
             small_samples[0::2], small_samples[1::2], {"seed": "0x08457341", "bits": 9}),
    ]
    tie = find_tie_amplitude(taps)
    if tie is not None:
        cases.append(Case("tie_impulse", 0x1D,
                          f"Impulses +{tie} (ch0) and -{tie} (ch1): equal nonzero band energies",
                          impulse(tie), impulse(-tie), {"amplitude": tie}))
    cases.append(Case("both_low_id_ff", 0xFF, "Frame ID 0xFF; ch0 50 Hz 0.9 phase pi/3, ch1 60 Hz 0.25",
                      q(tone(50, 0.9, math.pi / 3)), q(tone(60, 0.25))))
    return cases


# --------------------------------------------------------------------------- vector files

def _hex_lines(values: list[int], bits: int) -> str:
    width = hex_digits(bits)
    return "".join(f"{v:0{width}x}\n" for v in values)


def _ax_tokens(words: list[tuple[int, int]]) -> list[int]:
    return [(last << 32) | data for data, last in words]


STREAM_FILES = (
    ("request.hex", AX_BITS), ("s.hex", S_BITS), ("f_lo.hex", F_BITS), ("f_hi.hex", F_BITS),
    ("e_lo.hex", E_BITS), ("e_hi.hex", E_BITS), ("response.hex", AX_BITS),
)


def _frame_streams(frame: Frame) -> dict[str, list[int]]:
    return {
        "request.hex": _ax_tokens(frame.request), "s.hex": frame.s,
        "f_lo.hex": frame.f[0], "f_hi.hex": frame.f[1],
        "e_lo.hex": frame.e[0], "e_hi.hex": frame.e[1],
        "response.hex": _ax_tokens(frame.response),
    }


def write_vectors(out_dir: Path, taps: tuple[list[int], list[int]], taps_label: str) -> dict:
    """Write one directory per case plus all/ concatenations, cases.txt and manifest.json."""
    out_dir = Path(out_dir)
    cases = build_cases(taps)
    concat: dict[str, list[int]] = {name: [] for name, _ in STREAM_FILES}
    manifest = {
        "format": {name: {"bits": bits, "hex_digits": hex_digits(bits)} for name, bits in STREAM_FILES},
        "taps_source": taps_label,
        "taps": {"low": [f"{h & 0xFFFF:04x}" for h in taps[0]],
                 "high": [f"{h & 0xFFFF:04x}" for h in taps[1]]},
        "cases": [],
    }
    for case in cases:
        frame = simulate_frame(case.frame_id, case.ch0, case.ch1, taps)
        case_dir = out_dir / case.name
        case_dir.mkdir(parents=True, exist_ok=True)
        streams = _frame_streams(frame)
        files = {}
        for name, bits in STREAM_FILES:
            values = streams[name]
            text = _hex_lines(values, bits)
            (case_dir / name).write_text(text, newline="\n")
            concat[name] += values
            files[name] = {"lines": len(values), "sha256": hashlib.sha256(text.encode()).hexdigest()}
        manifest["cases"].append({
            "name": case.name, "frame_id": f"0x{case.frame_id:02x}", "description": case.description,
            "params": case.params,
            "energy": {"ch0": {"low": frame.energy[0][0], "high": frame.energy[0][1]},
                       "ch1": {"low": frame.energy[1][0], "high": frame.energy[1][1]}},
            "decision": {"ch0": DECISION_NAMES[frame.decision[0]], "ch1": DECISION_NAMES[frame.decision[1]]},
            "saturated_outputs": {"low": frame.stats[0].saturated, "high": frame.stats[1].saturated},
            "max_abs_acc": {"low": frame.stats[0].max_abs_acc, "high": frame.stats[1].max_abs_acc},
            "files": files,
        })
    all_dir = out_dir / "all"
    all_dir.mkdir(parents=True, exist_ok=True)
    for name, bits in STREAM_FILES:
        (all_dir / name).write_text(_hex_lines(concat[name], bits), newline="\n")
    (all_dir / "count.txt").write_text(f"{len(cases)}\n", newline="\n")
    (out_dir / "cases.txt").write_text("".join(c.name + "\n" for c in cases), newline="\n")
    text = json.dumps(manifest, indent=1, sort_keys=True) + "\n"
    (out_dir / "manifest.json").write_text(text, newline="\n")
    return manifest


# --------------------------------------------------------------------------- reports

RESPONSE_FREQS_HZ = (0, 10, 20, 30, 40, 50, 55, 60, 70, 80, 90, 100, 125, 150, 160, 175,
                     200, 225, 240, 250, 300, 350, 400, 450, 500)


def db(x: float) -> float:
    return 20 * math.log10(x) if x > 0 else float("-inf")


def half_power_band(taps_q: list[int], step_hz: float = 0.5) -> tuple[float, float]:
    """Lowest and highest scanned frequency with |H| >= 1/sqrt(2) around the peak."""
    scaled = [h / Q15_SCALE for h in taps_q]
    freqs = [i * step_hz for i in range(int(FS_HZ / 2 / step_hz) + 1)]
    gains = [abs(freq_response(scaled, f)) for f in freqs]
    peak = max(range(len(gains)), key=gains.__getitem__)
    lo = hi = peak
    while lo > 0 and gains[lo - 1] >= gains[peak] / math.sqrt(2):
        lo -= 1
    while hi < len(gains) - 1 and gains[hi + 1] >= gains[peak] / math.sqrt(2):
        hi += 1
    return freqs[lo], freqs[hi], freqs[peak], gains[peak]


def response_report() -> str:
    designed = [design_bandpass(*edges) for edges in BAND_EDGES_HZ]
    taps = load_taps()
    lines = ["## Frozen taps (model/low.mem, model/high.mem; tap 0 = newest sample)", "",
             "| k | low float x32768 | low int | low hex | high float x32768 | high int | high hex |",
             "|---:|---:|---:|---:|---:|---:|---:|"]
    for k in range(NTAPS):
        lines.append(f"| {k} | {designed[0][k] * Q15_SCALE:.4f} | {taps[0][k]} | {taps[0][k] & 0xFFFF:04x} "
                     f"| {designed[1][k] * Q15_SCALE:.4f} | {taps[1][k]} | {taps[1][k] & 0xFFFF:04x} |")
    for band in (0, 1):
        err = max(abs(d * Q15_SCALE - t) for d, t in zip(designed[band], taps[band]))
        lines.append("")
        lines.append(f"- {BAND_NAMES[band]}: sum|h| = {sum(abs(t) for t in taps[band])} "
                     f"({sum(abs(t) for t in taps[band]) / Q15_SCALE:.4f}), max quantization error "
                     f"{err:.4f} LSB, symmetric = {taps[band] == taps[band][::-1]}, "
                     f"odd taps = {sum(t % 2 != 0 for t in taps[band])}")
    lines += ["", "## Magnitude response (dB re unity)", "",
              "| f (Hz) | low float | low quantized | high float | high quantized | low - high (quantized) |",
              "|---:|---:|---:|---:|---:|---:|"]
    scaled = [[t / Q15_SCALE for t in taps[band]] for band in (0, 1)]
    for f in RESPONSE_FREQS_HZ:
        g = [db(abs(freq_response(designed[b], f))) for b in (0, 1)]
        gq = [db(abs(freq_response(scaled[b], f))) for b in (0, 1)]
        diff = gq[0] - gq[1]
        lines.append(f"| {f} | {g[0]:.2f} | {gq[0]:.2f} | {g[1]:.2f} | {gq[1]:.2f} | {diff:+.2f} |")
    lines += ["", "## Half-power bands of the quantized taps (0.5 Hz scan)", ""]
    for band in (0, 1):
        lo, hi, peak, gpk = half_power_band(taps[band])
        lines.append(f"- {BAND_NAMES[band]}: peak {db(gpk):+.2f} dB at {peak:.1f} Hz, "
                     f"-3 dB from peak between {lo:.1f} and {hi:.1f} Hz "
                     f"(target {BAND_EDGES_HZ[band][0]:.0f}-{BAND_EDGES_HZ[band][1]:.0f} Hz)")
    lines += ["", "## Tone separation through the integer model (one 128-sample window)", "",
              "| Tone | Amplitude | E_low | E_high | E_low/E_high (dB) | Decision |",
              "|---:|---:|---:|---:|---:|---|"]
    for f in (50, 200):
        for amp in (0.5, 0.05):
            x = quantize(tone(f, amp))
            frame = simulate_frame(0, x, x, taps)
            e_lo, e_hi = frame.energy[0]
            ratio = 10 * math.log10(e_lo / e_hi) if e_lo and e_hi else float("nan")
            lines.append(f"| {f} Hz | {amp} | {e_lo} | {e_hi} | {ratio:+.2f} | {DECISION_NAMES[frame.decision[0]]} |")
    return "\n".join(lines) + "\n"


def cases_report(vector_dir: Path) -> str:
    manifest = json.loads((Path(vector_dir) / "manifest.json").read_text())
    lines = ["| Case | Frame ID | Input | ch0 E_low | ch0 E_high | ch0 | ch1 E_low | ch1 E_high | ch1 | Saturated F (lo/hi) |",
             "|---|---|---|---:|---:|---|---:|---:|---|---|"]
    for c in manifest["cases"]:
        e, d, s = c["energy"], c["decision"], c["saturated_outputs"]
        lines.append(f"| {c['name']} | {c['frame_id']} | {c['description']} | {e['ch0']['low']} | {e['ch0']['high']} "
                     f"| {d['ch0']} | {e['ch1']['low']} | {e['ch1']['high']} | {d['ch1']} | {s['low']}/{s['high']} |")
    return "\n".join(lines) + "\n"


# --------------------------------------------------------------------------- CLI

def _cmd_vectors(args: argparse.Namespace) -> int:
    taps = load_taps(args.taps_dir)
    label = "model/low.mem, model/high.mem" if args.taps_dir is None else str(args.taps_dir)
    manifest = write_vectors(args.out, taps, label)
    print(f"wrote {len(manifest['cases'])} cases to {args.out}")
    return 0


def _cmd_taps(args: argparse.Namespace) -> int:
    designed = design_taps()
    if args.write:
        for path, taps in zip(TAP_FILES, designed):
            path.write_text(format_mem(taps), newline="\n")
            print(f"wrote {path}")
        return 0
    ok = True
    for path, taps in zip(TAP_FILES, designed):
        frozen = read_mem(path)
        match = frozen == taps
        ok &= match
        print(f"{path.name}: {'matches' if match else 'DIFFERS FROM'} the Hamming bandpass design")
    return 0 if ok else 1


def _cmd_testtaps(args: argparse.Namespace) -> int:
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    for name, taps in zip(("low.mem", "high.mem"), TEST_TAPS[args.kind]):
        (out / name).write_text(format_mem(taps), newline="\n")
    print(f"wrote {args.kind} test taps to {out}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("vectors", help="regenerate deterministic vectors")
    p.add_argument("--out", type=Path, default=DEFAULT_VECTOR_DIR)
    p.add_argument("--taps-dir", type=Path, default=None,
                   help="directory with low.mem/high.mem (default: canonical model/*.mem)")
    p.set_defaults(func=_cmd_vectors)
    p = sub.add_parser("taps", help="check (or --write) model/low.mem and model/high.mem")
    p.add_argument("--write", action="store_true", help="re-freeze the .mem files from the design")
    p.set_defaults(func=_cmd_taps)
    p = sub.add_parser("response", help="print the quantized response and tone separation")
    p.set_defaults(func=lambda a: print(response_report(), end="") or 0)
    p = sub.add_parser("cases", help="print the case table from a vector manifest")
    p.add_argument("--out", type=Path, default=DEFAULT_VECTOR_DIR)
    p.set_defaults(func=lambda a: print(cases_report(a.out), end="") or 0)
    p = sub.add_parser("testtaps", help="write an alternative tap set for RTL order/width checks")
    p.add_argument("--kind", choices=sorted(TEST_TAPS), required=True)
    p.add_argument("--out", type=Path, required=True)
    p.set_defaults(func=_cmd_testtaps)
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
