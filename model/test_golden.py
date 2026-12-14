"""Deterministic integer checks for model/golden.py.

Run from the repository root (stdlib only, no pytest needed):
    python -m unittest discover -s model -v

Expected values come from the independent helpers below (exact Fraction rounding and a direct
convolution with negative indices treated as zero), not from golden's own FIR/Q functions.
"""

from __future__ import annotations

import filecmp
import math
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path

import golden as g


def ref_q(acc: int) -> int:
    mag = math.floor(Fraction(abs(acc), 32768) + Fraction(1, 2))
    return max(-32768, min(32767, mag if acc >= 0 else -mag))


def ref_filter(x: list[int], h: list[int]) -> list[int]:
    return [ref_q(sum(h[k] * x[n - k] for k in range(16) if n - k >= 0)) for n in range(len(x))]


def channel_values(f_tokens: list[int], ch: int) -> list[int]:
    return [g.unpack_f(t)[3] for t in f_tokens if g.unpack_f(t)[1] == ch]


def frame_of(name: str, taps=None) -> g.Frame:
    taps = taps or g.load_taps()
    case = next(c for c in g.build_cases(taps) if c.name == name)
    return g.simulate_frame(case.frame_id, case.ch0, case.ch1, taps)


def read_hex(path: Path) -> list[str]:
    return path.read_text().splitlines()


class ArithmeticTests(unittest.TestCase):
    def test_to_q15_rounding_and_clipping(self):
        lsb = 1 / 32768
        cases = [(0.5 * lsb, 1), (-0.5 * lsb, -1), (1.5 * lsb, 2), (-1.5 * lsb, -2),
                 (math.nextafter(0.5, 0) * lsb, 0), (-math.nextafter(0.5, 0) * lsb, 0),
                 (0.0, 0), (-0.0, 0), (1.0, 32767), (-1.0, -32768), (-1.25, -32768),
                 (0.99999, 32767), (0.25, 8192), (-0.25, -8192)]
        for value, expected in cases:
            with self.subTest(value=value):
                self.assertEqual(g.to_q15(value), expected)

    def test_q_round_half_steps_and_saturation(self):
        cases = [(16384, 1), (-16384, -1), (16383, 0), (-16383, 0), (49152, 2), (-49152, -2),
                 (32768, 1), (-32768, -1), (0, 0),
                 (32767 * 32768 + 16383, 32767), (32767 * 32768 + 16384, 32767),
                 (-32768 * 32768, -32768), (-32768 * 32768 - 16384, -32768),
                 (2 ** 34, 32767), (-(2 ** 34), -32768), (2 ** 39 - 1, 32767), (-(2 ** 39), -32768)]
        for acc, expected in cases:
            with self.subTest(acc=acc):
                self.assertEqual(g.q_round(acc), expected)
                self.assertEqual(ref_q(acc), expected)
        for acc in (2 ** 39, -(2 ** 39) - 1):
            with self.assertRaises(OverflowError):
                g.q_round(acc)

    def test_q_round_matches_reference_on_random_sums(self):
        rng = g.XorShift32(0x1234ABCD)
        for _ in range(20000):
            acc = ((rng.next() << 4) | (rng.next() & 0xF)) - (1 << 35)
            self.assertEqual(g.q_round(acc), ref_q(acc), acc)

    def test_classify_unsigned_compare_and_ties(self):
        self.assertEqual(g.classify(0, 0), g.TIE)
        self.assertEqual(g.classify(5, 5), g.TIE)
        self.assertEqual(g.classify(6, 5), g.LOW)
        self.assertEqual(g.classify(5, 6), g.HIGH)
        self.assertEqual(g.classify(2 ** 47, 2 ** 47 - 1), g.LOW)
        self.assertEqual(g.classify(2 ** 32, 2 ** 32 + 1), g.HIGH)


class TapTests(unittest.TestCase):
    def test_mem_files_are_frozen_design(self):
        designed = g.design_taps()
        for path, taps in zip(g.TAP_FILES, designed):
            raw = path.read_bytes().decode("ascii")
            lines = raw.split("\n")
            self.assertEqual(lines[-1], "", "file must end with a newline")
            self.assertEqual(len(lines[:-1]), 16)
            for line in lines[:-1]:
                self.assertRegex(line, r"^[0-9a-f]{4}$")
            self.assertEqual(g.read_mem(path), taps, f"{path.name} differs from the design")

    def test_symmetry_and_quantization_error(self):
        designed = [g.design_bandpass(*edges) for edges in g.BAND_EDGES_HZ]
        for band, taps in enumerate(g.load_taps()):
            self.assertEqual(taps, taps[::-1])
            for d, q in zip(designed[band], taps):
                self.assertLessEqual(abs(d * 32768 - q), 0.5)

    def test_unity_at_band_centre_and_tone_selectivity(self):
        lo, hi = ([t / 32768 for t in taps] for taps in g.load_taps())
        self.assertAlmostEqual(abs(g.freq_response(lo, 55.0)), 1.0, delta=0.002)
        self.assertAlmostEqual(abs(g.freq_response(hi, 200.0)), 1.0, delta=0.002)
        self.assertGreater(g.db(abs(g.freq_response(lo, 50))) - g.db(abs(g.freq_response(hi, 50))), 20)
        self.assertGreater(g.db(abs(g.freq_response(hi, 200))) - g.db(abs(g.freq_response(lo, 200))), 20)


class FilterTests(unittest.TestCase):
    def test_impulse_order_with_asymmetric_taps(self):
        taps = [100 * (k + 1) * (-1) ** k for k in range(16)]
        s = g.decode_request(g.build_request(1, g.impulse(32767), [0] * 128))
        y0 = channel_values(g.fir_stream(s, taps), 0)
        self.assertEqual(y0[:16], taps)  # y[n] = h[n]: tap 0 multiplies the newest sample
        self.assertEqual(y0[16:], [0] * 112)

    def test_impulse_alignment_with_frozen_taps(self):
        frame = frame_of("impulse_full")
        for band, taps in enumerate(g.load_taps()):
            y0, y1 = channel_values(frame.f[band], 0), channel_values(frame.f[band], 1)
            self.assertEqual(y0[:16], [ref_q(h * 32767) for h in taps])
            self.assertEqual(y1[:5], [0] * 5)
            self.assertEqual(y1[5:21], [ref_q(h * -32768) for h in taps])
            self.assertEqual(y0[16:] + y1[21:], [0] * (112 + 107))

    def test_signed_half_steps(self):
        frame = frame_of("impulse_half")
        for band, taps in enumerate(g.load_taps()):
            self.assertTrue(any(h > 0 and h % 2 for h in taps) and any(h < 0 and h % 2 for h in taps),
                            "need odd taps of both signs to exercise half steps")
            expected0 = [(h + 1) // 2 if h > 0 and h % 2 else -((-h + 1) // 2) if h < 0 and h % 2 else h // 2
                         for h in taps]
            self.assertEqual(channel_values(frame.f[band], 0)[:16], expected0)
            self.assertEqual(channel_values(frame.f[band], 1)[:16], [-v for v in expected0])

    def test_channels_never_mix(self):
        taps = g.load_taps()
        rng = g.XorShift32(99)
        a = [rng.sample() for _ in range(128)]
        b = [rng.sample() for _ in range(128)]
        both = g.simulate_frame(3, a, b, taps)
        only_a = g.simulate_frame(3, a, [0] * 128, taps)
        for band in (0, 1):
            self.assertEqual(channel_values(both.f[band], 0), ref_filter(a, taps[band]))
            self.assertEqual(channel_values(both.f[band], 1), ref_filter(b, taps[band]))
            self.assertEqual(channel_values(only_a.f[band], 1), [0] * 128)
            self.assertEqual(only_a.energy[1], [0, 0])

    def test_start_of_frame_clears_history(self):
        taps = g.load_taps()[0]
        first, second = frame_of("clip"), frame_of("impulse_half")
        joined = g.fir_stream(first.s + second.s, taps)
        self.assertEqual(joined[256:], g.fir_stream(second.s, taps))
        no_clear = list(second.s)
        no_clear[0] &= ~(1 << 17)  # drop start_of_frame: the check must notice stale history
        self.assertNotEqual(g.fir_stream(first.s + no_clear, taps)[256:], g.fir_stream(second.s, taps))

    def test_clipping_is_reached_and_correct(self):
        frame = frame_of("clip")
        for band in (0, 1):
            self.assertGreater(frame.stats[band].saturated, 0)
        self.assertEqual(g.fir_sum([-32768] * 16, [-32768] * 16), 2 ** 34)
        self.assertEqual(g.q_round(g.fir_sum([-32768] * 16, [-32768] * 16)), 32767)
        self.assertEqual(g.q_round(g.fir_sum([32767] * 16, [-32768] * 16)), -32768)

    def test_every_case_matches_direct_reference(self):
        taps = g.load_taps()
        for case in g.build_cases(taps):
            with self.subTest(case=case.name):
                frame = g.simulate_frame(case.frame_id, case.ch0, case.ch1, taps)
                for band in (0, 1):
                    for ch, x in enumerate((case.ch0, case.ch1)):
                        y = ref_filter(x, taps[band])
                        self.assertEqual(channel_values(frame.f[band], ch), y)
                        self.assertEqual(frame.energy[ch][band], sum(v * v for v in y))
                for ch in (0, 1):
                    e_lo, e_hi = frame.energy[ch]
                    expected = 1 if e_lo > e_hi else 2 if e_hi > e_lo else 0
                    self.assertEqual(frame.decision[ch], expected)


class EnergyTests(unittest.TestCase):
    def test_maximum_square_sum(self):
        tokens = [g.pack_f(7, n % 2, n >= 254, -32768) for n in range(256)]
        e = g.energy_stream(tokens, 1)
        self.assertEqual([g.unpack_e(t) for t in e], [(7, 0, 1, 2 ** 37), (7, 1, 1, 2 ** 37)])
        response = g.format_response(g.energy_stream(tokens, 0), e)
        self.assertEqual([w for w, _ in response[1:5]], [0, 0x20, 0, 0x20])
        self.assertEqual(response[0][0] >> 21 & 3, g.TIE)
        pos = [g.pack_f(7, n % 2, n >= 254, 32767) for n in range(256)]
        self.assertEqual(g.unpack_e(g.energy_stream(pos, 0)[0])[3], 128 * 32767 ** 2)

    def test_emission_order_and_channel_clear(self):
        rng = g.XorShift32(5)
        window = [g.pack_f(9, n % 2, n >= 254, rng.sample()) for n in range(256)]
        e = g.energy_stream(window + window, 0)
        self.assertEqual([g.unpack_e(t)[1] for t in e], [0, 1, 0, 1])
        self.assertEqual(e[:2], e[2:])  # second window starts from a cleared sum

    def test_ties(self):
        silence, tie = frame_of("silence"), frame_of("tie_impulse")
        self.assertEqual(silence.energy, [[0, 0], [0, 0]])
        self.assertEqual(silence.decision, [g.TIE, g.TIE])
        self.assertEqual(tie.decision, [g.TIE, g.TIE])
        self.assertGreater(tie.energy[0][0], 0)


class ToneTests(unittest.TestCase):
    def test_swapped_50_and_200_hz_tones(self):
        a, b = frame_of("tone50_tone200"), frame_of("tone200_tone50")
        self.assertEqual(a.decision, [g.LOW, g.HIGH])
        self.assertEqual(b.decision, [g.HIGH, g.LOW])
        self.assertEqual(a.energy[0], b.energy[1])
        self.assertEqual(a.energy[1], b.energy[0])

    def test_mixture_and_isolated_channels(self):
        self.assertEqual(frame_of("mix").decision, [g.LOW, g.HIGH])
        iso0, iso1 = frame_of("isolated_ch0"), frame_of("isolated_ch1")
        self.assertEqual((iso0.decision, iso0.energy[1]), ([g.LOW, g.TIE], [0, 0]))
        self.assertEqual((iso1.decision, iso1.energy[0]), ([g.TIE, g.HIGH], [0, 0]))


class PacketTests(unittest.TestCase):
    def test_counts_tags_and_tlast_for_every_case(self):
        taps = g.load_taps()
        for case in g.build_cases(taps):
            with self.subTest(case=case.name):
                fr = g.simulate_frame(case.frame_id, case.ch0, case.ch1, taps)
                self.assertEqual(len(fr.request), 257)
                self.assertEqual(fr.request[0][0], (1 << 24) | (case.frame_id << 16) | 128)
                self.assertEqual([i for i, (_, last) in enumerate(fr.request) if last], [256])
                for i, (word, _) in enumerate(fr.request[1:], start=1):
                    self.assertEqual(word >> 17, 0)
                    self.assertEqual(word >> 16 & 1, (i - 1) % 2)
                s = [g.unpack_s(t) for t in fr.s]
                self.assertEqual(len(s), 256)
                self.assertEqual([i for i, t in enumerate(s) if t[2]], [0])
                self.assertEqual([i for i, t in enumerate(s) if t[3]], [254, 255])
                for band in (0, 1):
                    f = [g.unpack_f(t) for t in fr.f[band]]
                    self.assertEqual(len(f), 256)
                    self.assertEqual([t[:3] for t in f], [(t[0], t[1], t[3]) for t in s])
                    e = [g.unpack_e(t) for t in fr.e[band]]
                    self.assertEqual([t[:3] for t in e], [(case.frame_id, 0, band), (case.frame_id, 1, band)])
                self.assertEqual(len(fr.response), 10)
                self.assertEqual([i for i, (_, last) in enumerate(fr.response) if last], [9])
                for rec, ch in ((0, 0), (5, 1)):
                    head = fr.response[rec][0]
                    self.assertEqual((head >> 24, head >> 23 & 1, head & 0x1FFFFF), (case.frame_id, ch, 0))
                    self.assertEqual(head >> 21 & 3, fr.decision[ch])
                    words = [w for w, _ in fr.response[rec + 1:rec + 5]]
                    self.assertTrue(words[1] < 2 ** 16 and words[3] < 2 ** 16)
                    self.assertEqual(words[0] | words[1] << 32, fr.energy[ch][0])
                    self.assertEqual(words[2] | words[3] << 32, fr.energy[ch][1])

    def test_decoder_reference_rejects_malformed_requests(self):
        good = g.build_request(5, [1] * 128, [2] * 128)
        bad = {
            "opcode": [((2 << 24) | (5 << 16) | 128, 0)] + good[1:],
            "length": [((1 << 24) | (5 << 16) | 127, 0)] + good[1:],
            "header_tlast": [(good[0][0], 1)] + good[1:],
            "reserved": good[:3] + [(good[3][0] | 1 << 31, 0)] + good[4:],
            "channel_order": good[:1] + [good[2], good[1]] + good[3:],
            "early_tlast": good[:100] + [(good[100][0], 1)] + good[101:],
            "missing_tlast": good[:-1] + [(good[-1][0], 0)],
            "extra_word": good + [(0, 1)],
            "short": good[:-1],
        }
        for name, words in bad.items():
            with self.subTest(name), self.assertRaises(ValueError):
                g.decode_request(words)

    def test_formatter_reference_rejects_mismatched_sets(self):
        lo = [g.pack_e(1, 0, 0, 10), g.pack_e(1, 1, 0, 20)]
        hi = [g.pack_e(1, 0, 1, 30), g.pack_e(2, 1, 1, 40)]
        with self.assertRaises(ValueError):
            g.format_response(lo, hi)
        with self.assertRaises(ValueError):
            g.format_response(lo, lo)


class VectorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        root = Path(cls.tmp.name)
        cls.a, cls.b = root / "a", root / "b"
        cls.manifest = g.write_vectors(cls.a, g.load_taps(), "model/*.mem")
        g.write_vectors(cls.b, g.load_taps(), "model/*.mem")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_regeneration_is_byte_identical(self):
        files_a = sorted(p.relative_to(self.a) for p in self.a.rglob("*") if p.is_file())
        files_b = sorted(p.relative_to(self.b) for p in self.b.rglob("*") if p.is_file())
        self.assertEqual(files_a, files_b)
        for rel in files_a:
            self.assertTrue(filecmp.cmp(self.a / rel, self.b / rel, shallow=False), str(rel))

    def test_file_shapes_and_concatenation(self):
        expected = {"request.hex": (257, 9), "s.hex": (256, 7), "f_lo.hex": (256, 7), "f_hi.hex": (256, 7),
                    "e_lo.hex": (2, 15), "e_hi.hex": (2, 15), "response.hex": (10, 9)}
        names = read_hex(self.a / "cases.txt")
        self.assertEqual(names, [c["name"] for c in self.manifest["cases"]])
        self.assertEqual(read_hex(self.a / "all" / "count.txt"), [str(len(names))])
        for stream, (lines, width) in expected.items():
            concat = []
            for name in names:
                text = read_hex(self.a / name / stream)
                self.assertEqual(len(text), lines, f"{name}/{stream}")
                self.assertTrue(all(len(t) == width for t in text), f"{name}/{stream}")
                concat += text
            self.assertEqual(read_hex(self.a / "all" / stream), concat)

    def test_files_round_trip_through_block_references(self):
        taps = g.load_taps()
        for name in read_hex(self.a / "cases.txt"):
            with self.subTest(case=name):
                req = [(int(t, 16) & 0xFFFFFFFF, int(t, 16) >> 32) for t in read_hex(self.a / name / "request.hex")]
                s = g.decode_request(req)
                self.assertEqual(s, [int(t, 16) for t in read_hex(self.a / name / "s.hex")])
                f = [g.fir_stream(s, taps[b]) for b in (0, 1)]
                self.assertEqual(f[0], [int(t, 16) for t in read_hex(self.a / name / "f_lo.hex")])
                self.assertEqual(f[1], [int(t, 16) for t in read_hex(self.a / name / "f_hi.hex")])
                e = [g.energy_stream(f[b], b) for b in (0, 1)]
                self.assertEqual(e[0], [int(t, 16) for t in read_hex(self.a / name / "e_lo.hex")])
                self.assertEqual(e[1], [int(t, 16) for t in read_hex(self.a / name / "e_hi.hex")])
                resp = [(last << 32) | w for w, last in g.format_response(*e)]
                self.assertEqual(resp, [int(t, 16) for t in read_hex(self.a / name / "response.hex")])

    def test_alternative_tap_sets_stay_in_range(self):
        with tempfile.TemporaryDirectory() as tmp:
            for kind, taps in g.TEST_TAPS.items():
                with self.subTest(kind=kind):
                    manifest = g.write_vectors(Path(tmp) / kind, taps, kind)
                    peak = max(max(c["max_abs_acc"].values()) for c in manifest["cases"])
                    self.assertLess(peak, 2 ** 39)
                    if kind == "extreme":
                        self.assertEqual(peak, 2 ** 34)


if __name__ == "__main__":
    unittest.main()
