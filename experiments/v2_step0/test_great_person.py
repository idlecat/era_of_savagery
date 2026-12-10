"""Great Person exhaustion, hand-built (VISION §5, §8; OVERALL_DESIGN §6.4, §11).

The same event with no picks, one pick and every eligible non-reserve member named must
give the same person, and so must its fallback when the reserve has no eligible member.
Run: python3 -m unittest discover -s experiments/v2_step0 -v
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from mechanisms import great_person_draw                          # noqa: E402
from settlement import CLASSES, Settlement                        # noqa: E402

# A hand-built cell: (reserve, age, origin) -> members. The event wants ages 30-45.
CELL = {(False, 25, "native"): 6, (False, 35, "native"): 9, (False, 40, "from-B"): 4,
        (True, 35, "native"): 1, (True, 42, "from-B"): 1}
NO_ELIGIBLE = {(False, 25, "native"): 6, (False, 35, "native"): 9, (False, 40, "from-B"): 4,
               (True, 22, "native"): 1, (True, 60, "from-B"): 1, (True, 27, "from-B"): 1}
EMPTY = {(False, 35, "native"): 9, (False, 40, "from-B"): 4}
AGES = (30, 45)


def schedules(cell):
    """Picks name non-reserve members only: nobody, one, every eligible one, everyone."""
    out = {"none": {}}
    for (r, a, o), n in sorted(cell.items()):
        if not r and AGES[0] <= a <= AGES[1]:
            out["one"] = {(a, o): 1}
            break
    out["all eligible"] = {(a, o): n for (r, a, o), n in cell.items()
                           if not r and AGES[0] <= a <= AGES[1]}
    out["everyone"] = {(a, o): n for (r, a, o), n in cell.items() if not r}
    return out


def draws(cell, rule="reserve", fallback="nearest", events=200):
    return {name: [great_person_draw(cell, named, AGES, ("event", e), fallback, rule)
                   for e in range(events)]
            for name, named in schedules(cell).items()}


class Exhaustion(unittest.TestCase):
    def same_everywhere(self, got):
        first = next(iter(got.values()))
        for name, g in got.items():
            self.assertEqual(g, first, name)
        return first

    def test_reserve_eligible(self):
        got = self.same_everywhere(draws(CELL))
        self.assertTrue(all(how == "eligible" and p[0] in (35, 42) for p, how in got))

    def test_no_eligible_in_reserve_nearest(self):
        got = self.same_everywhere(draws(NO_ELIGIBLE))
        # 27 is 3 from the range, 60 is 15 and 22 is 8: the nearest age is 27
        self.assertEqual({p for p, _ in got}, {(27, "from-B")})
        self.assertEqual({how for _, how in got}, {"nearest age"})

    def test_no_eligible_in_reserve_none(self):
        got = self.same_everywhere(draws(NO_ELIGIBLE, fallback="none"))
        self.assertEqual(set(got), {(None, "no eligible member")})   # logged, everywhere

    def test_empty_reserve(self):
        got = self.same_everywhere(draws(EMPTY))
        self.assertEqual(set(got), {(None, "pool empty")})

    def test_anonymous_pool_depends_on_picks(self):
        """The rejected sketch, from before the reserve: draw from the eligible members
        nobody named, nearest age when all are named. Picks change the person, and with
        every eligible member named the fallback lands on another age altogether."""
        old = {}
        for (r, a, o), n in CELL.items():                       # no reserve label yet
            old[(False, a, o)] = old.get((False, a, o), 0) + n
        got = draws(old, rule="anonymous")
        self.assertNotEqual(got["none"], got["one"])
        self.assertEqual({p for p, _ in got["all eligible"]}, {(25, "native")})
        self.assertEqual(set(got["everyone"]), {(None, "pool empty")})


class InTheSettlement(unittest.TestCase):
    """The combined settlement: naming every non-reserve household never names anyone in
    the reserve, so its Great Persons (drawn before any clamp) are those of the unobserved
    run, and an empty reserve gives none in every schedule."""

    def test_every_household_named(self):
        for seed in range(20):
            plain, full = Settlement(seed), Settlement(seed)
            full.pick_households(10**6, "all")                   # more than there are
            self.assertEqual(len(full.named), sum(full.H[0].values()))
            self.assertEqual(full.AD[1], plain.AD[1])
            self.assertEqual(full.H[1], plain.H[1])
            for e in range(50):
                self.assertEqual(full.great_person(e), plain.great_person(e))

    def test_reserve_without_adults(self):
        st = Settlement(3)
        st.pick_households(10**6, "all")
        st.AD[1] = {K: {} for K in CLASSES}     # hand-built: nobody in the reserve
        self.assertIsNone(st.great_person(0))


if __name__ == "__main__":
    unittest.main()
