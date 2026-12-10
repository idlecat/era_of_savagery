"""The smallest machinery that can run each step-0 counterexample (OVERALL_DESIGN §12.2).

Each mechanism is written as the docs describe it. Where the docs replaced an earlier
rule because a review showed it wrong, the earlier rule is kept here as `old_*`, so
the tests can show that the counterexample actually catches it.
"""
import math
from keyed import binomial, hypergeom, uniform, h64, KeyedPerm


# ---------------------------------------------------------------- coupled split (§5.3)

def cell_deaths(n, p, cell, date):
    """The cell's deaths, drawn over its full membership before anyone is labelled."""
    return binomial(n, p, "deaths", cell, date)


def named_victims(deaths, n, named_ids, cell, date):
    """Which named members die: a hypergeometric split named/anonymous, then the
    lowest keyed ranks among the named. Id order only breaks ties."""
    k = hypergeom(n, len(named_ids), deaths, "named", cell, date)
    ranked = sorted(named_ids, key=lambda pid: (h64("rank", cell, date, pid), pid))
    return set(ranked[:k])


def old_named_victims(deaths, n, named_ids, cell, date):
    """The replaced rule: the named share assigned in id order."""
    k = hypergeom(n, len(named_ids), deaths, "named", cell, date)
    return set(sorted(named_ids)[:k])


# ------------------------------------------------------- lazy dyadic dates (§5.1)

def count_in(total, lo, hi, a, b, key, h=0.0):
    """How many of the `total` events falling in [lo, hi) fall in [a, b), splitting
    [lo, hi) in halves by keyed binomials down to single days. Only the splits a query
    needs are computed. `h` is the total exit hazard per day of the pool the events
    deplete: given an exit in [lo, hi), it falls in the first half with probability
    (1 - e^{-h(mid-lo)}) / (1 - e^{-h(hi-lo)}). h = 0 is the uniform timing, right for
    events that do not deplete their pool (births to a stable set of couples) and the
    replaced rule for exits."""
    a, b = max(a, lo), min(b, hi)
    if a >= b or total == 0:
        return 0
    if a == lo and b == hi:
        return total
    mid = (lo + hi) // 2
    if h > 0:
        p = math.expm1(-h * (mid - lo)) / math.expm1(-h * (hi - lo))
    else:
        p = (mid - lo) / (hi - lo)
    left = binomial(total, p, "dyadic", key, lo, hi)
    return (count_in(left, lo, mid, a, b, key, h)
            + count_in(total - left, mid, hi, a, b, key, h))


# ------------------------------------------------- joint leaver allocation (§6.2)

class LeaverAllocation:
    """A bin's L leavers allocated jointly over H households with capacities, by a
    multivariate hypergeometric realized as keyed dyadic splits of the index range.
    Totals are exact and no household exceeds its capacity."""

    def __init__(self, capacities, leavers, key):
        assert 0 <= leavers <= sum(capacities)
        self.cap = list(capacities)
        self.pre = [0]
        for c in self.cap:
            self.pre.append(self.pre[-1] + c)
        self.L = leavers
        self.key = key

    def _capacity(self, lo, hi):
        return self.pre[hi] - self.pre[lo]

    def _split(self, lo, hi, n):
        mid = (lo + hi) // 2
        left = hypergeom(self._capacity(lo, hi), self._capacity(lo, mid), n,
                         "alloc", self.key, lo, hi)
        return mid, left

    def leavers_of(self, h):
        """(first position, count) of household h's leavers in the bin's block."""
        lo, hi, n, before = 0, len(self.cap), self.L, 0
        while hi - lo > 1:
            mid, left = self._split(lo, hi, n)
            if h < mid:
                hi, n = mid, left
            else:
                before += left
                lo, n = mid, n - left
        return before, n

    def household_of(self, position):
        """Which household the leaver at `position` (0 <= position < L) left."""
        assert 0 <= position < self.L
        lo, hi, n = 0, len(self.cap), self.L
        while hi - lo > 1:
            mid, left = self._split(lo, hi, n)
            if position < left:
                hi, n = mid, left
            else:
                position -= left
                lo, n = mid, n - left
        return lo


class DepartureTable:
    """One origin season's departures, read from its household event table (OD §6.2).

    `events` maps (K, j) -> households of composition K (here: K eligible members)
    that lost j of them this season, to any exit; `exits` maps each exit (a destination
    bin, a death) -> its count L_e, with sum(L_e) = sum(n * j). Household indices are
    laid out by a keyed permutation over (K, j) blocks in canonical order; the leaver
    positions are the households' j's back to back in that order, and the exits are
    laid out over the positions by a second keyed permutation. So every household's
    leavers, over all exits together, are exactly its j <= K."""

    def __init__(self, events, exits, key):
        self.blocks = sorted((kj, n) for kj, n in events.items() if n)
        self.H = sum(n for _, n in self.blocks)
        self.L = sum(n * kj[1] for kj, n in self.blocks)
        assert self.L == sum(exits.values()), (self.L, exits)
        self.exits = sorted((e, c) for e, c in exits.items() if c)
        self.hperm = KeyedPerm(self.H, "households", key)
        self.pperm = KeyedPerm(self.L, "exits", key)

    def _block_of_rank(self, r):
        start_h = start_p = 0
        for (K, j), n in self.blocks:
            if r < start_h + n:
                return (K, j), start_p + (r - start_h) * j
            start_h += n
            start_p += n * j
        raise AssertionError

    def household(self, h):
        """((K, j), {exit: count}) of household index h."""
        (K, j), first = self._block_of_rank(self.hperm.perm(h))
        out = {}
        for pos in range(first, first + j):
            e = self._exit_of_position(pos)
            out[e] = out.get(e, 0) + 1
        return (K, j), out

    def _exit_of_position(self, pos):
        r = self.pperm.perm(pos)
        for e, c in self.exits:
            if r < c:
                return e
            r -= c
        raise AssertionError

    def household_of(self, exit, k):
        """The household index of the k-th leaver to `exit` (a destination-first claim)."""
        r = k
        for e, c in self.exits:
            if e == exit:
                break
            r += c
        pos = self.pperm.inv(r)
        start_h = start_p = 0
        for (K, j), n in self.blocks:
            if pos < start_p + n * j:
                return self.hperm.inv(start_h + (pos - start_p) // j)
            start_h += n
            start_p += n * j
        raise AssertionError

    def indices_with(self, K, j):
        """Household indices in block (K, j), in index-layout order."""
        start = 0
        for kj, n in self.blocks:
            if kj == (K, j):
                return [self.hperm.inv(start + i) for i in range(n)]
            start += n
        return []


def resolve_back(tables, size_now, key, claimed=None):
    """Resolve a household backwards through its origin's seasons (newest first). In each
    season, choose (keyed, among unclaimed indices) a household whose size after the
    season's departures is the size known so far: K - j = size. Returns
    [(season, index, (K, j))]; the size before the first season is the last K."""
    claimed = claimed if claimed is not None else set()
    out = []
    size = size_now
    for t in range(len(tables) - 1, -1, -1):
        T = tables[t]
        cand = [(h, (K, j)) for (K, j), _ in T.blocks for h in T.indices_with(K, j)
                if K - j == size and (t, h) not in claimed]
        if not cand:
            return None     # exhausted: no record of this household here (counted)
        cand.sort(key=lambda c: (h64("resolve", key, t, c[0]), c[0]))
        h, kj = cand[0]
        claimed.add((t, h))
        out.append((t, h, kj))
        size = kj[0]
    return out


def resolve_with_facts(tables, births, histogram, death, key, claimed=None, rule="facts"):
    """Resolve a household backwards when births and deaths also change it (OD §6.2).

    `tables[t]` holds only season t's households that lost members to departures:
    (K, j) blocks, K the eligible members at the season's start. `births` lists the
    seasons the household's current members were born in (facts: their ages; -1 =
    before the record); `histogram` maps a size to the node's households of that size
    now, the stand-in weight for "lost nobody" (a declared approximation, no storage).
    Going back through season t, the household's own deaths in it are drawn (keyed,
    becoming facts), its births are read from its members' ages, and then it takes an
    unclaimed lossy index with K - j = its size before departures, or none, weighted.
    rule="chain" is review 6's rule: K - j = the size known so far, as if departures
    were the only change. Returns [(t, index or None, K, j, deaths)], newest first."""
    claimed = claimed if claimed is not None else set()
    size = len(births)                     # the household now
    out = []
    for t in range(len(tables) - 1, -1, -1):
        T = tables[t]
        if rule == "facts":
            b = sum(1 for x in births if x == t)
            d = binomial(max(size - b, 0), death, "own-deaths", key, t)
            before_dep = size - b + d          # after departures, before deaths and births
        else:
            b = d = 0
            before_dep = size
        cand = [(h, K, j) for (K, j), _ in T.blocks for h in T.indices_with(K, j)
                if K - j == before_dep and (t, h) not in claimed]
        n0 = histogram.get(before_dep, 0)
        if URN:
            n0 = max(0, n0 - sum(1 for c in claimed if c[:3] == ("none", t, before_dep)))
        pick = None
        if cand:
            u = (h64("lost-any", key, t) % 10**6) / 10**6
            if u < len(cand) / (len(cand) + n0):
                cand.sort(key=lambda c: (h64("resolve", key, t, c[0]), c[0]))
                pick = cand[0]
                claimed.add((t, pick[0]))
        if pick:
            out.append((t, pick[0], pick[1], pick[2], d))
            size = pick[1]
        else:
            out.append((t, None, before_dep, 0, d))
            claimed.add(("none", t, before_dep, key))
            size = before_dep
    return out


URN = True    # "lost nobody" weights are used up as households resolve; False: fixed


def old_independent_leavers(households, leavers, key):
    """The replaced rule: each household draws Binomial(L, 1/H) on its own."""
    return [binomial(leavers, 1.0 / households, "kin", key, h) for h in range(households)]


# ---------------------------------------------------- bin layout (V§4, OD §3.4)

class BinLayout:
    """Counts laid out in a fixed block order over a bin's *unclaimed* slots, sorted by a
    keyed permutation. A claim removes a slot and one unit of its block together."""

    def __init__(self, n_slots, blocks, key):
        assert sum(c for _, c in blocks) == n_slots
        self.perm = KeyedPerm(n_slots, "layout", key)
        self.blocks = [list(b) for b in blocks]   # [label, unclaimed count]
        self.claimed = {}                         # slot -> label
        self.claimed_ranks = []

    def _position(self, slot):
        r = self.perm.perm(slot)
        return r - sum(1 for c in self.claimed_ranks if c < r)

    def label_of(self, slot):
        if slot in self.claimed:
            return self.claimed[slot]
        p = self._position(slot)
        for label, count in self.blocks:
            if p < count:
                return label
            p -= count
        raise AssertionError("position past the blocks")

    def claim(self, slot):
        label = self.label_of(slot)
        if slot not in self.claimed:
            self.claimed[slot] = label
            self.claimed_ranks.append(self.perm.perm(slot))
            for b in self.blocks:
                if b[0] == label:
                    b[1] -= 1
                    break
        return label

    def add_event(self, label, before_label):
        """History moves on: one unit leaves block `before_label`'s front... in the docs,
        a new death takes the first living position. Here: move one unit from the block
        `before_label` (the living) into `label`, placed just before it."""
        idx = next(i for i, b in enumerate(self.blocks) if b[0] == before_label)
        assert self.blocks[idx][1] > 0
        self.blocks[idx][1] -= 1
        if idx > 0 and self.blocks[idx - 1][0] == label:
            self.blocks[idx - 1][1] += 1
        else:
            self.blocks.insert(idx, [label, 1])


class OldPoolDraw:
    """The replaced rule: a claimed slot's fate drawn without replacement from the
    shrinking pool of unclaimed fates, keyed by the slot."""

    def __init__(self, fates):
        self.pool = dict(fates)

    def claim(self, slot, key):
        labels = sorted(l for l, c in self.pool.items() if c > 0)
        total = sum(self.pool[l] for l in labels)
        u = uniform("old-fate", key, slot) * total
        for l in labels:
            if u < self.pool[l]:
                self.pool[l] -= 1
                return l
            u -= self.pool[l]
        raise AssertionError


# ------------------------------------------------- pooled chronology (OD §6.5)

def pooled_match(arrivals, fates, key, claimed=None):
    """Match dated fates to arrivals: fates in date order, each to the lowest-permutation
    unclaimed arrival that had arrived by the fate's date. `arrivals` is a list of
    (slot, arrival_date); `fates` a list of (fate_date, label). `claimed` maps already
    claimed slots to their (fate_date, label), which leave the match together.
    Returns slot -> (fate_date, label) for the fates matched (others are alive)."""
    claimed = claimed or {}
    perm = KeyedPerm(len(arrivals), "pool", key)
    order = sorted(arrivals, key=lambda a: perm.perm(a[0]))
    open_fates = list(fates)
    for f in claimed.values():
        open_fates.remove(f)
    taken = set(claimed)
    match = dict(claimed)
    for fate in sorted(open_fates):
        for slot, arrived in order:
            if slot not in taken and arrived <= fate[0]:
                match[slot] = fate
                taken.add(slot)
                break
        else:
            raise AssertionError("no eligible arrival: chronology impossible")
    return match


def old_pooled_match(arrivals, fates, key):
    """The replaced rule: fates laid over the union by permutation, ignoring dates."""
    perm = KeyedPerm(len(arrivals), "pool", key)
    order = sorted(arrivals, key=lambda a: perm.perm(a[0]))
    return {slot: fate for (slot, _), fate in zip(order, sorted(fates))}


# ---------------------------------------- household transitions with clamps (V§3)

def coming_of_age(households, observed, key):
    """Households of two children each; `households[i]` lists its children's ages, known
    to the reference. The coarse books know only the cell's child ages. Children aged 14
    come of age. Return (households that lose their last child, clamped?).

    Stage 1: the aggregate is drawn by exchangeability, as if nobody were observed: the
    cell's coming-of-age children are spread over child places without replacement.
    Stage 2: observed households take their forced outcomes; the rest of the count goes
    to unobserved households; a contradiction moves the count to the nearest feasible
    value (the clamp)."""
    ages = [a for h in households for a in h]
    turning = sum(1 for a in ages if a == 14)
    n_h = len(households)
    # Exchangeable aggregate: place the turning children over 2*n_h places.
    places = list(range(2 * n_h))
    places.sort(key=lambda p: h64("place", key, p))
    hit = places[:turning]
    per_house = [0] * n_h
    for p in hit:
        per_house[p // 2] += 1
    drawn = sum(1 for c in per_house if c == 2)
    forced_yes = sum(1 for i in observed if households[i].count(14) == 2)
    forced_no = sum(1 for i in observed if households[i].count(14) < 2)
    free = n_h - len(observed)
    # Feasible counts given the facts: forced_yes .. forced_yes + free, and the turning
    # children left for the unobserved households bound it too.
    left = turning - sum(households[i].count(14) for i in observed)
    hi = forced_yes + min(free, left // 2)
    lo = forced_yes + max(0, left - free)
    count = min(max(drawn, lo), hi)
    return count, count != drawn


# ------------------------------------------- reserve under cross marriages (V§5)

def reserve_after_marriages(n_reserve, n_other, named, seasons, key, rule="new"):
    """A toy marriage market: each season, `m` cross unions form between reserve and
    non-reserve households, drawn on invariant counts. `named` is a set of non-reserve
    household indices (observation). Returns the reserve's count after each season.

    rule="new": a cross union always leaves the reserve; a formation controller reading
    only the reserve's own count labels new households to hold its share.
    rule="old": a cross union is reserve with probability 1/2, but unions with a named
    partner are forced out of the reserve (the replaced rule)."""
    target = n_reserve / (n_reserve + n_other)
    out = []
    for s in range(seasons):
        m = min(n_reserve, n_other, 1 + h64("m", key, s) % 3)
        partners = sorted(range(n_other), key=lambda i: h64("partner", key, s, i))[:m]
        # m reserve households and m others merge into m unions.
        if rule == "new":
            n_reserve -= m              # every cross union leaves the reserve
            formed = 1 + h64("formed", key, s) % 3
            total = n_reserve + n_other + formed
            want = round(target * total) - n_reserve
            to_reserve = max(0, min(formed, want))
            n_reserve += to_reserve
            n_other += formed - to_reserve
        else:
            k = binomial(m, 0.5, "cross", key, s)
            forced_out = sum(1 for i in partners if i in named)
            k = min(k, m - forced_out)          # the clamp
            n_reserve += k - m
            n_other -= k
        out.append(n_reserve)
    return out


# ------------------------------------------- departure tables across a merge (§6.2, §6.5)

class MergedBin:
    """One exit's slots over several seasons merged into one bin (a year). Merging keeps
    each season's departure table: the merged bin renumbers nothing (sequence
    numbers run season by season, so slot ids are stable) and coarsens how dates are
    shown. `season_len` days per season, the bin starting at day 0."""

    def __init__(self, tables, exit, season_len=90):
        self.tables, self.exit, self.len = tables, exit, season_len
        self.count = [dict(T.exits).get(exit, 0) for T in tables]

    def slot(self, t, k):
        """The merged id of season t's k-th slot to this exit (its id before the merge)."""
        return sum(self.count[:t]) + k

    def locate(self, s):
        for t, c in enumerate(self.count):
            if s < c:
                return t, s
            s -= c
        raise IndexError(s)

    def household_of(self, s):
        """(season, household index) the slot's migrant left from."""
        t, k = self.locate(s)
        return t, self.tables[t].household_of(self.exit, k)

    def date(self, s, key, rule="season"):
        """The exact departure day of a slot claimed after the merge. rule="season": inside
        the slot's own season, whose table is kept. rule="bin": anywhere in the merged bin
        (the docs' first wording, right only once the season tables are dropped)."""
        t, _ = self.locate(s)
        u = h64("date", key, self.exit, s) % 10**6 / 10**6
        if rule == "bin":
            return int(u * self.len * len(self.count))
        return t * self.len + int(u * self.len)


def summed_table(tables, key):
    """The merge that adds capacities: one table whose blocks and exits are the seasons'
    sums, as if each season's households were different households (review 6's
    counterexample; kept as the rejected rule)."""
    events, exits = {}, {}
    for T in tables:
        for kj, n in T.blocks:
            events[kj] = events.get(kj, 0) + n
        for e, c in T.exits:
            exits[e] = exits.get(e, 0) + c
    return DepartureTable(events, exits, key)


def resolve_chain(tables, now, start, key, claimed, forward=True):
    """Claim a household's whole chain through the kept seasons (no births or deaths here:
    sizes chain exactly). `now` = current household sizes; `start` = ("now", i) for a
    household met now, or (t, h) for one met through a destination slot. From (t, h) the
    chain is claimed back to the first season and, with `forward`, on to the last and to
    an unclaimed current household of the size it ends with. Without `forward` (the
    rule as first written: "resolving that origin household later starts from h(s)") the
    later seasons are left unclaimed. Returns {t: (h, K, j), "now": i} or None if a season
    has no unclaimed index that fits (counted as exhausted)."""
    chain = {}

    def pick(cands, *k):
        cands = [c for c in cands if c not in claimed]
        if not cands:
            return None
        c = min(cands, key=lambda c: (h64("chain", key, *k, c), c))
        claimed.add(c)
        return c

    if start[0] == "now":
        if start in claimed:
            return None
        claimed.add(start)
        chain["now"] = start[1]
        last, size = len(tables), now[start[1]]
    else:
        t, h = start
        if start in claimed:
            return None
        claimed.add(start)
        (K, j), _ = tables[t].household(h)
        chain[t] = (h, K, j)
        last, size = t, K
        after = K - j
        if forward:
            for u in range(t + 1, len(tables)):
                T = tables[u]
                c = pick([(u, x) for (KK, jj), _ in T.blocks if KK == after
                          for x in T.indices_with(KK, jj)], "fwd", u)
                if c is None:
                    return None
                (KK, jj), _ = T.household(c[1])
                chain[u] = (c[1], KK, jj)
                after = KK - jj
            c = pick([("now", i) for i, n in enumerate(now) if n == after], "now")
            if c is None:
                return None
            chain["now"] = c[1]
    for u in range(last - 1, -1, -1):
        T = tables[u]
        c = pick([(u, x) for (KK, jj), _ in T.blocks if KK - jj == size
                  for x in T.indices_with(KK, jj)], "back", u)
        if c is None:
            return None
        (KK, jj), _ = T.household(c[1])
        chain[u] = (c[1], KK, jj)
        size = KK
    return chain


# ------------------------------------------- Great Person draw and its fallback (V§5)

def great_person_draw(cell, named, ages, key, fallback="nearest", rule="reserve"):
    """Draw a Great Person's attributes for one event.

    `cell` maps (reserve, age, origin) -> members; `named` maps (age, origin) -> named
    members (picks name only non-reserve people); `ages` = (lo, hi), the event's
    eligible ages. rule="reserve": the pool is the reserve's eligible members; if there
    are none, `fallback` says what happens: "nearest" (the reserve's members at the
    nearest age to the range, younger first on a tie) or "none". Either way it reads only
    the reserve's counts, which picks never touch. rule="anonymous" is the rejected
    sketch: the pool is the eligible members nobody has named, with a nearest-age
    fallback when all are named. Returns ((age, origin), how) or (None, reason): the
    reason is logged."""
    lo, hi = ages
    if rule == "reserve":
        pool = {(a, o): n for (r, a, o), n in cell.items() if r and n}
    else:
        pool = {}
        for (r, a, o), n in cell.items():
            free = n - (0 if r else named.get((a, o), 0))
            if free > 0:
                pool[(a, o)] = pool.get((a, o), 0) + free
    elig = {k: n for k, n in pool.items() if lo <= k[0] <= hi}
    how = "eligible"
    if not elig:
        if fallback == "none" or not pool:
            return None, "no eligible member" if pool else "pool empty"
        dist = lambda a: (lo - a if a < lo else a - hi, a)      # noqa: E731
        best = min(dist(a) for a, _ in pool)
        elig = {k: n for k, n in pool.items() if dist(k[0]) == best}
        how = "nearest age"
    r = h64("great", key) % sum(elig.values())
    for k in sorted(elig):
        if r < elig[k]:
            return k, how
        r -= elig[k]
    raise AssertionError
