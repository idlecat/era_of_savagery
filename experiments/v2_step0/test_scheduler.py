"""The scheduler's counterexamples (OVERALL_DESIGN §5.2, §11; VISION §8 equal-date delivery).

The baseline barrier needs none of these; they decide whether the pairwise extension may
be adopted. Each runs many seeded thread schedules and, where the docs reject a rule,
checks that the rejected rule fails the same case.
Run: python3 -m unittest discover -s experiments/v2_step0 -v
"""
import os
import random
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from scheduler import (YEAR, Barrier, Command, Deadlock, Node,  # noqa: E402
                       Pairwise, fingerprint, step)

SCHEDULES = 200


def prints(world, end, n=SCHEDULES, **kw):
    """Fingerprints of `n` thread schedules (thread counts 1-4)."""
    out = set()
    for k in range(n):
        out.add(fingerprint(Pairwise(world, end, sched=k, threads=1 + k % 4, **kw).run()))
    return out


class ZeroLookahead(unittest.TestCase):
    """Two mutually linked nodes, transfers due the moment a step ends."""
    W = {"A": Node("A", 90, 100, 200, out={"B": 0}),
         "B": Node("B", 90, 100, 200, out={"A": 0})}

    def test_promises_progress(self):
        ref = fingerprint(Barrier(self.W, 4 * YEAR).run())
        self.assertEqual(prints(self.W, 4 * YEAR), {ref})

    def test_horizon_rule_deadlocks(self):
        with self.assertRaises(Deadlock):
            Pairwise(self.W, 4 * YEAR, start_rule="reached").run()

    def test_unequal_steps_and_a_cycle(self):
        """Three nodes in a zero-lookahead cycle on 30, 90 and 360-day steps."""
        W = {"A": Node("A", 30, 100, 200, out={"B": 0}),
             "B": Node("B", 90, 100, 200, out={"C": 0}),
             "C": Node("C", YEAR, 100, 200, out={"A": 0})}
        self.assertEqual(len(prints(W, 3 * YEAR, n=100)), 1)


class EqualDateDelivery(unittest.TestCase):
    """Two senders and a receiver whose steps end on one date, transfers due exactly then;
    S2's link carries its first migrant only from day 90. The receiver admits arrivals
    in order against its room, so the order is part of the outcome."""
    W = {"S1": Node("S1", 90, 120, 500, out={"R": 0}),
         "S2": Node("S2", 90, 120, 500, out={"R": 0}, opens={"R": 90}),
         "R": Node("R", 90, 60, 75)}
    END = 2 * YEAR

    def first_shared(self, hist):
        """R's first step that takes transfers from both senders."""
        return [h for h in hist["R"] if {r[0][0] for r in h[3]} == {"S1", "S2"}][0]

    def test_both_in_canonical_order(self):
        ref = Barrier(self.W, self.END).run()
        self.assertEqual(prints(self.W, self.END), {fingerprint(ref)})
        s, f, reads, log, cmds, state = self.first_shared(ref)
        self.assertEqual(s, 180)                           # S2's first transfer, due at 180
        self.assertEqual({r[1] for r in log}, {s})         # all due exactly at the start
        self.assertEqual(log, tuple(sorted(log, key=lambda r: (r[1], r[0]))))

    def test_order_matters_here(self):
        """The case can fail: with room for five, two arrivals of four are admitted
        differently in the other order."""
        offered = [(("S1", 90, 90, "R"), 180, 4), (("S2", 90, 90, "R"), 180, 4)]
        a = step(1, self.W, "R", 180, 270, (70, 1.0), {}, offered, [])[2]
        b = step(1, self.W, "R", 180, 270, (70, 1.0), {}, offered[::-1], [])[2]
        self.assertEqual([r[2] for r in a], [4, 1])
        self.assertNotEqual(sorted(a), sorted(b))

    def test_past_senders_miss_a_first_link(self):
        fps = prints(self.W, self.END, start_rule="past")
        self.assertGreater(len(fps), 1)


class ContextRace(unittest.TestCase):
    """A reads hub B's context (B is no sender of A). A starts at T while B is still
    computing the step that ends at T: A must read B's snapshot at T in every schedule."""
    W = {"A": Node("A", 90, 100, 200, ctx=("B",)),
         "B": Node("B", 90, 100, 200),
         "C": Node("C", 30, 100, 200, ctx=("B",))}
    END = 3 * YEAR

    def test_versioned_reads(self):
        hist = Pairwise(self.W, self.END).run()
        self.assertEqual(len(prints(self.W, self.END)), 1)
        for s, f, reads, *_ in hist["A"]:
            self.assertEqual(dict(reads)["B"][0], s)       # B's snapshot at A's start
        for s, f, reads, *_ in hist["C"]:                  # C on 30-day steps: B's latest end
            self.assertEqual(dict(reads)["B"][0], s - s % 90)

    def test_latest_committed_races(self):
        self.assertGreater(len(prints(self.W, self.END, read_rule="latest")), 1)


def random_world(rng, steps=(90,)):
    names = "ABCDEF"
    W = {}
    for n in names:
        out = {m: rng.choice((0, 0, 30, 90)) for m in names if m != n and rng.random() < 0.4}
        ctx = tuple(m for m in names if m != n and m not in out and rng.random() < 0.2)
        opens = {m: rng.choice((0, 0, 180)) for m in out}
        W[n] = Node(n, rng.choice(steps), rng.randint(40, 160), rng.randint(120, 220),
                    out=out, ctx=ctx, opens=opens)
    return W


class AgainstBarrier(unittest.TestCase):
    """Random worlds (links with zero and positive delays, first links, context-only
    edges, dated commands). On the barrier's own step plan the pairwise engine must give
    the barrier's history bit for bit under every thread schedule; on mixed step lengths
    it must give one history under every schedule (it differs from the barrier's: step
    length is a resolution difference, §5.1)."""

    def test_same_plan_same_history(self):
        for w in range(8):
            rng = random.Random(w)
            W = random_world(rng)
            cmds = [Command(f"c{i}", rng.choice("ABCDEF"), rng.randrange(1, 3 * YEAR),
                            rng.choice((0.5, 2.0))) for i in range(4)]
            bar = Barrier(W, 3 * YEAR, seed=w, commands=cmds)
            ref = fingerprint(bar.run())
            self.assertEqual(prints(W, 3 * YEAR, n=40, seed=w, plan=bar.plan,
                                    commands=cmds), {ref}, w)

    def test_mixed_steps_one_history(self):
        for w in range(6):
            rng = random.Random(100 + w)
            W = random_world(rng, steps=(30, 90, 90, YEAR))
            cmds = [Command(f"c{i}", rng.choice("ABCDEF"), rng.randrange(1, 3 * YEAR),
                            rng.choice((0.5, 2.0))) for i in range(4)]
            self.assertEqual(len(prints(W, 3 * YEAR, n=40, seed=w, commands=cmds)), 1, w)


class Interactive(unittest.TestCase):
    """A zoomed settlement on day steps beside a quiet region on year steps, linked both
    ways at zero lookahead, with a hub they both read. Commands arrive while it runs, dated
    at the displayed date. The region must keep its year steps, no command may fall in a
    committed step, and a headless replay of the command log must give the same history."""
    END = 3 * YEAR

    def world(self):
        return {"Z": Node("Z", 1, 120, 200, out={"R": 0}, ctx=("H",)),
                "R": Node("R", YEAR, 400, 900, out={"Z": 0}, ctx=("H",)),
                "H": Node("H", 90, 300, 600, out={"R": 30})}

    def play(self, k):
        W = self.world()
        made = []

        def issue(H, rng):
            if H < self.END and rng.random() < 0.02:
                c = Command(f"k{len(made)}", rng.choice("ZZRH"), H, rng.choice((0.5, 2.0)))
                made.append(c)
                return [c]
            return []

        eng = Pairwise(W, self.END, sched=k, threads=1 + k % 3, horizon=True)
        hist = eng.play(issue, days_per_frame=1 + k % 5)
        return W, hist, made, eng

    def test_replay_and_steps(self):
        reruns = 0
        for k in range(12):
            W, hist, made, eng = self.play(k)
            reruns += eng.reruns
            self.assertEqual([h[1] for h in hist["R"]], [YEAR, 2 * YEAR, 3 * YEAR])
            self.assertEqual(len(hist["Z"]), self.END)
            replay = Pairwise(W, self.END, sched=999, commands=made).run()
            self.assertEqual(fingerprint(hist), fingerprint(replay), k)
            for c in made:                                 # each in exactly one step
                self.assertEqual(sum(c.id in h[4] for h in hist[c.node]), 1)
        self.assertGreater(reruns, 0)                      # computed-ahead steps re-run

    def test_command_never_lands_in_committed(self):
        eng = Pairwise(self.world(), self.END, horizon=True)
        eng.H = 100
        for _ in range(400):
            eng.tick()
        self.assertLessEqual(max(N["committed"] for N in eng.n.values()), 100)
        self.assertGreater(eng.n["Z"]["t"], 100)            # computed ahead, held back
        eng.command(Command("x", "Z", 100, 2.0))            # discards, never rolls back
        self.assertEqual(eng.n["Z"]["t"], eng.n["Z"]["committed"])
        with self.assertRaises(AssertionError):            # never dated before the display
            eng.command(Command("y", "Z", 99, 2.0))


if __name__ == "__main__":
    unittest.main()
