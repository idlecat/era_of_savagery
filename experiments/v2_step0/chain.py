"""Migration chains: identity along A -> B -> C (VISION §4, OVERALL_DESIGN §3.1, §6.2, §6.5).

A toy world of a few settlements. Every season people leave each settlement for the
others; a departure bin (o, d, t) is at once the departure record at o and an arrival
group at d. Each group carries two layouts over its slots (BinLayout: claim-stable):
- `prov`: where each slot came from at o ("native", or the arrival group/pool at o
  whose member moved on);
- `fate`: what became of each slot at d (blocks of ("onward", bin) and ("died", t),
  in date order, then "alive"; a new fate takes the first alive position).
An onward slot is linked to its previous slot by position: the j-th unclaimed slot of
bin X whose provenance is group g is the j-th unclaimed slot of g whose fate is
("onward", X). A pool (OVERALL_DESIGN §6.5) replaces old arrival groups at one place:
their unclaimed slots, their fates by date, matched greedily (mechanisms.pooled_match).

A person's id is the chain's root: the first movement id of an unnamed native, or the
id a native already had when named before leaving. Exposing anyone claims every slot
of their chain together (CLAIM = "chain": back to the root and forward to where they
are now). The replaced rules are kept to show they fail: CLAIM = "back" claims only
back to the root; ID = "movement" makes every movement a new person.
"""
from keyed import binomial, h64, hypergeom
from mechanisms import BinLayout, pooled_match, old_pooled_match

CLAIM = "chain"        # or "back"
ID = "root"            # or "movement"
POOL_MATCH = "dated"   # or "undated"


class Group:
    def __init__(self, world, o, d, t, prov_counts, seq0):
        self.key = (o, d, t)
        self.o, self.d, self.t = o, d, t
        self.n = sum(prov_counts.values())
        self.ids = [h64("slot", world.seed, o, d, seq0 + i) for i in range(self.n)]
        blocks = sorted(prov_counts.items(), key=lambda kv: repr(kv[0]))
        self.prov = BinLayout(self.n, [list(b) for b in blocks if b[1]] or [["-", 0]],
                              (world.seed, "prov") + self.key)
        self.fate = BinLayout(self.n, [["alive", self.n]], (world.seed, "fate") + self.key)
        self.pid = {}            # claimed slot -> person id
        self.claimed_fate = {}   # claimed slot -> fate label (None = alive)
        self.pool = None

    def fate_of(self, slot):
        if slot in self.claimed_fate:
            return self.claimed_fate[slot] or "alive"
        return self.fate.label_of(slot)

    def alive_anon(self):
        return sum(c for l, c in self.fate.blocks if l == "alive")

    def named_alive(self):
        return sorted(s for s, f in self.claimed_fate.items() if f is None)


class Pool:
    def __init__(self, world, d, members, t):
        self.key = ("pool", d, t)
        self.d = d
        self.members = members
        self.arrivals = []        # pool index -> (group, slot)
        self.fates = []           # (date, label), anonymous fates of the members
        for g in members:
            for slot in range(g.n):
                if slot not in g.pid:
                    self.arrivals.append((g, slot))
            for label, count in g.fate.blocks:
                if label != "alive":
                    self.fates += [(label[2] if label[0] == "died" else label[1][2], label)] * count
            g.pool = self
        self.pid = {}             # pool index -> person id
        self.claimed = {}         # pool index -> (date, label) or None (alive)
        self.pkey = (world.seed,) + self.key

    def match(self):
        arr = [(i, g.t) for i, (g, _) in enumerate(self.arrivals)]
        claimed = {i: f for i, f in self.claimed.items() if f is not None}
        alive_claimed = {i for i, f in self.claimed.items() if f is None}
        arr = [a for a in arr if a[0] not in alive_claimed]
        if POOL_MATCH == "undated":
            m = old_pooled_match(arr, self.fates, self.pkey)
        else:
            m = pooled_match(arr, self.fates, self.pkey, claimed)
        return m

    def perm_rank(self, i):
        from keyed import KeyedPerm
        return KeyedPerm(len(self.arrivals), "pool", self.pkey).perm(i)

    def alive_anon(self):
        return len(self.arrivals) - len(self.fates) - sum(1 for f in self.claimed.values() if f is None)

    def named_alive(self):
        return sorted(i for i, f in self.claimed.items() if f is None)


class World:
    def __init__(self, seed, places=("A", "B", "C"), natives=60, rate=0.04, death=0.01):
        self.seed = seed
        self.places = places
        self.natives = {p: natives for p in places}
        self.named_natives = {p: [] for p in places}   # pids named while at home
        self.groups = {p: [] for p in places}          # arrival groups at p (unpooled)
        self.pools = {p: [] for p in places}
        self.bins = {}                                  # key -> Group
        self.seq = {}
        self.rate, self.death = rate, death
        self.t = 0
        self.claims = []                                # (what, key, slot) log

    # ------------------------------------------------------------ atoms
    def atoms(self, p):
        """Provenance atoms resident at p: native, unpooled groups, pools."""
        out = {"native": self.natives[p]}
        for g in self.groups[p]:
            out[g.key] = g.alive_anon() + len(g.named_alive())
        for pl in self.pools[p]:
            out[pl.key] = pl.alive_anon() + len(pl.named_alive()) + sum(
                len(g.named_alive()) for g in pl.members)
        return out

    def atom(self, key):
        if key == "native":
            return None
        if key[0] == "pool":
            return next(pl for p in self.places for pl in self.pools[p] if pl.key == key)
        return self.bins[key]

    def resolve(self, key):
        """A provenance label as it is now: a pooled group's label is its pool."""
        a = self.atom(key)
        return a.pool if isinstance(a, Group) and a.pool else a

    def population(self, p):
        return sum(self.atoms(p).values())

    # ------------------------------------------------------------ history
    def step(self):
        t = self.t
        for o in self.places:
            # Deaths among migrants (a fate that is not a move).
            for key, n in sorted(self.atoms(o).items(), key=lambda kv: repr(kv[0])):
                if key == "native" or not n:
                    continue
                k = binomial(n, self.death, self.seed, "mdeath", o, key, t)
                self._fate(self.atom(key), k, ("died", o, t), t)
            # Departures, per destination.
            for d in self.places:
                if d == o:
                    continue
                atoms = self.atoms(o)
                total = sum(atoms.values())
                f = binomial(total, self.rate, self.seed, "flow", o, d, t)
                if not f:
                    continue
                from settlement import multi_hypergeom
                prov = multi_hypergeom({repr(k): v for k, v in atoms.items()}, f,
                                       (self.seed, "prov", o, d, t))
                prov = {k: prov[repr(k)] for k in atoms}
                seq0 = self.seq.get((o, d), 0)
                self.seq[(o, d)] = seq0 + f
                X = Group(self, o, d, t, {k: v for k, v in prov.items() if v}, seq0)
                self.bins[X.key] = X
                for key, k in prov.items():
                    if not k:
                        continue
                    if key == "native":
                        movers = self._native_departures(o, k, X)
                    else:
                        movers = self._fate(self.atom(key), k, ("onward", X.key), t)
                    for pid in movers:       # named movers: claim their onward slot
                        slot = self._first_unclaimed(X, key)
                        X.prov.claim(slot)
                        X.fate.claim(slot)
                        X.pid[slot] = pid
                        X.claimed_fate[slot] = None
                self.groups[d].append(X)
        self.t += 1

    def _first_unclaimed(self, X, key):
        cand = [s for s in range(X.n) if s not in X.pid and X.prov.label_of(s) == key]
        return min(cand, key=lambda s: X.prov.perm.perm(s))

    def _native_departures(self, o, k, X):
        named = self.named_natives[o]
        j = hypergeom(self.natives[o], len(named), k, self.seed, "nnamed", o, X.key)
        chosen = sorted(named, key=lambda pid: (h64("rank", self.seed, X.key, pid), pid))[:j]
        for pid in chosen:
            named.remove(pid)
        self.natives[o] -= k
        return chosen

    def _fate(self, G, k, label, t):
        """k members of atom G (a group or a pool) take fate `label` at t. Named members
        among them by the coupled split; returns the pids of the named movers."""
        if not k:
            return []
        if isinstance(G, Group) and G.pool:
            G = G.pool
        if isinstance(G, Pool):
            named = [("pool", i, G.pid[i]) for i in G.named_alive()] + [
                ("member", g, s, g.pid[s]) for g in G.members for s in g.named_alive()]
            n = G.alive_anon() + len(named)
        else:
            named = [("group", s, G.pid[s]) for s in G.named_alive()]
            n = G.alive_anon() + len(named)
        j = hypergeom(n, len(named), k, self.seed, "fnamed", G.key, label)
        chosen = sorted(named, key=lambda x: (h64("rank", self.seed, label, x[-1]), x[-1]))[:j]
        date = t
        for x in chosen:
            if x[0] == "pool":
                G.claimed[x[1]] = (date, label)
                G.fates.append((date, label))
            elif x[0] == "member":
                x[1].claimed_fate[x[2]] = label
            else:
                G.claimed_fate[x[1]] = label
        for _ in range(k - j):
            if isinstance(G, Pool):
                G.fates.append((date, label))
            else:
                G.fate.add_event(label, "alive")
        return [x[-1] for x in chosen] if label[0] == "onward" else []

    def pool(self, d, before):
        """Pool the arrival groups at d that arrived before season `before`."""
        old = [g for g in self.groups[d] if g.t < before]
        if not old:
            return None
        self.groups[d] = [g for g in self.groups[d] if g.t >= before]
        pl = Pool(self, d, old, self.t)
        self.pools[d].append(pl)
        return pl

    def name_native(self, p, tag):
        """Name a native at home (attach). Returns the pid."""
        assert self.natives[p] > len(self.named_natives[p])
        pid = h64("native", self.seed, p, tag)
        self.named_natives[p].append(pid)
        return pid

    # ------------------------------------------------------------ chains
    def _slots_with(self, G, label):
        """G's unclaimed slots whose fate is `label`, in G's own order."""
        if isinstance(G, Pool):
            m = G.match()
            out = [i for i, f in m.items() if f[1] == label and i not in G.claimed]
            return sorted(out, key=G.perm_rank)
        out = [s for s in range(G.n) if s not in G.pid and G.fate.label_of(s) == label]
        return sorted(out, key=lambda s: G.fate.perm.perm(s))

    def _onward_slots(self, X, G):
        """X's unclaimed slots whose provenance is (now) G, in X's provenance order."""
        out = [s for s in range(X.n) if s not in X.pid
               and X.prov.label_of(s) != "native" and self.resolve(X.prov.label_of(s)) is G]
        return sorted(out, key=lambda s: X.prov.perm.perm(s))

    def _as_pool(self, G, slot):
        """A slot of a pooled group as its pool index."""
        if isinstance(G, Group) and G.pool:
            return G.pool, G.pool.arrivals.index((G, slot))
        return G, slot

    def back(self, X, slot):
        """One step back from slot of group X: (previous atom, its slot) or None at a root."""
        if isinstance(X, Pool):
            X, slot = X.arrivals[slot]
        label = X.prov.label_of(slot)
        if label == "native":
            return None
        G = self.resolve(label)
        j = self._onward_slots(X, G).index(slot)
        prev = self._slots_with(G, ("onward", X.key))
        return G, prev[j]

    def forward(self, G, slot):
        """One step forward: (next group, slot) if this slot moved on, else None."""
        G, slot = self._as_pool(G, slot)
        f = G.match().get(slot, (None, "alive"))[1] if isinstance(G, Pool) else G.fate_of(slot)
        if not isinstance(f, tuple) or f[0] != "onward":
            return None
        X = self.bins[f[1]]
        j = self._slots_with(G, f).index(slot)
        return X, self._onward_slots(X, G)[j]

    def _claimed_pid(self, G, slot):
        if isinstance(G, Pool):
            if slot in G.pid:
                return G.pid[slot]
            g, s = G.arrivals[slot]
            return g.pid.get(s)
        return G.pid.get(slot)

    def expose(self, X, slot):
        """Name the person on slot `slot` of group X: the chain's root id. Claims the
        chain (CLAIM = "chain": both ways; "back": only back to the root)."""
        if ID == "movement":
            return X.ids[slot]
        pid = self._claimed_pid(X, slot)
        if pid is not None:
            return pid
        path = [(X, slot)]
        while True:
            step = self.back(*path[-1])
            if step is None:
                break
            G, s = step
            pid = self._claimed_pid(G, s)
            path.append((G, s))
            if pid is not None:
                break
        if pid is None:
            G, s = path[-1]
            pid = G.ids[s] if isinstance(G, Group) else G.arrivals[s][0].ids[G.arrivals[s][1]]
        if CLAIM == "chain":
            while True:
                step = self.forward(*path[0])
                if step is None:
                    break
                path.insert(0, step)
        for G, s in path:
            G, s = self._as_pool(G, s) if not (isinstance(G, Group) and G.pool and s in G.pid) else (G, s)
            self._claim(G, s, pid)
            if isinstance(G, Pool):            # its member's provenance slot too
                g, gs = G.arrivals[s]
                if gs not in g.pid:
                    g.prov.claim(gs)
                    g.pid[gs] = pid
        return pid

    def _claim(self, G, s, pid):
        if isinstance(G, Pool):
            if s in G.pid:
                return
            m = G.match()
            G.claimed[s] = m.get(s)
            G.pid[s] = pid
            return
        if s in G.pid:
            return
        f = G.fate.label_of(s)
        G.prov.claim(s)
        G.fate.claim(s)
        G.pid[s] = pid
        G.claimed_fate[s] = None if f == "alive" else f

    # ------------------------------------------------------------ checks
    def living_ids(self):
        """Every living migrant's id at every place, by a dry walk (no claims)."""
        ids = []
        for p in self.places:
            for g in self.groups[p]:
                for s in range(g.n):
                    if g.fate_of(s) == "alive":
                        ids.append(self._dry_root(g, s))
            for pl in self.pools[p]:
                m = pl.match()
                for i in range(len(pl.arrivals)):
                    if i not in m and pl.claimed.get(i, None) is None:
                        ids.append(self._dry_root(pl, i))
                for g in pl.members:
                    for s in g.named_alive():
                        ids.append(g.pid[s])
        return ids

    def _dry_root(self, G, s):
        while True:
            pid = self._claimed_pid(G, s)
            if pid is not None:
                return pid
            if isinstance(G, Pool):
                G, s = G.arrivals[s]
            step = self.back(G, s)
            if step is None:
                return G.ids[s]
            G, s = step

    def chronology(self, X, slot):
        """Arrival date <= departure date at every step back from the slot."""
        while True:
            step = self.back(X, slot)
            if step is None:
                return True
            G, s = step
            arrived = G.arrivals[s][0].t if isinstance(G, Pool) else G.t
            if arrived > X.t:
                return False
            if isinstance(G, Pool):
                G, s = G.arrivals[s]
            X, slot = G, s
