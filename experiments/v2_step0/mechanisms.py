"""The smallest machinery that can run each step-0 counterexample (OVERALL_DESIGN §12.2).

Each mechanism is written as the docs describe it. Where the docs replaced an earlier
rule because a review showed it wrong, the earlier rule is kept here as `old_*`, so
the tests can show that the counterexample actually catches it.
"""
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

def count_in(total, lo, hi, a, b, key):
    """How many of the `total` events falling in [lo, hi) fall in [a, b), splitting
    [lo, hi) in halves by keyed binomials down to single days. Only the splits a query
    needs are computed."""
    a, b = max(a, lo), min(b, hi)
    if a >= b or total == 0:
        return 0
    if a == lo and b == hi:
        return total
    mid = (lo + hi) // 2
    left = binomial(total, (mid - lo) / (hi - lo), "dyadic", key, lo, hi)
    return (count_in(left, lo, mid, a, b, key)
            + count_in(total - left, mid, hi, a, b, key))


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
