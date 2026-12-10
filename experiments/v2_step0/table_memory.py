"""How much a departure table holds (OVERALL_DESIGN §6.2, §7), measured.

Run: python3 experiments/v2_step0/table_memory.py

A node's households are spread over (type x tier) cells and compositions as in OD §3.3
(12 cells, ~20 compositions each, a skewed spread). Each season every eligible member
leaves (emigrates to one of the node's destinations, or dies) at the given hazards.
A season's departure table holds:
- (cell, K, j) blocks with j >= 1: households of composition K that lost j members;
- (cell, K, 0) blocks: households that lost nobody, needed to resolve a household
  backwards (the chance it lost nobody that season);
- the exits' counts per destination bin and death.
The script counts the nonzero entries, then scales them to a world.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from keyed import binomial, h64     # noqa: E402

CELLS, COMPS = 12, 20
BYTES = 8                 # one entry: cell, composition, j (2 B) + a varint count, padded
EMIG, DEATH = 0.005, 0.005  # per eligible member per season
DESTS = 5


def composition(seed, i):
    """A household's (cell, composition, eligible members): skewed toward few shapes."""
    u = (h64("shape", seed, i) % 10**6) / 10**6
    k = int(CELLS * COMPS * u ** 3)       # a heavy head: most households in few shapes
    cell, comp = divmod(k, COMPS)
    return cell, comp, 1 + comp % 6


def season_table(seed, H, t, hazard=EMIG + DEATH):
    blocks0, blocks, exits = set(), set(), set()
    for i in range(H):
        cell, comp, m = composition(seed, i)
        j = binomial(m, hazard, "lose", seed, t, i)
        if j:
            blocks.add((cell, comp, j))
            for x in range(j):
                exits.add(h64("exit", seed, t, i, x) % (DESTS + 1))
        else:
            blocks0.add((cell, comp))
    return len(blocks), len(blocks0), len(exits)


def main():
    print(f"{'households':>10} | {'j>=1 blocks':>11} {'j=0 blocks':>10} {'exits':>5} | "
          f"{'bytes/season, full':>18} {'lossy only':>10}")
    per = {}
    for H in (50, 250, 1000, 5000, 25000):
        a = b = c = 0
        n = 8
        for t in range(n):
            x, y, z = season_table(1, H, t)
            a, b, c = a + x, b + y, c + z
        a, b, c = a / n, b / n, c / n
        per[H] = (a, b, c)
        print(f"{H:>10} | {a:>11.1f} {b:>10.1f} {c:>5.1f} | {(a + b + c) * BYTES:>18.0f} "
              f"{(a + c) * BYTES:>10.0f}")
    mig = {}
    for H in per:
        a = c = 0
        for t in range(8):
            x, _, z = season_table(1, H, t, EMIG)
            a, c = a + x, c + z
        mig[H] = (a / 8, c / 8)
    print("\nemigration only (deaths drawn in reconstruction):")
    for H, (a, c) in mig.items():
        print(f"{H:>10} | {a:>11.1f} {'-':>10} {c:>5.1f} | {'':>18} {(a + c) * BYTES:>10.0f}")
    print()
    print("A world of 5,000 nodes (5 million people), 4 seasons a year, kept for:")
    sizes = [250] * 4000 + [1000] * 800 + [5000] * 180 + [25000] * 20
    for years in (10, 60, 200):
        full = sum((sum(per[H])) * BYTES for H in sizes) * 4 * years
        lossy = sum((per[H][0] + per[H][2]) * BYTES for H in sizes) * 4 * years
        snaps = sum(per[H][1] * BYTES for H in sizes) * years      # one j=0 histogram a year
        emig = sum((mig[H][0] + mig[H][1]) * BYTES for H in sizes) * 4 * years
        print(f"  {years:>3} years: full tables {full / 1e6:6.0f} MB | lossy blocks {lossy / 1e6:5.0f} MB"
              f" (+ yearly histograms {(lossy + snaps) / 1e6:5.0f}) | emigration-only lossy blocks {emig / 1e6:5.0f} MB")


if __name__ == "__main__":
    main()
