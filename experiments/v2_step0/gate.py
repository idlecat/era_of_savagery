"""The observation-effect gate (VISION §8) on the combined settlement.

Run: python3 experiments/v2_step0/gate.py [seeds] [--polity]   (default 1600; ~1 min on 10 cores, ~4 with --polity)

For each seed, the same settlement runs unobserved, with ordinary observation (10% of
households named at the start) and with dense observation (75%), each with and without
a shock (a bad harvest doubling deaths and tripling emigration for a year). It reports:
- the contract checks: aggregates and Great Persons identical until the first clamp;
- clamp rate and correction size;
- the gate: the observed-minus-unobserved difference in the shock effect on cumulative
  deaths and out-migration per initial resident, against one third of the behaviour
  gate's tolerance function, and the same for the no-shock runs against a third of the
  absolute floor. Pass, fail or inconclusive by the 95% interval.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import settlement as S          # noqa: E402
from settlement import run      # noqa: E402

LEVELS = {"none": 0.0, "ordinary": 0.10, "dense": 0.75}
FLOOR = 0.01            # the behaviour gate's absolute floor: 1 pp per initial resident
REL = 0.15              # the behaviour gate's 15% of the reference effect
NEAR_ZERO = 0.02        # below 2% of residents, the floor applies


def outcomes(st):
    n = st.initial_residents
    deaths = sum(a["deaths"] for a in st.log) / n
    out = sum(a["emigrants"] + a["orphans"] for a in st.log) / n
    return {"deaths": deaths, "out-migration": out}


def first_divergence(a, b):
    for i, (x, y) in enumerate(zip(a.log, b.log)):
        if x != y:
            return i
    return None


def first_clamp(st):
    return st.clamps[0][0] if st.clamps else None


def mean_se(xs):
    m = sum(xs) / len(xs)
    v = sum((x - m) ** 2 for x in xs) / (len(xs) - 1)
    return m, math.sqrt(v / len(xs))


def verdict(m, se, tol):
    lo, hi = m - 1.96 * se, m + 1.96 * se
    if -tol < lo and hi < tol:
        return "pass"
    if lo > tol or hi < -tol:
        return "FAIL"
    return "inconclusive"


class Run:
    """What the gate keeps of one run (picklable, small)."""
    def __init__(self, st):
        self.log, self.greats, self.clamps = st.log, st.greats, st.clamps
        self.out = outcomes(st)
        h1 = sum(st.H[1].values())
        self.reserve = h1 / (h1 + sum(st.H[0].values()))
        self.polity = getattr(st, "polity_reserve", None)


def _seed_runs(args):
    seed, polity = args
    if polity:
        S.RESERVE = "polity"
    play = S.run_polity if polity else run
    return {(level, shock): Run(play(seed, observe=share, shock=shock))
            for level, share in LEVELS.items() for shock in (False, True)}


def main(seeds=1600, jobs=None, polity=False):
    from multiprocessing import Pool
    with Pool(jobs or os.cpu_count()) as pool:
        per_seed = pool.map(_seed_runs, [(sd, polity) for sd in range(seeds)])
    runs = {(seed, level, shock): r for seed, d in enumerate(per_seed)
            for (level, shock), r in d.items()}
    contract_breaks = []
    clamp_stats = {k: [0, 0, 0] for k in LEVELS}     # clamps, correction, named-seasons
    for seed in range(seeds):
        for level, share in LEVELS.items():
            for shock in (False, True):
                st = runs[seed, level, shock]
                c = clamp_stats[level]
                c[0] += len(st.clamps)
                c[1] += sum(x[2] for x in st.clamps)
                c[2] += round(share * 200) * len(st.log)
        for level in ("ordinary", "dense"):
            for shock in (False, True):
                base, obs = runs[seed, "none", shock], runs[seed, level, shock]
                div, clamp = first_divergence(base, obs), first_clamp(obs)
                if div is not None and (clamp is None or div < clamp):
                    contract_breaks.append(("aggregates", seed, level, shock, div, clamp))
                gb, go = dict(base.greats), dict(obs.greats)       # by event id
                for ev in sorted(set(gb) | set(go)):
                    if gb.get(ev) != go.get(ev) and (clamp is None or ev < clamp):
                        contract_breaks.append(("great person", seed, level, shock, ev, clamp))

    print(f"seeds: {seeds}, 10 years each, 6 runs per seed"
          + (", settlement 0 of a 4-settlement polity sharing the reserve controller" if polity else "") + "\n")
    for level in LEVELS:
        sh = [runs[sd, level, True].reserve for sd in range(seeds)]
        print(f"  reserve share at year 10, {level:9s}: settlement {sum(sh) / seeds:.3f}"
              + (f", polity {sum(runs[sd, level, True].polity for sd in range(seeds)) / seeds:.3f}" if polity else ""))
    print()
    print("Contract: aggregates and Great Persons identical until the first clamp")
    print(f"  breaks: {len(contract_breaks)}" + ("" if not contract_breaks else f"  {contract_breaks[:5]}"))
    print("\nClamps")
    for level in ("ordinary", "dense"):
        n, corr, named_seasons = clamp_stats[level]
        print(f"  {level:9s} per run: {n / (2 * seeds):5.1f}   per named household-season: "
              f"{n / max(named_seasons, 1):.4f}   mean correction: {corr / max(n, 1):.2f} households")
    for level in ("ordinary", "dense"):
        firsts = [first_clamp(runs[s, level, False]) for s in range(seeds)]
        got = [f for f in firsts if f is not None]
        print(f"  {level:9s} first clamp: in {len(got)}/{seeds} runs, median season "
              f"{sorted(got)[len(got) // 2] if got else '-'}")
    print("\nGate (observed minus unobserved, per initial resident; tolerance = 1/3 of the behaviour gate's)")
    for outcome in ("deaths", "out-migration"):
        ref = [runs[s, "none", True].out[outcome] - runs[s, "none", False].out[outcome]
               for s in range(seeds)]
        ref_m, _ = mean_se(ref)
        tol = (REL * abs(ref_m) if abs(ref_m) >= NEAR_ZERO else FLOOR) / 3
        print(f"  {outcome}: reference shock effect {ref_m * 100:+.2f} pp; tolerance ±{tol * 100:.2f} pp")
        for level in ("ordinary", "dense"):
            eff = [runs[s, level, True].out[outcome] - runs[s, level, False].out[outcome]
                   for s in range(seeds)]
            d = [e - r for e, r in zip(eff, ref)]
            m, se = mean_se(d)
            ctrl = [runs[s, level, False].out[outcome] - runs[s, "none", False].out[outcome]
                    for s in range(seeds)]
            cm, cse = mean_se(ctrl)
            print(f"    {level:9s} shock effect diff {m * 100:+.3f} ± {1.96 * se * 100:.3f} pp -> "
                  f"{verdict(m, se, tol):12s} no-shock diff {cm * 100:+.3f} ± {1.96 * cse * 100:.3f} pp -> "
                  f"{verdict(cm, cse, FLOOR / 3)}")
    print("\nGreat Persons, by event id (after the first clamp they agree only in distribution)")
    for level in ("ordinary", "dense"):
        changed = missing = added = same = 0
        for seed in range(seeds):
            for shock in (False, True):
                gb = {e: g for e, g in runs[seed, "none", shock].greats if g}
                go = {e: g for e, g in runs[seed, level, shock].greats if g}
                for ev in set(gb) | set(go):
                    if ev not in go:
                        missing += 1
                    elif ev not in gb:
                        added += 1
                    elif gb[ev] != go[ev]:
                        changed += 1
                    else:
                        same += 1
        n = changed + missing + added + same
        print(f"  {level:9s} events {n}: same {same / n:.2f}, changed {changed / n:.2f}, "
              f"missing {missing}, added {added}  (reported, not gated)")
    print("  attribute shares (gated: observed minus unobserved, tolerance 1/3 of 15% of the unobserved share)")
    for name, test in GP_ATTRS:
        def share(level, seed):
            g = [x for sh in (False, True) for _, x in runs[seed, level, sh].greats if x]
            return sum(map(test, g)) / len(g)
        base = sum(share("none", sd) for sd in range(seeds)) / seeds
        tol = REL * base / 3
        for level in ("ordinary", "dense"):
            m, se = mean_se([share(level, sd) - share("none", sd) for sd in range(seeds)])
            print(f"    {name:14s} {level:9s} base {base:.3f}: {m * 100:+.2f} ± {1.96 * se * 100:.2f} pp, "
                  f"tolerance ±{tol * 100:.2f} pp -> {verdict(m, se, tol)}")
    return contract_breaks


GP_ATTRS = [("native origin", lambda x: x.endswith("|native")),
            ("two adults", lambda x: x.startswith("(2,")),
            ("with children", lambda x: not x.split("|")[0].endswith(" 0)"))]


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    main(int(args[0]) if args else 1600, polity="--polity" in sys.argv)
