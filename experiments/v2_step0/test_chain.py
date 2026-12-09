"""Migration chains (chain.py): one person id along A -> B -> C, through pools.

Run: python3 -m unittest discover -s experiments/v2_step0 -v
"""
import copy
import os
import sys
import unittest
from collections import Counter

sys.path.insert(0, os.path.dirname(__file__))
import chain as C      # noqa: E402


def history(seed, named=0):
    w = C.World(seed)
    pids = [w.name_native("A", i) for i in range(named)]
    for _ in range(12):
        w.step()
    w.pool("B", 6)            # B's arrivals before season 6 become one pool
    for _ in range(8):
        w.step()
    return w, pids


def chains(w, limit=None):
    """Living slots with at least one hop back: (group, slot, first step back)."""
    out = []
    for p in w.places:
        for g in w.groups[p]:
            for s in range(g.n):
                if g.fate_of(s) == "alive":
                    st = w.back(g, s)
                    if st:
                        G, x = st
                        if isinstance(G, C.Pool):
                            G, x = G.arrivals[x]
                        out.append((g, s, G, x))
    return out[:limit] if limit else out


class Modes(unittest.TestCase):
    def tearDown(self):
        C.CLAIM, C.ID, C.POOL_MATCH = "chain", "root", "dated"


class ChainIdentity(Modes):
    def _order(self, seed):
        w0, _ = history(seed)
        bad = 0
        for g, s, G, x in chains(w0, 6):
            got = []
            for end_first in (True, False):
                w = copy.deepcopy(w0)
                end, start = (w.bins[g.key], s), (w.bins[G.key], x)
                if end_first:
                    a = w.expose(*end); b = w.expose(*start)
                else:
                    b = w.expose(*start); a = w.expose(*end)
                got.append((a, b))
            bad += got[0] != got[1] or got[0][0] != got[0][1]
        return bad

    def test_either_end_first_one_person(self):
        for seed in range(10):
            self.assertEqual(self._order(seed), 0, seed)

    def test_back_only_claims_break(self):
        C.CLAIM = "back"
        broke = 0
        for seed in range(10):
            try:
                broke += self._order(seed) > 0
            except (IndexError, ValueError):
                broke += 1
        self.assertGreater(broke, 0)

    def test_exposure_never_changes_others(self):
        for seed in range(10):
            w, _ = history(seed)
            before = sorted(w.living_ids())
            for g, s, G, x in chains(w)[::3]:
                w.expose(G, x)            # someone seen in the past, mid-chain
            self.assertEqual(sorted(w.living_ids()), before, seed)

    def test_exposure_is_the_dry_root(self):
        for seed in range(5):
            w, _ = history(seed)
            for p in w.places:
                for g in w.groups[p]:
                    for s in range(g.n):
                        if g.fate_of(s) == "alive":
                            self.assertEqual(w._dry_root(g, s), w.expose(g, s))

    def test_movement_ids_split_people(self):
        C.ID = "movement"
        w, _ = history(1)
        g, s, G, x = chains(w, 1)[0]
        self.assertNotEqual(w.expose(G, x), w.expose(g, s))


class NamedBeforeLeaving(Modes):
    def test_one_place_one_id_and_returns(self):
        returned = 0
        for seed in range(10):
            w, pids = history(seed, named=20)
            c = Counter(w.living_ids())
            self.assertTrue(all(v == 1 for v in c.values()))
            for p in pids:
                if p in w.named_natives["A"]:
                    continue
                where = [g.key for q in w.places for g in w.groups[q]
                         for sl, pp in g.pid.items() if pp == p and g.fate_of(sl) == "alive"]
                where += [pl.key for q in w.places for pl in w.pools[q]
                          for i, pp in pl.pid.items() if pp == p and pl.claimed.get(i) is None]
                self.assertLessEqual(len(where), 1)
                returned += bool(where) and where[0][1] == "A"
        self.assertGreater(returned, 0)     # the case was exercised


class PooledChronology(Modes):
    def _failures(self):
        bad = 0
        for seed in range(10):
            w, _ = history(seed)
            for g, s, _, _ in chains(w):
                try:
                    bad += not w.chronology(g, s)
                except AssertionError:
                    bad += 1
        return bad

    def test_dated_pool_never_moves_before_arriving(self):
        self.assertEqual(self._failures(), 0)

    def test_undated_pool_does(self):
        C.POOL_MATCH = "undated"
        self.assertGreater(self._failures(), 0)


if __name__ == "__main__":
    unittest.main()
