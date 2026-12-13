"""Step-0 counterexamples (VISION §8, OVERALL_DESIGN §11 and §12.2).

Run: python3 -m unittest discover -s experiments/v2_step0 -v

Each test runs the mechanism the docs describe. Where the docs replaced an earlier rule
after a review, the test also runs that rule and shows the counterexample catches it.
"""
import os
import random
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))

from keyed import KeyedPerm, binomial, hypergeom          # noqa: E402
from mechanisms import (                                     # noqa: E402
    BinLayout, LeaverAllocation, OldPoolDraw, cell_deaths, coming_of_age, count_in,
    named_victims, old_independent_leavers, old_named_victims, old_pooled_match,
    pooled_match, reserve_after_marriages)

TRIALS = 2000


class Keyed(unittest.TestCase):
    def test_permutation_is_a_bijection(self):
        for n in (1, 2, 3, 7, 64, 100, 1000):
            p = KeyedPerm(n, "t", n)
            image = [p.perm(i) for i in range(n)]
            self.assertEqual(sorted(image), list(range(n)))
            self.assertEqual([p.inv(j) for j in image], list(range(n)))

    def test_draws_are_pure_and_unbiased(self):
        self.assertEqual(binomial(50, 0.3, "k", 1), binomial(50, 0.3, "k", 1))
        mean = sum(binomial(50, 0.3, "k", i) for i in range(TRIALS)) / TRIALS
        self.assertAlmostEqual(mean, 15, delta=0.5)
        mean = sum(hypergeom(40, 10, 8, "k", i) for i in range(TRIALS)) / TRIALS
        self.assertAlmostEqual(mean, 2, delta=0.15)


class CoupledSplit(unittest.TestCase):
    """Sampling coupling and uniform named outcomes."""

    def test_aggregate_does_not_depend_on_naming(self):
        # The cell's count is drawn before labels exist: it cannot read them.
        for date in range(200):
            d = cell_deaths(100, 0.1, "c", date)
            for named in ([], [3], list(range(50))):
                victims = named_victims(d, 100, named, "c", date)
                self.assertLessEqual(len(victims), d)
                self.assertEqual(cell_deaths(100, 0.1, "c", date), d)

    def test_named_members_die_at_the_cells_rate(self):
        n, p, named = 200, 0.05, list(range(20))
        died = sum(len(named_victims(cell_deaths(n, p, "c", t), n, named, "c", t))
                   for t in range(TRIALS))
        self.assertAlmostEqual(died / (TRIALS * len(named)), p, delta=0.01)

    def test_one_death_among_a_hundred_named_is_uniform(self):
        named = list(range(100))
        hits = [0] * 100
        for t in range(TRIALS * 5):
            for v in named_victims(1, 100, named, "c", t):
                hits[v] += 1
        self.assertEqual(sum(hits), TRIALS * 5)
        self.assertLess(max(hits), 3 * (TRIALS * 5 / 100))   # nobody singled out
        self.assertGreater(min(hits), 0)
        old = {v for t in range(200) for v in old_named_victims(1, 100, named, "c", t)}
        self.assertEqual(old, {0}, "the old id-order rule always kills the lowest id")


class DyadicDates(unittest.TestCase):
    """Whole against split seasons: a split only re-times."""

    def test_any_partition_sums_to_the_season(self):
        rnd = random.Random(1)
        for trial in range(200):
            total, days = rnd.randint(0, 60), 90
            cuts = sorted(rnd.sample(range(1, days), rnd.randint(0, 6)))
            edges = [0] + cuts + [days]
            parts = [count_in(total, 0, days, a, b, ("s", trial))
                     for a, b in zip(edges, edges[1:])]
            self.assertEqual(sum(parts), total)
            # Re-asking a sub-interval gives the same answer as its pieces.
            if len(edges) > 2:
                a, b, c = edges[0], edges[1], edges[2]
                key = ("s", trial)
                self.assertEqual(count_in(total, 0, days, a, c, key),
                                 count_in(total, 0, days, a, b, key)
                                 + count_in(total, 0, days, b, c, key))

    def test_dates_are_spread_evenly(self):
        first_half = sum(count_in(40, 0, 90, 0, 45, ("u", t)) for t in range(TRIALS))
        self.assertAlmostEqual(first_half / TRIALS, 20, delta=0.5)


class KinAllocation(unittest.TestCase):
    """Review 5, finding 1: per-household draws must form one allocation."""

    def test_two_households_one_migrant(self):
        new = {}
        old = {}
        for t in range(TRIALS):
            a = LeaverAllocation([1, 1], 1, ("bin", t))
            got = (a.leavers_of(0)[1], a.leavers_of(1)[1])
            new[got] = new.get(got, 0) + 1
            o = tuple(old_independent_leavers(2, 1, ("bin", t)))
            old[o] = old.get(o, 0) + 1
        self.assertEqual(set(new), {(1, 0), (0, 1)})
        self.assertAlmostEqual(new[(1, 0)] / TRIALS, 0.5, delta=0.05)
        # The old rule loses the migrant or doubles them about half the time.
        self.assertAlmostEqual((old.get((0, 0), 0) + old.get((1, 1), 0)) / TRIALS,
                               0.5, delta=0.05)

    def test_every_household_resolved(self):
        rnd = random.Random(2)
        for trial in range(200):
            caps = [rnd.randint(0, 4) for _ in range(rnd.randint(1, 40))]
            L = rnd.randint(0, sum(caps))
            a = LeaverAllocation(caps, L, ("bin", trial))
            counts, pos = [], 0
            for h, cap in enumerate(caps):
                first, k = a.leavers_of(h)
                self.assertEqual(first, pos)      # consecutive, in household order
                self.assertLessEqual(k, cap)       # never over capacity
                for q in range(first, first + k):
                    self.assertEqual(a.household_of(q), h)
                counts.append(k)
                pos += k
            self.assertEqual(sum(counts), L)       # every leaver, exactly once

    def test_two_from_one_household_in_one_season(self):
        seen = 0
        for t in range(TRIALS):
            a = LeaverAllocation([3, 1, 1], 3, ("bin", t))
            seen += a.leavers_of(0)[1] >= 2
        self.assertGreater(seen, 0)

    def test_marginal_is_the_exchangeable_one(self):
        caps = [4, 1, 2, 3]
        L, C = 5, sum(caps)
        means = [0.0] * len(caps)
        for t in range(TRIALS):
            a = LeaverAllocation(caps, L, ("m", t))
            for h in range(len(caps)):
                means[h] += a.leavers_of(h)[1] / TRIALS
        for h, c in enumerate(caps):
            self.assertAlmostEqual(means[h], L * c / C, delta=0.1)


class Layout(unittest.TestCase):
    """Scarce fates across lanes; claims never move another slot's assignment."""

    def test_claims_never_move_other_slots(self):
        rnd = random.Random(3)
        for trial in range(100):
            blocks = [("dead1", rnd.randint(0, 5)), ("onward", rnd.randint(0, 5)),
                      ("alive", rnd.randint(1, 8))]
            n = sum(c for _, c in blocks)
            base = BinLayout(n, blocks, ("b", trial))
            before = {s: base.label_of(s) for s in range(n)}
            for order in range(3):
                lay = BinLayout(n, blocks, ("b", trial))
                slots = list(range(n))
                rnd.shuffle(slots)
                for s in slots[: rnd.randint(0, n)]:
                    self.assertEqual(lay.claim(s), before[s])
                for s in range(n):
                    self.assertEqual(lay.label_of(s), before[s])

    def test_scarce_fate_either_lane_first(self):
        # Slot 0 in the observational lane, slot 1 in the causal lane.
        old_differs = False
        for t in range(200):
            a = BinLayout(2, [("dead", 1), ("alive", 1)], ("s", t))
            obs_first = (a.claim(0), a.claim(1))
            b = BinLayout(2, [("dead", 1), ("alive", 1)], ("s", t))
            causal = b.claim(1)
            self.assertEqual((b.claim(0), causal), obs_first)
            o1 = OldPoolDraw({"dead": 1, "alive": 1})
            x = (o1.claim(0, t), o1.claim(1, t))
            o2 = OldPoolDraw({"dead": 1, "alive": 1})
            y1 = o2.claim(1, t)
            y = (o2.claim(0, t), y1)
            old_differs |= x != y
        self.assertTrue(old_differs, "the old shrinking-pool draw depends on claim order")

    def test_history_stays_put(self):
        for t in range(100):
            lay = BinLayout(10, [("dead1", 3), ("alive", 7)], ("h", t))
            lay.claim(t % 10)
            before = {s: lay.label_of(s) for s in range(10)}
            lay.add_event("dead2", "alive")
            after = {s: lay.label_of(s) for s in range(10)}
            changed = [s for s in range(10) if before[s] != after[s]]
            self.assertEqual(len(changed), 1)
            self.assertEqual((before[changed[0]], after[changed[0]]), ("alive", "dead2"))


class PooledChronology(unittest.TestCase):
    """Review 5, finding 2: a pool must not let anyone leave before arriving."""

    def test_onward_move_takes_the_earlier_arrival(self):
        arrivals = [(0, 1), (1, 20)]
        fates = [(5, "onward")]
        old_wrong = False
        for t in range(200):
            m = pooled_match(arrivals, fates, ("p", t))
            self.assertEqual(m, {0: (5, "onward")})
            # Claim order: claim slot 1 (alive) first, then slot 0.
            m2 = pooled_match(arrivals, fates, ("p", t), claimed={0: (5, "onward")})
            self.assertEqual(m2, m)
            old_wrong |= old_pooled_match(arrivals, fates, ("p", t)).get(1) is not None
        self.assertTrue(old_wrong, "the old date-blind pool can pin year 5 on year 20")

    def test_random_pools_stay_chronological_and_claim_stable(self):
        rnd = random.Random(4)
        for trial in range(100):
            arrivals = [(s, rnd.randint(0, 30)) for s in range(rnd.randint(1, 20))]
            k = rnd.randint(0, len(arrivals))
            dates = sorted(a for _, a in arrivals)
            fates = [(dates[i] + rnd.randint(0, 10), rnd.choice(["dead", "onward"]))
                     for i in range(k)]
            base = pooled_match(arrivals, fates, ("r", trial))
            arrived = dict(arrivals)
            for slot, (when, _) in base.items():
                self.assertLessEqual(arrived[slot], when)
            claimed = {}
            for slot in rnd.sample([s for s, _ in arrivals], len(arrivals) // 2):
                now = pooled_match(arrivals, fates, ("r", trial), claimed=claimed)
                self.assertEqual(now.get(slot), base.get(slot))
                if slot in now:
                    claimed[slot] = now[slot]


class ObservedHouseholds(unittest.TestCase):
    """Observed households before ageing: facts are never contradicted; clamps counted."""

    def test_reviewers_example(self):
        houses = [[14, 14], [1, 2]]
        clamps = 0
        for t in range(TRIALS):
            count, clamped = coming_of_age(houses, observed=[0, 1], key=t)
            self.assertEqual(count, 1)               # exactly what the facts say
            clamps += clamped
            unobs, c2 = coming_of_age(houses, observed=[], key=t)
            self.assertFalse(c2)                     # no facts, no clamp
        self.assertGreater(clamps, 0, "the exchangeable draw does contradict the facts")
        print(f"\n  clamp rate, two households both observed: {clamps / TRIALS:.2f}")

    def test_dense_observation_clamp_rate(self):
        rnd = random.Random(5)
        clamps = total = 0
        for t in range(TRIALS):
            houses = [[rnd.choice([1, 5, 13, 14]), rnd.choice([1, 5, 13, 14])]
                      for _ in range(20)]
            observed = rnd.sample(range(20), 15)
            count, clamped = coming_of_age(houses, observed, key=t)
            truth = sum(1 for h in houses if h.count(14) == 2)
            forced = sum(1 for i in observed if houses[i].count(14) == 2)
            self.assertGreaterEqual(count, forced)
            clamps += clamped
            total += 1
        print(f"\n  clamp rate, 15 of 20 households observed: {clamps / total:.2f}")


class Reserve(unittest.TestCase):
    """Review 4, finding 1: observation must not move the causal reserve."""

    def test_cross_marriage_with_a_named_partner(self):
        old_moved = False
        for t in range(200):
            free = reserve_after_marriages(10, 90, set(), 12, t, rule="new")
            named = reserve_after_marriages(10, 90, set(range(0, 90, 3)), 12, t, rule="new")
            self.assertEqual(free, named)
            o1 = reserve_after_marriages(10, 90, set(), 12, t, rule="old")
            o2 = reserve_after_marriages(10, 90, set(range(0, 90, 3)), 12, t, rule="old")
            old_moved |= o1 != o2
        self.assertTrue(old_moved, "the old 1/2 rule with forcing lets naming move the reserve")

    def test_share_is_held(self):
        for t in range(50):
            trace = reserve_after_marriages(10, 90, set(), 40, t, rule="new")
            self.assertGreater(trace[-1], 0)


if __name__ == "__main__":
    unittest.main()
