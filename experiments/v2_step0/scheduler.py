"""The scheduler (OVERALL_DESIGN §5.2): the global barrier and the pairwise extension.

A toy world of nodes whose steps are pure functions of their inputs: their own state, the
transfers due in the step (applied in canonical order against a capacity, so order
matters), neighbours' contexts at a stated version, and the commands dated in the step.
Each engine records what every committed step read and produced; the fingerprint of that
history is what must agree.

`Barrier` is the baseline: every node steps [T, T+D) together, cut by any command date;
compute, exchange, commit.

`Pairwise` runs the extension under a *thread schedule*: a seeded random choice, at every
tick, among the actions that may run (plan a step and announce its end, start a step,
finish it, commit it), with at most `threads` steps running at once. Starting reads
contexts and takes the transfers due; finishing computes. Between the two anything else
may run, which is where the races are. Switches keep the rules the docs reject:
- `start_rule`: "promise" (rule 3: every potential sender has announced an end at or past
  this step's end), "reached" (the plain horizon rule: every potential sender has reached
  it; deadlocks at zero lookahead), "past" (potential senders = nodes that have sent
  before; misses a first link);
- `read_rule`: "version" (a neighbour's snapshot at its latest announced step end at or
  before the start, waited for), "latest" (whatever it has committed).

With `horizon=True` it is interactive: a displayed date H advances, steps are computed as
far ahead as their inputs allow but committed only up to H, and commands are issued at H
while it runs. A command discards its node's computed, uncommitted steps that it falls in
or before, and the steps are re-run with it; nothing committed is ever touched.
"""
import random

from keyed import binomial, h64

YEAR = 360


class Node:
    def __init__(self, nid, step, pop, cap, out=None, ctx=(), opens=None):
        self.id = nid
        self.step = step                 # step length in days
        self.pop0 = pop
        self.cap = cap                   # room for arrivals: they are admitted in order
        self.out = dict(out or {})       # receiver -> delay (0 = zero lookahead)
        self.ctx = tuple(ctx)            # context-only sources (not senders)
        self.opens = dict(opens or {})   # receiver -> first date the link carries anyone


class Command:
    def __init__(self, cid, node, date, mult):
        self.id, self.node, self.date, self.mult = cid, node, date, mult


def sources(world, n):
    """Whose context a step of n reads: its receivers (pull) and its context sources."""
    return sorted(set(world[n].out) | set(world[n].ctx))


def senders(world, n):
    """Potential senders: every node with a transport link to n, whether or not it has sent."""
    return sorted(m for m in world if n in world[m].out)


def plan_of(world, end, cuts=()):
    """Each node's step boundaries: multiples of its step, plus `cuts` (shared dates)."""
    plans = {}
    for n, node in world.items():
        b = set(range(0, end + 1, node.step)) | {end} | {c for c in cuts if 0 < c < end}
        plans[n] = sorted(b)
    return plans


def step(seed, world, n, s, f, state, reads, incoming, cmds):
    """One step of n over [s, f). Pure: the same inputs give the same outputs.
    state = (pop, mult); reads = {source: (version, pop)}; incoming sorted canonically;
    cmds = n's commands dated in [s, f). A command inside the step re-opens it: the rest
    is drawn from its date with a key that names it."""
    node = world[n]
    pop, mult = state
    log = []
    for rid, due, k in incoming:                     # canonical order, against capacity
        took = min(k, max(0, node.cap - pop))
        pop += took
        log.append((rid, due, took))
    cuts = sorted({s, f} | {c.date for c in cmds if s < c.date < f})
    out, applied = [], ()
    for a, b in zip(cuts, cuts[1:]):
        for c in cmds:
            if c.date == a:
                mult, applied = c.mult, applied + (c.id,)
        dt = (b - a) / YEAR
        key = (seed, n, a, b, applied)
        hub = sum(v[1] for j, v in reads.items() if j in node.ctx)
        born = binomial(pop, 0.04 * dt * (1 + (hub % 5) / 8), *key, "born")
        died = binomial(pop, 0.03 * dt, *key, "died")
        pop += born - died
        for j in sorted(node.out):
            if node.opens.get(j, 0) > a:
                continue
            pull = 1.5 if reads[j][1] < pop else 0.75
            k = binomial(pop, min(1.0, 0.25 * mult * dt * pull), *key, "to", j)
            if k:
                pop -= k
                out.append(((n, s, a, j), j, f + node.out[j], k))
    return (pop, mult), out, tuple(log)


class Barrier:
    """The baseline: every node steps the same interval, compute, exchange, commit."""

    def __init__(self, world, end, seed=1, commands=(), cuts=()):
        self.world, self.end, self.seed = world, end, seed
        self.commands = sorted(commands, key=lambda c: (c.date, c.id))
        cut = set(cuts) | {c.date for c in self.commands}
        self.plan = plan_of(world, end, cut)
        self.bounds = sorted(set().union(*self.plan.values()))

    def run(self):
        world = self.world
        state = {n: (world[n].pop0, 1.0) for n in world}
        snap = {(n, 0): world[n].pop0 for n in world}
        pending = []                                  # delivered transfers
        hist = {n: [] for n in world}
        for T, U in zip(self.bounds, self.bounds[1:]):
            buf = []
            new = {}
            for n in sorted(world):                   # compute: any order, own books only
                inc = sorted((t for t in pending if t[1] == n and T <= t[2] < U),
                             key=lambda t: (t[2], t[0]))
                reads = {j: (T, snap[(j, T)]) for j in sources(world, n)}
                cmds = [c for c in self.commands if c.node == n and T <= c.date < U]
                new[n], out, log = step(self.seed, world, n, T, U, state[n], reads,
                                        [(t[0], t[2], t[3]) for t in inc], cmds)
                buf += out
                hist[n].append((T, U, tuple(sorted((j, v) for j, v in reads.items())), log,
                                tuple(c.id for c in cmds), new[n]))
            buf.sort(key=lambda t: (t[2], t[0]))      # exchange
            pending += buf                            # commit
            for n in world:
                state[n] = new[n]
                snap[(n, U)] = new[n][0]
        return hist


def fingerprint(hist):
    return h64(tuple((n, tuple(h)) for n, h in sorted(hist.items())))


class Deadlock(Exception):
    pass


class CommittedStep(Exception):
    """A command fell inside a committed step."""


class Pairwise:
    def __init__(self, world, end, seed=1, sched=0, threads=3, start_rule="promise",
                 read_rule="version", plan=None, commands=(), horizon=False):
        self.world, self.end, self.seed = world, end, seed
        self.rng = random.Random(("schedule", sched).__repr__())
        self.threads = threads
        self.start_rule, self.read_rule = start_rule, read_rule
        self.plan = plan or plan_of(world, end)
        self.commands = list(commands)
        self.horizon = horizon
        self.H = 0 if horizon else end
        self.n = {}
        for n in world:
            self.n[n] = dict(
                t=0,                 # computed through t (privately when interactive)
                promise=0,           # end of the step after the last committed one, once planned
                running=None,        # (s, f, reads, incoming)
                computed=[],         # finished, not committed: (s, f, record, state, out)
                committed=0,
                state=(world[n].pop0, 1.0),        # private, through t
                cstate=(world[n].pop0, 1.0),       # committed
                snap={0: world[n].pop0},           # committed snapshots
                hist=[],
                sent_to=set(),       # receivers this node has delivered to
            )
        self.delivered = []          # committed transfers (rid, to, due, k)
        self.reruns = 0

    # --- the protocol -------------------------------------------------------------
    def _next(self, n, t):
        p = self.plan[n]
        return p[p.index(t) + 1]

    def _sender_ready(self, m, f):
        """May a receiver's step ending at f start, as far as sender m is concerned?"""
        M = self.n[m]
        if self.start_rule == "reached":
            return M["committed"] >= f
        # "promise": nothing from m not yet delivered is due before f. Its uncommitted
        # steps start at its committed date; the first ends at the promise once planned
        return M["promise"] >= f

    def _read(self, j, s):
        """(version, pop) of j for a step starting at s, or None to wait."""
        J = self.n[j]
        if self.read_rule == "latest":
            v = max(d for d in J["snap"] if d <= s)
            return v, J["snap"][v]
        if not J["promise"] > s and J["committed"] <= s:
            return None                               # j has not announced past s
        v = max(b for b in self.plan[j] if b <= s)    # its latest boundary at or before s
        if v not in J["snap"]:
            return None                               # announced, not committed yet
        return v, J["snap"][v]

    def _can_start(self, n):
        N = self.n[n]
        if N["running"] or N["t"] >= self.end or len(self._running()) >= self.threads:
            return None
        s = N["t"]
        f = self._next(n, s)
        if N["promise"] <= N["committed"] and N["t"] == N["committed"]:
            return None                               # plan first
        for m in senders(self.world, n):
            if self.start_rule == "past" and n not in self.n[m]["sent_to"]:
                continue
            if not self._sender_ready(m, f):
                return None
        reads = {}
        for j in sources(self.world, n):
            r = self._read(j, s)
            if r is None:
                return None
            reads[j] = r
        return s, f, reads

    def _running(self):
        return [n for n in self.n if self.n[n]["running"]]

    def actions(self):
        acts = []
        for n in sorted(self.n):
            N = self.n[n]
            if N["promise"] <= N["committed"] and N["committed"] < self.end:
                acts.append(("plan", n))
            if N["running"]:
                acts.append(("finish", n))
            elif self._can_start(n):
                acts.append(("start", n))
            if N["computed"] and N["computed"][0][1] <= self.H:
                acts.append(("commit", n))
        return acts

    def do(self, act, n):
        N = self.n[n]
        if act == "plan":
            N["promise"] = self._next(n, N["committed"])
        elif act == "start":
            s, f, reads = self._can_start(n)
            inc = sorted((t for t in self.delivered if t[1] == n and s <= t[2] < f),
                         key=lambda t: (t[2], t[0]))
            N["running"] = (s, f, reads, [(t[0], t[2], t[3]) for t in inc])
        elif act == "finish":
            s, f, reads, inc = N["running"]
            cmds = sorted((c for c in self.commands if c.node == n and s <= c.date < f),
                          key=lambda c: (c.date, c.id))
            state, out, log = step(self.seed, self.world, n, s, f, N["state"], reads, inc, cmds)
            rec = (s, f, tuple(sorted(reads.items())), log, tuple(c.id for c in cmds), state)
            N["computed"].append((s, f, rec, state, out))
            N["state"], N["t"], N["running"] = state, f, None
            if not self.horizon:
                self.do("commit", n)
        elif act == "commit":
            s, f, rec, state, out = N["computed"].pop(0)
            N["hist"].append(rec)
            N["snap"][f] = state[0]
            N["cstate"], N["committed"] = state, f
            for t in out:
                self.delivered.append(t)
                N["sent_to"].add(t[1])
            if N["computed"]:                         # computed ahead: already planned
                N["promise"] = N["computed"][0][1]
            elif N["t"] > f or N["running"]:
                N["promise"] = self._next(n, f)

    def tick(self):
        acts = self.actions()
        if not acts:
            return False
        self.do(*self.rng.choice(acts))
        return True

    def done(self):
        return all(N["committed"] >= self.end for N in self.n.values())

    def run(self):
        while not self.done():
            if not self.tick():
                raise Deadlock({n: (N["t"], N["promise"]) for n, N in self.n.items()})
        return {n: N["hist"] for n, N in self.n.items()}

    # --- interactive ----------------------------------------------------------------
    def command(self, cmd):
        """A command issued now, dated at or after the displayed date."""
        assert cmd.date >= self.H
        N = self.n[cmd.node]
        if N["committed"] > cmd.date:
            raise CommittedStep(cmd.id)
        self.commands.append(cmd)
        keep = [c for c in N["computed"] if c[1] <= cmd.date]
        dropped = len(N["computed"]) - len(keep)
        if dropped or (N["running"] and N["running"][1] > cmd.date):
            self.reruns += dropped + (1 if N["running"] else 0)
            N["computed"] = keep
            N["running"] = None
            N["t"] = keep[-1][1] if keep else N["committed"]
            N["state"] = keep[-1][3] if keep else N["cstate"]

    def play(self, issue, days_per_frame=1, work=(0, 6)):
        """Advance the displayed date a frame at a time; between frames the threads do a
        random amount of work. `issue(H, rng)` returns the commands the player gives now."""
        while not self.done():
            for cmd in issue(self.H, self.rng):
                self.command(cmd)
            for _ in range(self.rng.randint(*work)):
                if not self.tick():
                    break
            if self.H < self.end:
                self.H = min(self.end, self.H + days_per_frame)
            elif not self.done() and not self.tick():
                raise Deadlock({n: (N["t"], N["promise"]) for n, N in self.n.items()})
        return {n: N["hist"] for n, N in self.n.items()}
