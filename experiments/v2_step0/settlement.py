"""One settlement's coarse books over time, with every step-0 mechanism together.

This is a toy rule set, not a calibrated one. Its point is the bookkeeping: households
by composition and reserve label, adults by origin group, children by single year of
age, attached (named) households inside those counts, and the two-stage household
events with the clamp (VISION §3, OVERALL_DESIGN §5.3). Every season it checks the
invariants of OVERALL_DESIGN §11 and records the aggregates, so runs that differ only
in observation can be compared.

Labels: `r` is the household's reserve label (1 = causal reserve, never named);
`o` is an adult's origin group ("native" or an arrival bin); children are native.
A household class K is (adults, children), adults 1..2, children 0..3.
"""
from bisect import bisect_right

from keyed import KeyedPerm, binomial, hypergeom, h64

CLASSES = [(a, c) for a in (1, 2) for c in range(4)]
SEASONS_PER_YEAR = 4
COME_OF_AGE = 15
PICKS = "attach"      # or "detach": the replaced rule, named people outside the hazards
RESERVE = "recruit"   # or "reserve-born": only reserve-born households stay in it;
                      # "polity": recruited across a polity's settlements (Polity)
CLAMP = "minimal"     # or "redraw": re-place the whole anonymous remainder


class Rules:
    """A toy rule file. Hazards per season; the context is the dependency ratio."""
    adult_death = 0.006
    child_death = {0: 0.02}           # by age; others use child_death_other
    child_death_other = 0.003
    birth = 0.07                      # per eligible couple-household per season
    marriage = 0.08                   # per pair of singles per season
    cross_marriage = 0.02             # per single of the smaller label per season
    emigrate = 0.01                   # per single adult per season
    arrivals_per_season = 2
    reserve_share = 0.05
    dep_effect = 0.5                  # how much the dependency ratio raises hazards
    shock_seasons = range(8, 12)
    shock_death = 2.0
    shock_emigrate = 3.0


def keyed_hits(slots_per_owner, hits, key):
    """Place `hits` among owners' slots without replacement, keyed. Returns hits per owner."""
    total = sum(slots_per_owner)
    assert 0 <= hits <= total, (hits, total)
    out = [0] * len(slots_per_owner)
    if hits == 0:
        return out
    pre = []
    acc = 0
    for s in slots_per_owner:
        acc += s
        pre.append(acc)
    perm = KeyedPerm(total, "hits", key)
    for j in range(hits):
        slot = perm.inv(j)
        out[bisect_right(pre, slot)] += 1
    return out


def multi_hypergeom(counts, draws, key):
    """Split `draws` over categories {name: count} without replacement, keyed."""
    out = {}
    left_total = sum(counts.values())
    left = draws
    for i, name in enumerate(sorted(counts)):
        n = counts[name]
        k = hypergeom(left_total, n, left, "mh", key, i)
        out[name] = k
        left_total -= n
        left -= k
    assert left == 0
    return out


class Settlement:
    def __init__(self, seed, rules=Rules, n_households=200, n_reserve=10):
        self.seed = seed
        self.R = rules
        self.H = {r: {K: 0 for K in CLASSES} for r in (0, 1)}
        self.AD = {r: {K: {} for K in CLASSES} for r in (0, 1)}
        self.CH = {r: [0] * COME_OF_AGE for r in (0, 1)}
        self.named = {}          # hid -> {"K", "adults": [(pid, o)], "children": [(pid, age)]}
        self.facts = []          # (season, kind, pid)
        self.dead = set()
        self.ledger = {}         # origin group -> {"arrived", "died", "left"}
        self.clamps = []         # (season, event, correction)
        self.log = []            # per-season aggregates
        self.season = 0
        for r, n in ((0, n_households), (1, n_reserve)):
            for i in range(n):
                K = CLASSES[h64("init-K", seed, r, i) % len(CLASSES)]
                self.H[r][K] += 1
                for j in range(K[0]):
                    o = "native" if h64("init-o", seed, r, i, j) % 10 else "bin-0"
                    self._add_adults(r, K, o, 1)
                    if o != "native":
                        self._ledger(o)["arrived"] += 1
                for j in range(K[1]):
                    self.CH[r][h64("init-age", seed, r, i, j) % COME_OF_AGE] += 1
        self.initial_residents = self.population()
        self.check()

    # ------------------------------------------------------------- bookkeeping
    def _ledger(self, o):
        return self.ledger.setdefault(o, {"arrived": 0, "died": 0, "left": 0})

    def _add_adults(self, r, K, o, n):
        d = self.AD[r][K]
        d[o] = d.get(o, 0) + n
        assert d[o] >= 0, (r, K, o, d[o])
        if d[o] == 0:
            del d[o]

    def population(self):
        return (sum(sum(d.values()) for r in (0, 1) for d in self.AD[r].values())
                + sum(sum(self.CH[r]) for r in (0, 1)))

    def _named_in(self, K):
        return [h for h, x in self.named.items() if x["K"] == K]

    def _named_adults(self, K, o):
        return [(h, p) for h, x in self.named.items() if x["K"] == K
                for p, oo in x["adults"] if oo == o]

    def _named_children(self, age):
        return [(h, p) for h, x in self.named.items() for p, a in x["children"] if a == age]

    def check(self):
        """OVERALL_DESIGN §11 invariants, for this toy."""
        for r in (0, 1):
            for K in CLASSES:
                assert sum(self.AD[r][K].values()) == K[0] * self.H[r][K], (r, K)
                assert all(v > 0 for v in self.AD[r][K].values())
            assert sum(self.CH[r]) == sum(K[1] * self.H[r][K] for K in CLASSES), r
            assert min(self.CH[r]) >= 0
        for o, g in self.ledger.items():
            live = sum(self.AD[r][K].get(o, 0) for r in (0, 1) for K in CLASSES)
            assert live == g["arrived"] - g["died"] - g["left"], (o, live, g)
        for K in CLASSES:
            assert len(self._named_in(K)) <= self.H[0][K], K
            for o in {oo for x in self.named.values() for _, oo in x["adults"]}:
                assert len(self._named_adults(K, o)) <= self.AD[0][K].get(o, 0), (K, o)
        for age in range(COME_OF_AGE):
            assert len(self._named_children(age)) <= self.CH[0][age], age
        for h, x in self.named.items():
            assert x["K"] == (len(x["adults"]), len(x["children"])), h
            for p, _ in x["adults"]:
                assert p not in self.dead
            for p, _ in x["children"]:
                assert p not in self.dead

    # ------------------------------------------------------------- observation
    def pick_households(self, n, tag):
        """Attach n non-reserve households: identity and facts, nothing leaves the cell."""
        for i in range(n):
            key = (self.seed, "pick", tag, i)
            free = {K: self.H[0][K] - len(self._named_in(K)) for K in CLASSES}
            if sum(free.values()) == 0:
                return
            K = CLASSES[keyed_hits([free[k] for k in CLASSES], 1, key).index(1)]
            hid = f"h{h64(*key) % 10**9}"
            adults = []
            for j in range(K[0]):
                pool = {o: self.AD[0][K].get(o, 0) - len(self._named_adults(K, o))
                        for o in self.AD[0][K]}
                o = [x for x, v in multi_hypergeom(pool, 1, key + ("o", j)).items() if v][0]
                adults.append((f"{hid}.a{j}", o))
                self.named[hid] = {"K": K, "adults": adults, "children": []}
            children = []
            for j in range(K[1]):
                pool = {a: self.CH[0][a] - len(self._named_children(a))
                        - sum(1 for _, aa in children if aa == a) for a in range(COME_OF_AGE)}
                a = [x for x, v in multi_hypergeom(pool, 1, key + ("c", j)).items() if v][0]
                children.append((f"{hid}.c{j}", a))
            self.named[hid] = {"K": K, "adults": adults, "children": children}
        self.check()

    # --------------------------------------------------------------- the step
    def context(self):
        adults = sum(sum(d.values()) for r in (0, 1) for d in self.AD[r].values())
        children = sum(sum(self.CH[r]) for r in (0, 1))
        return children / max(adults, 1)

    def step(self, shock=False):
        self._shock = shock
        s = self.season
        R = self.R
        dep = self.context()
        mult = 1 + R.dep_effect * dep
        dmul = R.shock_death if shock and s in R.shock_seasons else 1.0
        emul = R.shock_emigrate if shock and s in R.shock_seasons else 1.0
        agg = {"deaths": 0, "births": 0, "emigrants": 0, "orphans": 0, "arrivals": 0,
               "come_of_age": 0, "unions": 0}
        self._adult_deaths(s, R.adult_death * mult * dmul, agg)
        self._child_deaths(s, mult * dmul, agg)
        self._births(s, R.birth / mult, agg)
        if s % SEASONS_PER_YEAR == SEASONS_PER_YEAR - 1:
            self._come_of_age(s, agg)
        self._agg = agg
        if RESERVE != "polity":
            self.step_rest()

    def step_rest(self):
        """The season after coming of age (split so a polity can label forming
        households across its settlements in between)."""
        s, R, agg = self.season, self.R, self._agg
        shock = self._shock
        emul = R.shock_emigrate if shock and s in R.shock_seasons else 1.0
        self._marriages(s, agg)
        self._emigration(s, R.emigrate * emul, agg)
        self._immigration(s, agg)
        agg["H"] = tuple(self.H[r][K] for r in (0, 1) for K in CLASSES)
        agg["pop"] = self.population()
        self.log.append(agg)
        self.season += 1
        self.check()

    # A household event, two stages (VISION §3): the aggregate over all households of
    # the label as if nobody were named, then forced outcomes for named households and
    # the rest for anonymous ones; a contradiction is clamped.
    def _household_event(self, s, event, r, groups, hits, named_hits):
        """groups: [(K, n_households, slots_each)]; hits: total placed over all slots;
        named_hits: {hid: hits forced by facts}. Returns {K: {k: anonymous households}}."""
        owners = []
        for K, n, slots in groups:
            owners += [(K, slots)] * n
        placed = keyed_hits([sl for _, sl in owners], hits, (self.seed, event, s, r))
        table = {}
        for (K, _), k in zip(owners, placed):
            table.setdefault(K, {}).setdefault(k, 0)
            table[K][k] += 1
        forced = {}
        for h, k in named_hits.items():
            K = self.named[h]["K"]
            forced.setdefault(K, {}).setdefault(k, 0)
            forced[K][k] += 1
        anon = {K: dict(t) for K, t in table.items()}
        ok = True
        for K, t in forced.items():
            for k, n in t.items():
                anon.setdefault(K, {}).setdefault(k, 0)
                anon[K][k] -= n
                ok &= anon[K][k] >= 0
        if ok:
            return anon
        named_n = {}
        for h in named_hits:
            K = self.named[h]["K"]
            named_n[K] = named_n.get(K, 0) + 1
        rest = hits - sum(named_hits.values())
        if CLAMP == "redraw":
            # Re-place the whole anonymous remainder under a new key.
            owners2 = []
            for K, n, slots in groups:
                owners2 += [(K, slots)] * (n - named_n.get(K, 0))
            placed2 = keyed_hits([sl for _, sl in owners2], rest, (self.seed, event, s, r, "clamp"))
            out = {}
            for (K, _), k in zip(owners2, placed2):
                out.setdefault(K, {}).setdefault(k, 0)
                out[K][k] += 1
        else:
            # Minimal: clip the contradicted cells to 0, take the surplus households
            # out of the other cells, then shift households one hit at a time until
            # the person-level count is kept. Every step keyed.
            key = (self.seed, event, s, r, "clamp")
            out = {K: {k: max(0, v) for k, v in t.items()} for K, t in anon.items()}
            slots_of = {K: sl for K, _, sl in groups}
            for K, n, _ in groups:
                t = out.setdefault(K, {})
                excess = sum(t.values()) - (n - named_n.get(K, 0))
                if excess > 0:
                    cells = sorted(t)
                    rm = keyed_hits([t[k] for k in cells], excess, key + ("rm", K))
                    for k, m in zip(cells, rm):
                        t[k] -= m
            i = 0
            while True:
                diff = rest - sum(k * v for t in out.values() for k, v in t.items())
                if diff == 0:
                    break
                step = 1 if diff > 0 else -1
                cand = [(K, k) for K in sorted(out) for k in sorted(out[K])
                        if out[K][k] and 0 <= k + step <= slots_of[K]]
                pick = keyed_hits([out[K][k] for K, k in cand], 1, key + ("shift", i))
                K, k = cand[pick.index(1)]
                out[K][k] -= 1
                out[K][k + step] = out[K].get(k + step, 0) + 1
                i += 1
        final = {K: dict(t) for K, t in out.items()}
        for K, t in forced.items():
            for k, n in t.items():
                final.setdefault(K, {}).setdefault(k, 0)
                final[K][k] += n
        diff = 0
        for K in set(table) | set(final):
            for k in set(table.get(K, {})) | set(final.get(K, {})):
                diff += abs(table.get(K, {}).get(k, 0) - final.get(K, {}).get(k, 0))
        self.clamps.append((s, event, diff // 2))
        return out

    def _split_labels(self, s, event, full, total, named_counts, key):
        """Second stage of a household event: which labels (origin groups, ages) the
        `total` members involved carry. Drawn over the FULL pool as if nobody were
        named; the named members involved are then taken out. If the anonymous
        remainder needs more of a label than anonymous members hold (or less than 0),
        that is a contradiction: clamp by redrawing the remainder over the anonymous
        pool, and log it. Returns the anonymous counts per label."""
        named_all = named_counts[0]      # named members in the pool, involved or not
        named_inv = named_counts[1]      # named members involved
        draw = multi_hypergeom(full, total, key)
        anon = {o: draw.get(o, 0) - named_inv.get(o, 0) for o in full}
        avail = {o: full[o] - named_all.get(o, 0) for o in full}
        if all(0 <= anon[o] <= avail[o] for o in full):
            return anon
        rest = total - sum(named_inv.values())
        if CLAMP == "redraw":
            anon2 = multi_hypergeom(avail, rest, key + ("clamp",))
        else:
            # Minimal: clip to what the anonymous hold, then add or take the
            # difference over the labels that have room, keyed.
            anon2 = {o: min(max(anon[o], 0), avail[o]) for o in full}
            need = rest - sum(anon2.values())
            labels = sorted(full)
            if need < 0:
                rm = keyed_hits([anon2[o] for o in labels], -need, key + ("clamp-rm",))
                for o, m in zip(labels, rm):
                    anon2[o] -= m
            elif need > 0:
                add = keyed_hits([avail[o] - anon2[o] for o in labels], need, key + ("clamp-add",))
                for o, m in zip(labels, add):
                    anon2[o] += m
        self.clamps.append((s, event + "-labels",
                            (sum(abs(anon[o] - anon2.get(o, 0)) for o in full) + 1) // 2))
        return anon2

    def _move(self, s, event, r, K, K2, n_anon, named_hids, key):
        """Move n_anon anonymous households and the named ones K -> K2 (the same
        adults). Origins of the moving adults drawn over all adults of K first."""
        if not n_anon and not named_hids:
            return
        if K2[0]:
            named_all, named_inv = {}, {}
            if r == 0:
                for h, x in self.named.items():
                    if x["K"] == K:
                        for _, o in x["adults"]:
                            named_all[o] = named_all.get(o, 0) + 1
                            if h in named_hids:
                                named_inv[o] = named_inv.get(o, 0) + 1
            total = K2[0] * (n_anon + len(named_hids))
            moved = self._split_labels(s, event, dict(self.AD[r][K]), total,
                                       (named_all, named_inv), key)
            for o, m in moved.items():
                if m:
                    self._add_adults(r, K, o, -m)
                    self._add_adults(r, K2, o, m)
        self.H[r][K] -= n_anon
        self.H[r][K2] += n_anon
        for h in named_hids:
            self._reclass_named(r, h, K2)

    def _named_forced(self, r, classes, hits_by_h):
        """Forced hits for every named household whose class is in `classes`, zeros
        included: a named household that is not hit is a fact too."""
        if r != 0:
            return {}
        return {h: hits_by_h.get(h, 0) for h, x in self.named.items() if x["K"] in classes}

    def _reclass_named(self, r, h, K2):
        """Move a named household and its adults' book entries to class K2."""
        x = self.named[h]
        K = x["K"]
        for _, o in x["adults"]:
            self._add_adults(r, K, o, -1)
            self._add_adults(r, K2, o, 1)
        self.H[r][K] -= 1
        self.H[r][K2] += 1
        x["K"] = K2

    def _dissolve_named(self, s, r, h, agg):
        """A named household with no adults left: its children leave the books."""
        x = self.named.pop(h)
        self.H[r][x["K"]] -= 1
        for pid, a in x["children"]:
            self.CH[r][a] -= 1
            self.facts.append((s, "orphaned-left", pid))
            agg["orphans"] += 1

    def _adult_deaths(self, s, p, agg):
        for r in (0, 1):
            for K in CLASSES:
                if not self.H[r][K]:
                    continue
                deaths_by_o = {}
                named_dead = {}
                for o, n in sorted(self.AD[r][K].items()):
                    if PICKS == "detach" and r == 0:
                        n -= len(self._named_adults(K, o))
                    d = binomial(n, p, self.seed, "adeath", s, r, K, o)
                    deaths_by_o[o] = d
                    if r == 0 and d and PICKS == "attach":
                        cand = self._named_adults(K, o)
                        k = hypergeom(n, len(cand), d, self.seed, "anamed", s, K, o)
                        ranked = sorted(cand, key=lambda hp: (h64("rank", self.seed, s, hp[1]), hp[1]))
                        for h, pid in ranked[:k]:
                            named_dead.setdefault(h, []).append(pid)
                D = sum(deaths_by_o.values())
                if not D:
                    continue
                forced = self._named_forced(r, {K}, {h: len(v) for h, v in named_dead.items()})
                anon = self._household_event(s, "adeath", r, [(K, self.H[r][K], K[0])], D, forced)
                agg["deaths"] += D
                # 1. The dead leave the books, by origin.
                for o, d in deaths_by_o.items():
                    self._add_adults(r, K, o, -d)
                    if o != "native":
                        self._ledger(o)["died"] += d
                # 2. Named facts. Their dead were removed from the books in step 1.
                named_by_j = {}
                for h, pids in named_dead.items():
                    x = self.named[h]
                    for pid in pids:
                        self.dead.add(pid)
                        self.facts.append((s, "died", pid))
                    x["adults"] = [(p_, o) for p_, o in x["adults"] if p_ not in pids]
                    named_by_j.setdefault(len(pids), []).append(h)
                # 3. Households losing j adults, anonymous and named together.
                for j in sorted(set(anon.get(K, {})) | set(named_by_j)):
                    if j == 0:
                        continue
                    n = anon.get(K, {}).get(j, 0)
                    hs = named_by_j.get(j, [])
                    K2 = (K[0] - j, K[1])
                    if K2[0] == 0:
                        self.H[r][K] -= n
                        named_ch = {}
                        for h in hs:
                            for _, a in self.named[h]["children"]:
                                named_ch[a] = named_ch.get(a, 0) + 1
                        self._orphans(s, r, K[1] * (n + len(hs)), named_ch, agg,
                                      ("orph", s, r, K, j))
                        for h in hs:
                            self._dissolve_named(s, r, h, agg)
                    else:
                        self._move(s, "adeath", r, K, K2, n, hs,
                                   (self.seed, "amove", s, r, K, j))

    def _orphans(self, s, r, total, named_ch, agg, key):
        """Children of `total` slots in dissolved households leave; their ages drawn
        over all children, the named ones (named_ch by age) taken out, the anonymous
        rest removed here (the named are removed by _dissolve_named)."""
        if not total:
            return
        named_all = {}
        if r == 0:
            for _, x in self.named.items():
                for _, a in x["children"]:
                    named_all[a] = named_all.get(a, 0) + 1
        full = {a: self.CH[r][a] for a in range(COME_OF_AGE)}
        out = self._split_labels(s, "orphans", full, total, (named_all, named_ch),
                                 (self.seed,) + key)
        for a, m in out.items():
            self.CH[r][a] -= m
        agg["orphans"] += sum(out.values())

    def _child_deaths(self, s, mult, agg):
        for r in (0, 1):
            deaths = {}
            named_dead = {}
            for age in range(COME_OF_AGE):
                n = self.CH[r][age]
                p = self.R.child_death.get(age, self.R.child_death_other) * mult
                d = binomial(n, p, self.seed, "cdeath", s, r, age)
                deaths[age] = d
                if r == 0 and d:
                    cand = self._named_children(age)
                    k = hypergeom(n, len(cand), d, self.seed, "cnamed", s, age)
                    ranked = sorted(cand, key=lambda hp: (h64("rank", self.seed, s, hp[1]), hp[1]))
                    for h, pid in ranked[:k]:
                        named_dead.setdefault(h, []).append(pid)
            D = sum(deaths.values())
            if not D:
                continue
            groups = [(K, self.H[r][K], K[1]) for K in CLASSES if K[1]]
            forced = self._named_forced(r, {K for K, _, _ in groups},
                                        {h: len(v) for h, v in named_dead.items()})
            anon = self._household_event(s, "cdeath", r, groups, D, forced)
            for age, d in deaths.items():
                self.CH[r][age] -= d
            agg["deaths"] += D
            named_by = {}
            for h, pids in named_dead.items():
                x = self.named[h]
                for pid in pids:
                    self.dead.add(pid)
                    self.facts.append((s, "died", pid))
                x["children"] = [(p_, a) for p_, a in x["children"] if p_ not in pids]
                named_by.setdefault((x["K"], len(pids)), []).append(h)
            for K in CLASSES:
                t = anon.get(K, {})
                for i in sorted(set(t) | {i for (KK, i) in named_by if KK == K}):
                    if i:
                        self._move(s, "cdeath", r, K, (K[0], K[1] - i), t.get(i, 0),
                                   named_by.get((K, i), []), (self.seed, "cmove", s, r, K, i))

    def _births(self, s, p, agg):
        for r in (0, 1):
            # Draw every class's births from the season's starting state first, so a
            # household that moves up a class is not drawn again in its new class.
            plan = []
            for K in CLASSES:
                if K[0] != 2 or K[1] >= 3 or not self.H[r][K]:
                    continue
                n = self.H[r][K]
                b = binomial(n, p, self.seed, "birth", s, r, K)
                if not b:
                    continue
                named = []
                if r == 0:
                    cand = self._named_in(K)
                    k = hypergeom(n, len(cand), b, self.seed, "bnamed", s, K)
                    named = sorted(cand, key=lambda h: (h64("rank", self.seed, s, "b", h), h))[:k]
                plan.append((K, b, named))
            for K, b, named in reversed(plan):     # highest class first: no collisions
                K2 = (K[0], K[1] + 1)
                self.CH[r][0] += b
                agg["births"] += b
                self._move(s, "birth", r, K, K2, b - len(named), named,
                           (self.seed, "bmove", s, r, K))
                for h in named:
                    pid = f"{h}.b{s}"
                    self.named[h]["children"].append((pid, 0))
                    self.facts.append((s, "born", pid))

    def _come_of_age(self, s, agg):
        new_households = {}
        for r in (0, 1):
            turning = self.CH[r][COME_OF_AGE - 1]
            named_turn = {}
            if r == 0:
                for h, pid in self._named_children(COME_OF_AGE - 1):
                    named_turn.setdefault(h, []).append(pid)
            if turning:
                groups = [(K, self.H[r][K], K[1]) for K in CLASSES if K[1]]
                forced = self._named_forced(r, {K for K, _, _ in groups},
                                            {h: len(v) for h, v in named_turn.items()})
                anon = self._household_event(s, "comeofage", r, groups, turning, forced)
                self.CH[r][COME_OF_AGE - 1] = 0
                named_by = {}
                for h, pids in named_turn.items():
                    x = self.named[h]
                    x["children"] = [(p_, a) for p_, a in x["children"] if p_ not in pids]
                    named_by.setdefault((x["K"], len(pids)), []).append(h)
                for K in CLASSES:
                    t = anon.get(K, {})
                    for k in sorted(set(t) | {k for (KK, k) in named_by if KK == K}):
                        if k:
                            self._move(s, "comeofage", r, K, (K[0], K[1] - k), t.get(k, 0),
                                       named_by.get((K, k), []), (self.seed, "agemove", s, r, K, k))
                for h, pids in named_turn.items():
                    for pid in pids:     # a named child founds a named single household
                        self.named[pid] = {"K": (1, 0), "adults": [(pid, "native")], "children": []}
                        self.facts.append((s, "came-of-age", pid))
            new_households[r] = (turning, sum(len(v) for v in named_turn.values()))
            agg["come_of_age"] += turning
        # Age everyone else by one year.
        for r in (0, 1):
            self.CH[r] = [0] + self.CH[r][:-1]
        for x in self.named.values():
            x["children"] = [(p_, a + 1) for p_, a in x["children"]]
        # New single households. Reserve-born ones stay reserve up to the share the
        # controller wants (reading only invariant counts); all others are non-reserve.
        total_h = sum(self.H[r][K] for r in (0, 1) for K in CLASSES)
        res_t, _ = new_households[1]
        oth_t, named_t = new_households[0]
        self.forming = {"s": s, "total_h": total_h, "res_t": res_t, "oth_t": oth_t,
                        "named_t": named_t, "H1": sum(self.H[1].values())}
        if RESERVE == "polity":
            return          # the polity labels them (Polity.step)
        want = round(self.R.reserve_share * (total_h + res_t + oth_t)) - sum(self.H[1].values())
        stay = max(0, min(res_t, want))
        recruit = 0
        if RESERVE == "recruit":
            # The controller also labels forming non-reserve households, drawn as if
            # nobody were named; a named one cannot enter, so if the count reaches past
            # the anonymous ones, that is a clamp like any other.
            recruit = max(0, min(oth_t, want - stay))
            if recruit > oth_t - named_t:
                self.clamps.append((s, "reserve-recruit", recruit - (oth_t - named_t)))
                recruit = oth_t - named_t
        self.label_forming(stay, recruit)

    def label_forming(self, stay, recruit):
        """Add this year's new single households: `stay` reserve-born and `recruit`
        non-reserve ones into the reserve, the rest outside it."""
        f = self.forming
        for r, n in ((1, stay + recruit), (0, f["oth_t"] + f["res_t"] - stay - recruit)):
            self.H[r][(1, 0)] += n
            self._add_adults(r, (1, 0), "native", n)

    def _marriages(self, s, agg):
        K1, K2 = (1, 0), (2, 0)
        # Within each label.
        for r in (0, 1):
            singles = self.H[r][K1]
            w = binomial(singles // 2, self.R.marriage, self.seed, "wed", s, r)
            if not w:
                continue
            named = []
            if r == 0:
                cand = self._named_in(K1)
                k = hypergeom(singles, len(cand), 2 * w, self.seed, "wnamed", s)
                named = sorted(cand, key=lambda h: (h64("rank", self.seed, s, "w", h), h))[:k]
            self._wed(s, r, r, 0, w, named, agg, "w")
        # Across the reserve label: always non-reserve (VISION §5).
        x = binomial(min(self.H[0][K1], self.H[1][K1]), self.R.cross_marriage,
                     self.seed, "xwed", s)
        if x:
            cand = self._named_in(K1)
            k = hypergeom(self.H[0][K1], len(cand), x, self.seed, "xnamed", s)
            named = sorted(cand, key=lambda h: (h64("rank", self.seed, s, "x", h), h))[:k]
            self._wed(s, 0, 1, 0, x, named, agg, "x")

    def _wed(self, s, ra, rb, rto, unions, named, agg, tag):
        """`unions` unions of one single from label ra and one from rb, into label rto.
        Named singles (all in label 0) pair with each other first, in rank order."""
        K1, K2 = (1, 0), (2, 0)
        taken = {ra: 0, rb: 0}
        partners = []
        if ra == rb:
            named = list(named)
            while len(named) >= 2:
                partners.append((named.pop(0), named.pop(0)))
            partners += [(h, None) for h in named]
            anon_people = 2 * unions - 2 * sum(1 for p in partners if p[1]) - sum(1 for p in partners if not p[1])
            taken[ra] = anon_people
        else:
            partners = [(h, None) for h in named]
            taken[ra] = unions - len(named)
            taken[rb] = unions
        moved = {}
        named_people = [h for pr in partners for h in pr if h is not None]
        for r, n in taken.items():
            named_all, named_inv = {}, {}
            if r == 0:
                for h, x in self.named.items():
                    if x["K"] == K1:
                        o = x["adults"][0][1]
                        named_all[o] = named_all.get(o, 0) + 1
                        if h in named_people:
                            named_inv[o] = named_inv.get(o, 0) + 1
            total = n + sum(named_inv.values())
            if not total:
                continue
            moved[r] = self._split_labels(s, "wed", dict(self.AD[r][K1]), total,
                                          (named_all, named_inv), (self.seed, "wedo", tag, s, r))
            for o, m in moved[r].items():
                if m:
                    self._add_adults(r, K1, o, -m)
                    self._add_adults(rto, K2, o, m)
            self.H[r][K1] -= n
        # Named unions: their households become couples; anonymous partners are named now.
        anon_partner_origins = []
        for o, c in sorted(moved.get(rb, {}).items()):
            anon_partner_origins += [o] * c
        used = 0
        for a, b in partners:
            xa = self.named[a]
            self.H[0][K1] -= 1
            if b is not None:
                xb = self.named.pop(b)
                self.H[0][K1] -= 1
                xa["adults"] += xb["adults"]
            else:
                o = anon_partner_origins[used] if used < len(anon_partner_origins) else "native"
                used += 1
                pid = f"{a}.s{s}"
                xa["adults"].append((pid, o))
                self.facts.append((s, "married-in", pid))
            # Move the named adults' book entries from K1 to K2.
            for _, o in xa["adults"][: (2 if b is not None else 1)]:
                self._add_adults(0, K1, o, -1)
                self._add_adults(rto, K2, o, 1)
            xa["K"] = K2
        anon_households = unions - len(partners)
        self.H[rto][K2] += anon_households + len(partners)
        agg["unions"] += unions
        # Anonymous partners' origins were moved above; for unions with a named partner
        # the anonymous partner's origin is now a named fact.
        _ = anon_households

    def _emigration(self, s, p, agg):
        K1 = (1, 0)
        for r in (0, 1):
            for o, n in sorted(self.AD[r][K1].items()):
                e = binomial(n, p, self.seed, "emig", s, r, o)
                if not e:
                    continue
                named = []
                if r == 0:
                    cand = [h for h, _ in self._named_adults(K1, o)]
                    k = hypergeom(n, len(cand), e, self.seed, "enamed", s, o)
                    named = sorted(cand, key=lambda h: (h64("rank", self.seed, s, "e", h), h))[:k]
                self._add_adults(r, K1, o, -e)
                self.H[r][K1] -= e
                if o != "native":
                    self._ledger(o)["left"] += e
                for h in named:
                    pid = self.named.pop(h)["adults"][0][0]
                    self.facts.append((s, "emigrated", pid))
                agg["emigrants"] += e

    def _immigration(self, s, agg):
        n = self.R.arrivals_per_season
        o = f"bin-{s // SEASONS_PER_YEAR + 1}"
        self.H[0][(1, 0)] += n
        self._add_adults(0, (1, 0), o, n)
        self._ledger(o)["arrived"] += n
        agg["arrivals"] += n

    # --------------------------------------------------------- Great Persons
    def great_person(self, event):
        """Attributes drawn from the reserve's counts only (VISION §5)."""
        atoms = {(K, o): v for K in CLASSES for o, v in self.AD[1][K].items()}
        if not atoms:
            return None
        pick = multi_hypergeom({f"{K}|{o}": v for (K, o), v in atoms.items()}, 1,
                               (self.seed, "great", event))
        return [k for k, v in pick.items() if v][0]


def run(seed, observe=0.0, shock=False, years=10, great_every=8):
    """One settlement for `years`; `observe` is the share of households named at start."""
    st = Settlement(seed)
    if observe:
        st.pick_households(round(observe * sum(st.H[0].values())), "start")
    greats = []
    for s in range(years * SEASONS_PER_YEAR):
        st.step(shock=shock)
        if s % great_every == great_every - 1:
            greats.append((s, st.great_person(s)))
    st.greats = greats
    return st


class Polity:
    """Settlements sharing one reserve controller (RESERVE = "polity"). Each year the
    polity's recruits are allocated over its settlements' forming non-reserve households
    as if nobody were named; a settlement's shortfall of anonymous ones moves, keyed, to
    settlements with anonymous households to spare, and is logged as a clamp where it
    arises. Only settlement 0 is observed or shocked here."""

    def __init__(self, seed, n=4):
        self.seed = seed
        self.towns = [Settlement(seed if k == 0 else seed * 1000 + k) for k in range(n)]

    def step(self, shock=False):
        for k, t in enumerate(self.towns):
            t.forming = None
            t.step(shock=shock and k == 0)
        if self.towns[0].forming is not None:
            self._label()
        for t in self.towns:
            t.step_rest()

    def _label(self):
        T = self.towns
        F = [t.forming for t in T]
        s = F[0]["s"]
        share = T[0].R.reserve_share
        want = [round(share * (f["total_h"] + f["res_t"] + f["oth_t"])) - f["H1"] for f in F]
        stay = [max(0, min(f["res_t"], w)) for f, w in zip(F, want)]
        need = max(0, sum(want) - sum(stay))
        oth = {k: f["oth_t"] for k, f in enumerate(F)}
        need = min(need, sum(oth.values()))
        alloc = multi_hypergeom(oth, need, (self.seed, "polity-recruit", s))
        anon = {k: f["oth_t"] - f["named_t"] for k, f in enumerate(F)}
        short = 0
        for k in alloc:
            if alloc[k] > anon[k]:
                T[k].clamps.append((s, "reserve-recruit", alloc[k] - anon[k]))
                short += alloc[k] - anon[k]
                alloc[k] = anon[k]
        spare = {k: anon[k] - alloc[k] for k in alloc}
        moved = multi_hypergeom(spare, min(short, sum(spare.values())),
                                (self.seed, "polity-move", s))
        for k, t in enumerate(T):
            t.label_forming(stay[k], alloc[k] + moved[k])


def run_polity(seed, observe=0.0, shock=False, years=10, great_every=8, n=4):
    """A polity of n settlements; settlement 0 observed and shocked, and returned."""
    pol = Polity(seed, n)
    st = pol.towns[0]
    if observe:
        st.pick_households(round(observe * sum(st.H[0].values())), "start")
    greats = []
    for s in range(years * SEASONS_PER_YEAR):
        pol.step(shock=shock)
        if s % great_every == great_every - 1:
            greats.append((s, st.great_person(s)))
    st.greats = greats
    st.polity_reserve = sum(sum(t.H[1].values()) for t in pol.towns) / sum(
        sum(t.H[r].values()) for t in pol.towns for r in (0, 1))
    return st
