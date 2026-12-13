"""Kin allocation across a merge (OVERALL_DESIGN §6.2, §6.5, §11; VISION §8 merge test).

A year's four seasons of departure tables merge into one bin. Claims are made before and
after the merge, from the destination (a slot) and from the origin (a household now);
afterwards every household of the origin is resolved. The pass condition is consistency:
claimed slots keep their household, every leaver is claimed exactly once, no household
loses more than it had, a claim after the merge is dated where its household lost it.
Run: python3 -m unittest discover -s experiments/v2_step0 -v
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from keyed import h64                                              # noqa: E402
from mechanisms import MergedBin, resolve_chain, summed_table      # noqa: E402
from test_departures import truth                                  # noqa: E402

SEEDS = 40


def world(seed):
    tables, hist, now = truth(seed, H=40, seasons=4)
    return tables, hist, now, {e: MergedBin(tables, e) for e, _ in tables[0].exits}


def claim_some(seed, tables, now, bins, claimed, before, forward=True):
    """Destination claims on a few slots of every exit, then a few households met now.
    `before`: claims made on the season bins (ids (t, k)) rather than the merged ones."""
    out, missing = [], 0
    for e, b in sorted(bins.items()):
        for s in range(sum(b.count)):
            if h64("claim?", seed, e, s, before) % 5:
                continue
            t, k = b.locate(s)
            h = tables[t].household_of(e, k) if before else b.household_of(s)[1]
            if (t, h) in claimed:
                continue                 # a sibling's household, already resolved
            chain = resolve_chain(tables, now, (t, h), (seed, e, s), claimed, forward)
            missing += chain is None
            out.append(chain)
    for i in range(len(now)):
        if h64("now?", seed, i, before) % 6 == 0 and ("now", i) not in claimed:
            chain = resolve_chain(tables, now, ("now", i), (seed, "now", i), claimed)
            missing += chain is None
            out.append(chain)
    return out, missing


def resolve_all(seed, tables, now, claimed):
    out, missing = [], 0
    for i in range(len(now)):
        if ("now", i) not in claimed:
            chain = resolve_chain(tables, now, ("now", i), (seed, "rest", i), claimed)
            missing += chain is None
            out.append(chain)
    return out, missing


class SlotsSurviveTheMerge(unittest.TestCase):
    def test_same_household_before_and_after(self):
        for seed in range(SEEDS):
            tables, _, _, bins = world(seed)
            for e, b in bins.items():
                for t, T in enumerate(tables):
                    for k in range(b.count[t]):
                        self.assertEqual(b.household_of(b.slot(t, k)),
                                         (t, T.household_of(e, k)))


class EveryHouseholdAcrossTheMerge(unittest.TestCase):
    """Half the claims before the merge, half after, then every household resolved."""

    def run_world(self, seed, forward=True):
        tables, _, now, bins = world(seed)
        claimed = set()
        a, m1 = claim_some(seed, tables, now, bins, claimed, True, forward)
        b, m2 = claim_some(seed, tables, now, bins, claimed, False, forward)
        c, m3 = resolve_all(seed, tables, now, claimed)
        return tables, now, [x for x in a + b + c if x], m1 + m2 + m3

    def test_all_resolved_and_exact(self):
        for seed in range(SEEDS):
            tables, now, chains, missing = self.run_world(seed)
            self.assertEqual(missing, 0, seed)
            whole = [c for c in chains if "now" in c and all(t in c for t in range(4))]
            self.assertEqual(len(whole), len(now))                    # every household
            for t, T in enumerate(tables):
                used = sorted(c[t][0] for c in whole)
                self.assertEqual(used, list(range(T.H)))             # each index once
                per_exit = {}
                for c in whole:
                    for e, n in T.household(c[t][0])[1].items():
                        per_exit[e] = per_exit.get(e, 0) + n
                self.assertEqual(per_exit, dict(T.exits))            # leavers exactly
            for c in whole:
                size = now[c["now"]]
                for t in range(3, -1, -1):                            # newest first
                    h, K, j = c[t]
                    self.assertEqual(K - j, size)                     # never over capacity
                    size = K

    def test_backward_only_claims_exhaust(self):
        """The rule as first written: a destination claim resolves its household only
        back from the slot's season. Its later seasons stay unclaimed, the counts of
        each size no longer balance, and households met later find no index."""
        missing = sum(self.run_world(seed, forward=False)[3] for seed in range(SEEDS))
        self.assertGreater(missing, 0)


class SummedMerge(unittest.TestCase):
    def test_adding_capacities_loses_leavers(self):
        """The rejected merge: one table of the seasons' sums. A household now takes one
        index in it, so it inherits one season's leavers; with every household resolved,
        three quarters of the year's leavers belong to nobody."""
        share = []
        for seed in range(SEEDS):
            tables, _, now, _ = world(seed)
            year = summed_table(tables, (seed, "year"))
            got = sum(year.household(h64("idx", seed, i) % year.H)[0][1] for i in range(len(now)))
            share.append(got / year.L)
        self.assertLess(sum(share) / len(share), 0.4)


class ClaimDateAfterMerge(unittest.TestCase):
    def test_date_in_its_own_season(self):
        wrong = {"season": 0, "bin": 0}
        n = 0
        for seed in range(SEEDS):
            tables, _, _, bins = world(seed)
            for e, b in bins.items():
                for s in range(sum(b.count)):
                    t, _ = b.household_of(s)
                    n += 1
                    for rule in wrong:
                        wrong[rule] += b.date(s, (seed, "d"), rule) // 90 != t
        self.assertEqual(wrong["season"], 0)
        self.assertGreater(wrong["bin"] / n, 0.6)   # ~3/4 contradict the household's season


if __name__ == "__main__":
    unittest.main()
