"""Departures over several exits and seasons, and the timing of exits within a step.

Review 6: a household's leavers must fit its members across simultaneous destination
bins (and competing exits) and across seasons; exit dates must follow the hazard.
Run: python3 -m unittest discover -s experiments/v2_step0 -v
"""
import math
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from keyed import binomial, h64                                     # noqa: E402
from mechanisms import (DepartureTable, LeaverAllocation, count_in,  # noqa: E402
                        resolve_back)

EXITS = ("to-B", "to-C", "died")


def truth(seed, H=40, seasons=4, p=0.25):
    """A hidden population: sizes per household, per-season losses by exit. Returns the
    per-season tables the books would hold, and the households' true histories."""
    sizes = [1 + h64("size", seed, h) % 4 for h in range(H)]
    hist = [[] for _ in range(H)]
    tables = []
    for t in range(seasons):
        events, exits = {}, {e: 0 for e in EXITS}
        for h in range(H):
            K = sizes[h]
            j = binomial(K, p, "lose", seed, t, h)
            events[(K, j)] = events.get((K, j), 0) + 1
            for i in range(j):
                exits[EXITS[h64("exit", seed, t, h, i) % 3]] += 1
            hist[h].append((K, j))
            sizes[h] = K - j
        tables.append(DepartureTable(events, exits, (seed, "season", t)))
    return tables, hist, sizes


class AcrossExits(unittest.TestCase):
    def test_review_counterexample_old_rule(self):
        # Two households of two, two leavers to B and two to C, each bin allocated on
        # its own: some key gives a household three or four leavers.
        over = 0
        for k in range(200):
            b = LeaverAllocation([2, 2], 2, ("B", k))
            c = LeaverAllocation([2, 2], 2, ("C", k))
            over += any(b.leavers_of(h)[1] + c.leavers_of(h)[1] > 2 for h in (0, 1))
        self.assertGreater(over, 0)

    def test_one_table_fits_every_household(self):
        for seed in range(30):
            tables, _, _ = truth(seed)
            for T in tables:
                per_exit = {}
                for h in range(T.H):
                    (K, j), out = T.household(h)
                    self.assertEqual(sum(out.values()), j)
                    self.assertLessEqual(j, K)
                    for e, c in out.items():
                        per_exit[e] = per_exit.get(e, 0) + c
                self.assertEqual(per_exit, dict(T.exits))

    def test_destination_first_claim_agrees(self):
        for seed in range(10):
            T = truth(seed)[0][0]
            for e, c in T.exits:
                seen = {}
                for k in range(c):
                    h = T.household_of(e, k)
                    seen[h] = seen.get(h, 0) + 1
                for h, n in seen.items():
                    self.assertEqual(T.household(h)[1].get(e, 0), n)


class AcrossSeasons(unittest.TestCase):
    def test_resolved_household_is_consistent(self):
        for seed in range(30):
            tables, _, sizes = truth(seed)
            claimed = set()
            for h, now in enumerate(sizes):
                chain = resolve_back(tables, now, (seed, "who", h), claimed)
                self.assertIsNotNone(chain)
                size = now
                for t, idx, (K, j) in chain:      # newest first
                    self.assertEqual(K - j, size)
                    size = K
                self.assertLessEqual(sum(j for _, _, (_, j) in chain), size)

    def test_independent_indices_overcount(self):
        # The replaced rule: an index per season, chosen independently. The chain of
        # sizes breaks, and a household can lose more than it ever had.
        broke = 0
        for seed in range(30):
            tables, _, sizes = truth(seed)
            for h, now in enumerate(sizes):
                chain = [(T.household(h64("idx", seed, t, h) % T.H)[0]) for t, T in enumerate(tables)]
                size = now
                for K, j in reversed(chain):
                    broke += K - j != size
                    size = K
        self.assertGreater(broke, 0)


class HazardDates(unittest.TestCase):
    def test_partial_season_follows_the_hazard(self):
        # hT = ln 4: 75% leave over the season, 50% in its first half; uniform dates give 37.5%.
        N, T, trials = 1000, 90, 300
        h = math.log(4) / T
        for rate, expect in ((h, 0.5), (0.0, 0.375)):
            got = 0
            for k in range(trials):
                total = binomial(N, 1 - math.exp(-h * T), "exit", k)
                got += count_in(total, 0, T, 0, T // 2, ("d", k), rate)
            self.assertAlmostEqual(got / (N * trials), expect, delta=0.01)

    def test_splits_still_add_up(self):
        h = math.log(4) / 90
        for k in range(50):
            total = 37
            parts = [count_in(total, 0, 90, a, a + 15, ("s", k), h) for a in range(0, 90, 15)]
            self.assertEqual(sum(parts), total)


if __name__ == "__main__":
    unittest.main()
