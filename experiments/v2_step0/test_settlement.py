"""The combined settlement (settlement.py) and the observation-effect gate (gate.py).

Run: python3 -m unittest discover -s experiments/v2_step0 -v
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import settlement as S      # noqa: E402
import gate                 # noqa: E402


class Invariants(unittest.TestCase):
    def test_books_hold_every_season(self):
        # Settlement.check() runs after every step: households x composition = adults
        # and children, origin groups = arrivals - deaths - departures, named <= counts,
        # named households' facts agree with their class.
        for seed in range(8):
            for obs in (0.0, 0.1, 0.75):
                for shock in (False, True):
                    st = S.run(seed, observe=obs, shock=shock)
                    self.assertEqual(len(st.log), 40)


class Contract(unittest.TestCase):
    def test_identical_until_first_clamp(self):
        for seed in range(12):
            base = S.run(seed)
            for obs in (0.1, 0.75):
                st = S.run(seed, observe=obs)
                div, clamp = gate.first_divergence(base, st), gate.first_clamp(st)
                if div is not None:
                    self.assertIsNotNone(clamp, (seed, obs))
                    self.assertGreaterEqual(div, clamp, (seed, obs))
                for (s1, g1), (_, g2) in zip(base.greats, st.greats):
                    if clamp is None or s1 < clamp:
                        self.assertEqual(g1, g2, (seed, obs, s1))

    def test_full_pool_labels_needed(self):
        # The replaced rule drew the moving members' labels from the anonymous only;
        # it changes the books with no clamp. Here: draw anonymous-only by hand and
        # see aggregates move before any clamp on some seed.
        orig = S.Settlement._split_labels

        def anon_only(self, s, event, full, total, named_counts, key):
            named_all, named_inv = named_counts
            avail = {o: full[o] - named_all.get(o, 0) for o in full}
            return S.multi_hypergeom(avail, total - sum(named_inv.values()), key)
        S.Settlement._split_labels = anon_only
        try:
            broke = 0
            for seed in range(12):
                base, st = S.run(seed), S.run(seed, observe=0.1)
                div, clamp = gate.first_divergence(base, st), gate.first_clamp(st)
                broke += div is not None and (clamp is None or div < clamp)
            self.assertGreater(broke, 0)
        finally:
            S.Settlement._split_labels = orig


class Gate(unittest.TestCase):
    def test_detached_picks_fail_the_gate(self):
        # Negative control: the gate must be able to fail. With picks detached (named
        # people outside the hazards), dense observation lowers deaths.
        S.PICKS = "detach"
        try:
            d = []
            for seed in range(20):
                a = gate.outcomes(S.run(seed))["deaths"]
                b = gate.outcomes(S.run(seed, observe=0.75))["deaths"]
                d.append(b - a)
            m, se = gate.mean_se(d)
            self.assertEqual(gate.verdict(m, se, gate.FLOOR / 3), "FAIL", (m, se))
        finally:
            S.PICKS = "attach"

    def test_attached_picks_small_bias(self):
        # A small-sample smoke check; the decision itself is `python3 gate.py` (1600 seeds).
        d = []
        for seed in range(20):
            a = gate.outcomes(S.run(seed))["deaths"]
            b = gate.outcomes(S.run(seed, observe=0.75))["deaths"]
            d.append(b - a)
        m, se = gate.mean_se(d)
        self.assertNotEqual(gate.verdict(m, se, gate.FLOOR / 3), "FAIL", (m, se))


if __name__ == "__main__":
    unittest.main()
