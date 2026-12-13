# The turn model: tasks, write rules and parallel turns

Written 2026-11-30, after a report: with 300+ people the game becomes very slow, and the
sim uses one core of ten.

## 1. Baseline before parallel turns

- **The tick is serial.** `sim._tick()` walks `units` in order and calls `update_unit()`
  on each (every other tick for people out of danger: rules.json `lod`, `sim.hot()`).
  Each person reads the live state left by the people before them in the same tick and
  writes to it at once: the stores (`stock`), node claims, the Steward's hand count,
  culture drift (`evo.drift`), practice (`evo.practice`), the food ledger (`note_food`),
  signals.
- **Cost.** `tools/perf.gd`: 10.2 ms a tick at 200 people, 14–16 ms at 300, 23 ms at 500
  (editor binary). `main.gd` runs 20 ticks a game second, and each frame runs all the
  ticks its game time needs. At 300 people that is ~0.3 s of CPU per real second at 1×,
  ~1.2 s at 4× and ~3.6 s in the night fast-forward (12×): the game cannot keep up,
  frames take ~120 ms and it stutters. Most of the cost is GDScript running many small
  per-person rules (`update_unit` ~70 µs a person), not one bad loop.
- **One core.** The only other thread is audio rendering (`audio.gd`, `WorkerThreadPool`).

### 1.1 What threads can do in GDScript (measured, 2026-11-30, M-series, 8+2 cores)

Throwaway probes ran the same work on 1 to 8 threads; results were identical for every
thread count.

| Work on each thread | Editor binary | Release export, 8 raw threads |
|---|---|---|
| Inline math | 2.5× | 7.4× |
| A GDScript **static** function on per-thread data | 0.9–1.1× | 7.5× |
| Methods on a per-thread object | 0.9× | 6.0× |
| Methods on **one shared object** (`sim.x()`, `u.x()`) | 0.7× | 0.12× (8× slower) |
| Today's queries as written (`D.river_dist`, `sim.near_warmth`, `units_near`, `RULES[...]`) | 1.0–1.3× | — |

What follows from it:

1. **The editor binary does not run GDScript calls in parallel** (its debug build
   tracks every call, which serialises the threads). Only a release export scales. The
   editor, the tests and the tools still run the parallel code correctly, at serial
   speed. The release build is also ~1.3–1.5× faster on one core (measured on the
   probes, not yet on the tick).
2. **Workers must not touch the sim's objects, not even to read.** Calls on one shared
   object from several threads collapse. No lock is involved: merely touching a shared
   object from several threads is the cost. Every rule written as `sim.foo()`,
   `u.bar()` or `RULES[...]` is off-limits inside a worker.
3. **What scales is static functions over packed arrays**: each worker copies its
   inputs (`PackedVector2Array`, `PackedFloat32Array`...) into locals once, runs static
   functions and writes to its own output.
4. **Our own persistent threads, not `WorkerThreadPool`.** With the project's settings
   `add_group_task` topped out at ~2.5× even for pure math; long-lived threads woken by a
   `Semaphore` reached 7.4×.

## 2. The model

**A person does a task until it is finished or something aborts it.** Deciding is rare
and serial; carrying on is common, local and parallel.

### 2.1 State, split two ways

Splitting the state does not avoid congestion: in this design no thread waits on
another, and the measured cost (1.1, point 2) comes from touching shared objects at all,
which only the snapshot removes. The splits serve two other ends.

**By who may write it: the write rules, for correctness and determinism.**

| Rule | What | How it is written |
|---|---|---|
| **Owner only** | one person's own state: position, hunger, hp, fatigue, morale, sickness, load, the task's progress | in place, by the worker that steps that person; never contested |
| **Additive delta** | practice, culture drift, lore, yields into the stores, the food ledger's lines | a delta into the chunk's buffer, summed in chunk order in COMMIT |
| **Settled in COMMIT** | anything that must not go below zero or be taken twice: eating from the store, spending, a node's amount, a beast's hp, a bed | the worker reports a *request*; COMMIT grants it in `units` order against the live value and clamps (300 people each seeing 1 food in the snapshot must not eat 300) |
| **Claims** | a tree, a bush, a site, a field, a target | taken in the serial DECIDE step and held for the task's life (as `sim.node_claims()` does now); since claims are serial, a thing is contested only when it runs out mid-task, which comes back as an event |

**By how often it changes: the change-rate tiers, to keep the serial snapshot cheap.**
Whatever runs on the main thread caps the speed-up, so the copy each turn must stay small.

| Tier | What | Packed |
|---|---|---|
| **Static** | river segments (`D._sa/_sb/_sr` already), walls and gates, warmth sources, the cells buildings see, homes | when they change (`buildings_changed()`, `homes_changed()`, `sites_changed()`), not each turn |
| **Global factors** | `hz.hunger_mult()`, `inv.mul("hunger")`, `soc.hunger_mult()`, traditions in force, cold rates, darkness, flood width, the configs' tuning numbers | once a turn: a few dozen numbers. Today `unit_needs()` asks for each of these per person |
| **Per person** | the owner-only fields | once a turn: the only O(n) copy, and none at all once the fields live in the arrays (4) |

### 2.2 A task

A task is today's `u.job` with three things made explicit:

- **Its claim**: what it holds (a node, a site, a bed, a target), taken when it is
  decided and given back when it ends.
- **Its progress**: a pure step, `(local, snapshot, dt) → (local', deltas, requests,
  events)`: walk, chop, pick, eat, heal. Events are codes: `node_empty`, `arrived`,
  `done`.
- **Its abort conditions**: data, not code, in the shape the contracts use already
  (`enemy_attack`, `hp_below_N%`): under attack, freezing, starving, flood, darkness for
  day-only work, the target gone, the claim used up, and its time up (`max_duration`,
  which ends the task rather than aborting it: section 7). Configured per task type in a
  rules file; code provides the named conditions as kernels (section 4).

Resuming after an abort stays as it is: `set_aside()` / `end_errand()` and `resume_job`.

### 2.3 The turn

```
1. SNAPSHOT  (main thread)  pack the global factors and the per-person fields
2. CHECK     (parallel)     everyone, every turn: does an abort condition hold? → reason or none
3. APPLY     (main thread)  aborts, in units order: set_aside, react.trigger, release claims
4. DECIDE    (main thread)  the free (task done or aborted): choose the next task, serially
5. PROGRESS  (parallel)     everyone due this turn (LOD): step the task → own fields, deltas,
                            requests, events
6. COMMIT    (main thread)  sum the deltas in chunk order; grant the requests in units order,
                            clamped; apply damage and the hard transitions it causes (death,
                            flight) the same turn; handle events (node empty, done); births,
                            deaths, spawns and removals; signals, log lines, popups in units order
```

- **Deciding stays serial and stays as it is.** In the 300-person profile `find_node` ran
  1.7 times a tick and `hands_now` 1.2: a couple of decisions per tick out of 300. Each
  decision sees the hands already counted, exactly as the Steward works today
  (`society.choose_for()`, `set_to_work()`, `trade_pays()`), so the allocation rule
  (the invisible hand, `docs/society.md`) is unchanged, and there is no herding (everyone
  rushing to the same best-paid work from one snapshot).
- **The snapshot is stale within a turn, on purpose.** Two people walking to the same
  spot or drawing on the same node both see the state before the turn. Movement is not
  exclusive, so that is harmless; what is exclusive goes through the "settled in COMMIT"
  rule, and a thing used up becomes an event that the next CHECK turns into an abort.
- **Reactions are one turn late.** "Someone screams, a neighbour runs to help" happens
  one 0.05 s turn later. Fights become simultaneous: two fighters can kill each other in
  the same turn.

### 2.4 Level of detail

Today a calm person is updated every `lod.every` ticks with that many times the step,
and anything urgent (a hit sets `last_hit_t`, so `hot()`) makes them update every tick.
In the turn the two halves are split:

- **CHECK runs for everyone every turn**, whatever their LOD. It is cheap and parallel,
  and an interrupt (attacked, hp below a line, the target gone, the flood) must not wait
  up to `lod.every` turns.
- **PROGRESS keeps the LOD rhythm**: a calm person is stepped every `lod.every` turns with
  `dt × lod.every`, which suits continuous rates (hunger, walking, chopping). A person
  whose CHECK found an abort, or who is `hot()`, is stepped every turn.

## 3. Determinism

The game must play the same from the same seed for any number of threads
(`test_determinism`, `tools/replay.gd`).

- **Kernels are pure**: they read the snapshot and their own person, write only their
  chunk's outputs. Same floating-point operations in the same order give the same bits
  (the probes confirmed it).
- **Fixed chunks.** People are split into chunks of a fixed size (e.g. 64) whatever the
  thread count. Each chunk sums its own deltas; COMMIT adds the chunk sums in chunk
  order. Float addition depends on order, so this is what makes 1 thread and 8 threads
  give the same game.
- **No global RNG in a kernel.** Randomness comes from a hash of `(game seed, person id,
  turn number)`, like the weapon knacks (`arms.gd`). The global `randf()` is used only
  on the main thread.
- **Everything with an order is on the main thread**: aborts, decisions, requests,
  events, signals, deaths, in `units` order.
- **A test** plays the same seeded game with `--threads=1` and `--threads=4` and compares
  the save's hash day by day (as `tools/replay.gd` does). In the editor binary both run
  at serial speed, but the threads are real, so the test checks the threading too.

## 4. In GDScript

- **Per-person fields as packed arrays.** Kernels read a structure of arrays
  (`pos: PackedVector2Array`, `hunger: PackedFloat32Array`, `task: PackedInt32Array`...),
  never `E.Unit`. Step 1 mirrors the fields each turn (pack in SNAPSHOT, unpack in
  COMMIT); once the copy shows in the profile, the fields move into the arrays for good
  and `E.Unit` reads them by index. Saving keeps working either way (the arrays are
  lowercase script vars, so `save_game.gd` saves them).
- **Packed arrays are values, not references.** `var a := hunger; a[i] = x` writes into
  a copy, and the write is lost without an error; a getter that returns a packed array
  returns a copy too. So a worker never writes into a shared packed array: each chunk
  builds its own output arrays and stores them into a slot of a plain `Array` (a
  reference type), `results[chunk] = out`, which COMMIT reads. Inputs are copied into
  locals once per chunk, not per person.
- **Indices are frozen for the turn.** A person's index is their place in `units` at
  SNAPSHOT. Births, newcomers, deaths that remove someone from a list, spawns and the
  predators' `filter()` all wait for COMMIT, so no index moves mid-turn. The tables that
  rebuild themselves when a list changes (`unit_by_id()`, `node_by_id()`) are rebuilt
  there, never inside a worker.
- **Kernels are static functions** in their own scripts (`scripts/turn/*.gd`): no `sim`,
  no `self` state, no `RULES[...]`. Their tuning numbers come in the snapshot, copied
  once a turn from the configs, so the rules stay data (CLAUDE.md, configuration over
  hardcoding).
- **Intents, requests and outcomes are numbers**, not dictionaries: an action code, a
  target id, amounts, an event code per person.

### 4.1 The workers

- **N persistent `Thread`s**, started with the sim and stopped in `sim.dispose()`
  (`test_dispose` checks nothing is left; a stop flag, one post to each worker's start
  semaphore, then `wait_to_finish()`).
- **One phase at a time.** For CHECK and PROGRESS, the main thread sets the phase and the
  snapshot, posts each worker's own *start* semaphore once, then waits on one *done*
  semaphore N times. A worker runs the phase, posts *done* once, and waits on its start
  semaphore again. No worker can run ahead into the next phase: it cannot start until
  the main thread posts again, and the main thread posts only after all N are done.
- **Chunks are assigned, not taken.** Worker `t` runs chunks `t, t+N, t+2N...`: no
  shared counter, no mutex. Results go to fixed slots by chunk, so which worker ran a
  chunk does not matter.
- **How many.** `--threads=N` overrides; the default is the performance cores
  (`OS.get_processor_count()` counts all cores, efficiency ones too, so leave a couple
  for the main thread and the renderer: `max(1, cores - 2)`). `N = 1` runs the phases
  inline on the main thread with no threads at all. In a debug build (`OS.is_debug_build()`:
  the editor, the tests, the tools) the threads bring no speed (1.1, point 1); the
  default there is 1, and the determinism test sets 4 explicitly. Headless and exported
  builds use the same code.
- **Only as many as the work is worth.** Waking cores costs more than it gains on small
  work: in the release build at 300 people, a 0.08 ms phase spread over 8 threads made
  the whole tick 0.5–0.7 ms *slower* (the phase itself took no longer: waking seven
  cores each tick slows the main thread's work elsewhere in the tick; 2 threads did
  not). So the runner measures each kernel's cost per person on one thread as it runs
  and gives a phase one thread per `MIN_US_PER_THREAD` (150 µs) of it, at most the
  thread count and the chunks, and wakes only those workers. A kernel's first run is on
  one thread. The outputs are the same for any count, so a choice made from the clock
  cannot change the game. `set_threads(n, true)` forces every phase onto `n` (the test).

## 5. What it changes

- **Replays.** PROGRESS reads the snapshot, not the state left by the person before, so
  the replay fingerprints change once per migration step. Decisions keep their serial
  behaviour, so the balance should move little: after each step run the metrics and the
  balance canary (`tools/metrics.gd --baseline`), and write a new baseline if they hold.
- **A game master** sees nothing new: the verbs (`story.run()`, `set_to_work`,
  `react.trigger`) are main-thread calls applied between turns, and the signals come
  out in COMMIT in a fixed order.
- **Expected gain** (release build, 300–500 people): CHECK and PROGRESS are nearly all of
  today's per-person cost (needs, warmth, cold, healing, movement, routing, `_night_rest`,
  `hot()`). What stays serial is SNAPSHOT, DECIDE (a couple per turn), COMMIT, and the
  systems that run once a turn (hazards, rivals, the director, the Steward). To be
  measured, not promised: step 0 makes it measurable.

## 6. Steps

Each step: the replay fingerprints change once, the suite passes, a metrics run holds its
bands, and the tick is timed in a release export against the same step's serial build.

0. **A timing harness for the release build.** Release templates refuse `--path`,
   `--main-pack` and `--script`, so `tools/perf.gd` cannot run there; the exported game
   still reads its own arguments (`OS.get_cmdline_user_args()`). A `--bench=300,500
   [--secs=10] [--threads=N]` flag in `main.gd` runs `perf.gd`'s measurement (seeded The
   Ford grown to N people, warmed up, timed) and prints and quits. First numbers: today's
   serial tick in the release build, the baseline every later step is compared with
   (the editor's 14–16 ms at 300 and 23 ms at 500 are not comparable).

   *Done 2026-11-30* (`tools/bench.gd`, shared with `tools/perf.gd`; `main.gd --bench`).
   Exported with the `macOS` preset to a scratch folder and run as
   `"Era of Savagery.app/Contents/MacOS/Era of Savagery" --headless -- --bench=200,300,500 --secs=10`
   on the same machine, against `$GODOT --headless --path . -- --bench=...` on the same tree:

   | People | Editor binary | Release export | Release faster by |
   |---|---|---|---|
   | 200 | 8.76 ms | **6.86 ms** | 1.28× |
   | 300 | 12.98 ms | **10.04 ms** | 1.29× |
   | 500 | 21.23 ms | **16.59 ms** | 1.28× |

   The release column is the serial baseline. (The editor's 12.98 ms at 300 against
   section 1's 14–16 ms is run-to-run spread on a busy machine, ~10%: compare runs made
   back to back.)
1. **The frame.** The turn's phases in `_tick()`, the snapshot, the workers, fixed
   chunks, delta sums and requests. Personal needs as the first kernel: hunger, warmth,
   cold, healing, sickness. The food bite from the store becomes a request settled in
   COMMIT. The determinism test (1 thread against 4).

   *Done 2026-11-30, the frame and the warmth kernel* (`scripts/turn/turn.gd`,
   `scripts/turn/needs.gd`, `sim._warmth_phase()`, `test_turn_threads`):
   - The runner as in §4.1, with the spread of the bullet above. `--threads=N` for the
     game, `--bench` and `tools/replay.gd`.
   - The first kernel is the part of a person's needs that is pure: whether they stand
     within a fire's reach, worked out for everyone before anyone moves, on packed
     arrays (the fire grid that `near_warmth()` keeps, as a packed copy). The rest of the
     needs (eating from the store, herbs, cold and fever damage, healing, practice) stays
     where it was, in the person's own serial step, which reads the phase's answer while
     it still holds (same person, same place, no building changed since: else it asks
     `near_warmth()` afresh). So eating and damage keep their order against everyone
     else's work, and the games stay **the same to the last bit**: the replay
     fingerprints (five games, three days) are unchanged at 1 thread and at 4, and
     `test_turn_threads` plays a 150-person town on 1 and 4 forced threads to the same
     hash. Moving eating to a COMMIT request is left for step 4, with the other takes
     from shared stores.
   - **Measured (release, 8+2 cores):** at 300 people the phase is 0.08 ms of a 10.1 ms
     tick and stays on one thread (not worth spreading): the tick is unchanged from the
     step-0 baseline. At 1000 people (35.8 ms a tick) the phase spreads to 2 threads, 0.30
     → 0.18 ms.
   - **What it taught:** the editor's profiler put `near_warmth` at 0.83 ms a tick at 300
     people; in the release build the same work is 0.08 ms. The profiler's per-call
     overhead swamps small functions (CLAUDE.md warns of it), so it is no guide to which
     work is worth a kernel. Before choosing the next kernels, time the release tick by
     its parts (the systems in `_tick()` and the parts of `update_unit()`, with
     `Time.get_ticks_usec()` counters reported by `--bench`): a kernel pays only if its
     work is a real share of the release tick.
1b. **Where the release tick goes** (*done 2026-11-30*: `--bench=N --parts`, timers in
   `_tick()` and round the shared helpers, off unless `sim._cache_parts_on`). Release
   build, 1 thread:

   | Part | 300 people | 1000 people | Per call |
   |---|---|---|---|
   | The people loop, all of it | 62% | 71% | |
   | Deciding (`unit_idle` of the free) | 7% | **19.5%** | 455 µs at 300, **1595 µs at 1000** |
   | Gathering (a gatherer's step) | 17% | 21% | 66–71 µs |
   | Rites, art, meals, keeping order, building (a step) | 25% | 20% | 30–95 µs |
   | Needs (`unit_needs`) | 10% | 9% | 10 µs |
   | Movement (`step_move`) | 5% | 4% | 11 µs |
   | Each system outside the loop (fog, nodes, life, the Steward...) | ≤ 5% each | ≤ 7% each | |

   What it says:
   - **Movement is small** (5%): step 2 below, as a kernel, would gain little.
   - **Deciding grew with the town**: each decision reweighed every need
     (`soc.weights()`), counting everyone's work (`hands_now()`) and the food forecast
     afresh, O(people) per decision and O(people²) a tick. Fixed (*done*): the hands on
     each need and the food hands by kind are kept from change to change (`society.gd
     _people_counts()`): counted afresh once, then only the people whose job or role
     changed (`E.Unit.dirty`, by setters on `job` and `role`; `sim.jobs_changed(u)` for
     an edit in place), afresh again when someone dies or is born, a node or building
     goes, or a food node changes kind (`E.ResNode.food_rev`). Exact: in check mode every
     answer is compared with a fresh count (`test_people_memo`, and `test_smoke` over
     four days of a whole game: 0 differences). The food forecast is now summed by kind
     (hands × yield) rather than person by person: the same forecast to the last
     rounding bit, so the 300-person replay's fingerprints moved and the small games'
     did not; the balance canary gives the same numbers as before the change. Release:
     a decision at 1000 people 1.6 → 0.8 ms; the tick 10.0 → 9.7 ms at 300, 16.6 → 15.5
     at 500, 35.8 → 31.7 at 1000.
   - **A task's step costs 30–95 µs**, against 10 for needs and 11 for movement: the
     work steps hold most of the per-person cost, and step 4 (work progress) is where a
     kernel could pay, if their cost is in pure work and not in reads of the shared
     state. To be found by timing inside the steps before writing kernels.
   - `tools/replay.gd` now fingerprints the state as values (a dictionary's keys sorted):
     a count kept from change to change lists its keys in another order than one made
     afresh, which changed the bytes of the save but not the game (checked by dumping the
     state of both builds and comparing it as values: equal).
1c. **Inside a task's step** (*2026-11-30*, temporary timers inside `_do_gather`, and
   the longest span of each part now printed by `--parts`). A gather step is ~55–68 µs
   (debug) with no single hotspot: walking up to the node (`approach`) 18 µs, the work
   rate (the person's skill, tools, the nine factors of `work_mul`, the gather
   multiplier) 19 µs, needs 9 µs, the spot 6, re-weighing 3, the checks 3, `practice()`
   5–10. Each piece is a handful of method calls reading shared state (the sim, a
   sub-system, a config dictionary), which is the kind of work §1.1 found cannot run on
   threads in GDScript. Some averages were swollen by rare long spans: one breakthrough
   inside `practice()` took 19 ms, and made the average practice call look like 35 µs
   when it is 3–6 µs (measured directly). A breakthrough is a one-tick hitch worth its
   own look.
   Done here: `practice()`'s per-tech terms and the inventions practice advances are
   worked out once a tick (`evo._practice_terms()`, `inv._open_for()`), and `can_make()`
   is kept for the tick when its condition reads only known methods; the same games to
   the last bit (replay fingerprints unchanged). Release: 9.5 ms at 300, 14.9 at 500,
   31.0 at 1000 (from 10.0, 16.6, 35.8 at step 0).
   **What it means for the plan:** the per-person cost is spread over many small reads
   of shared state, so the parallel kernels of steps 2–5 would only pay once a task's
   whole step reads a packed snapshot instead of the sim: a rewrite of each task's rules
   into data-oriented form, not a move of a few pure functions. Until then the gains
   are serial: making the common reads cheaper (factors that are the same for everyone
   in a tick, computed once), as done above.
1d. **Serial savings, the same games** (*done 2026-11-30*; replay fingerprints unchanged):
   the finds' noticing looked at every person for each unknown find every half second
   (finds × people: ~17 ms in one tick at 1000 people, a hitch), now only at those in the
   cells round it, asked in units order so the chances are drawn the same; a rank nobody
   holds is remembered as unheld until someone's skill level rises or someone joins
   (`ranks.levelled()`), not looked for in everyone each tick; the effects' memo
   (`inv._fold`, 1800 calls a tick) compares its sources as one packed int instead of
   building an array per call; `hot()` reads its config once a tick; the bonds' pass
   scans the grid without a callback per person (`life._partners()`, the same order as
   `units_near_where`). Release: **8.9 ms at 300, 14.0 at 500, 28.5 at 1000** (step 0:
   10.0, 16.6, 35.8). Left for later: `_free_slot()` looks at everyone (~290 µs a call);
   the bonds' pass is still ~20 ms every tenth tick at 1000 (its pairs, not the scan): a
   pure pair search, a candidate for a kernel.
1e. **The bonds' pair search, the second kernel** (*done 2026-11-30*,
   `scripts/turn/bonds.gd`, `life.pairs_of()`). Once a game second the bonds' pass finds,
   for each working person, the first 8 working people within 150 with a higher id, in
   the people grid's order, and grows their bonds: ~18 ms in one tick at 1000 people, a
   stutter. Who is a candidate doesn't change while bonds are added, so every worker's
   partners are found first, by the kernel, on the grid packed into flat arrays (cell by
   cell, as `units_near_where` scans it), and the bonds are then applied serially in the
   same order. The apply reads its config once for the pass and changes a bond inline
   (`add_bond()`'s arithmetic). The same games (replay fingerprints unchanged), and
   `test_turn_threads` checks the kernel's partners on 4 threads against the one-at-a-
   time search for all 303 workers of a town (2208 pairs, the same, in the same order).
   Release, 1000 people: the pass 18.2 ms → 11–12 ms on 1 thread → **7.9 ms on 8**
   (the search 5.9 → 1.1–1.4 ms; what is left is packing and the serial apply).
1f. **The gathering pilot: tried and dropped** (2026-11-30). A gatherer on the way to their
   node was queued instead of stepped in their own update (`walk_later()`), and a walk
   kernel moved every queued gatherer after the people loop on the turn's threads; a step
   that might touch a wall piece (its cells in the walls' grid), a detour round a wall
   or a flood went through `step_move()` as before. The kernel's water (river distance,
   fords, the bank) was a copy of `data.gd`'s, checked equal on ~14,000 points of two
   maps; its step was checked equal to `step_move()` for 2000 walkers and, by a palisade,
   for those it didn't hand back. What it measured (release, 1000 people, 8 threads):
   gathering's share of the tick 7.5 → 6.6 ms, the whole tick ~1% (within run-to-run
   noise). And the games changed the way the design said they would: a gatherer found
   they had arrived one update later (0.05–0.1 s a trip), and over 12 runs a policy the
   walk's share of work time rose a point and R (own food a food hand-day against food
   eaten) fell 2–5% (3.53 → 3.46 steward, 3.50 → 3.34 feaster), the bands still holding.
   A small, steady loss to how well the tribe feeds itself, for ~1% of the tick: not kept.
   What it taught:
   - In a grown game `walls.active()` is true everywhere (a rival village has walls),
     so every step pays the wall checks, ours or not.
   - Walking is spread thin over many small steps with reads of shared state (the way's
     target, speed's factors, walls): deferring it to a kernel moves little work and
     costs a tick of arrival. A kernel pays where one large, pure piece of work
     dominates (the bonds' pair search); the per-person work has gained more from serial
     savings that keep the games the same (1b–1e).
   - Steps 2 and 4 below (movement, work progress as kernels) are on hold on this
     evidence: before trying them again, find a way to keep arrival within the tick, or
     a share of the tick large enough to pay for the change in the games.
1g. **Serial savings that keep the games the same** (2026-12-05). Four small cuts, each
   checked against the old build with `tools/replay.gd` (the fingerprints identical, all
   five games, three days), the suite and the balance canary (old and new print the same
   moved metrics; the six that moved were already moved on this machine):
   - The tables of nodes are no longer made afresh whenever an id is handed out.
     `_index_nodes()` keyed its cache on the global `next_id`, so every birth, finished
     building, spawned beast or caravan invalidated the tables of every node on the map
     and the next gather query rebuilt them — O(nodes) in a deep forest, for work that
     had nothing to do with nodes. They are kept exact instead: `_cache_nodes_rev`,
     bumped only where nodes are added or removed (`add_node`, and the new public
     `forget_node()` — what `_node_gone()` did, now also used by the herds' winter
     migration in hazards.gd), maintains the id/resource tables as nodes come and go.
     One side effect of the old coupling is kept on purpose: `uid()` resets the live
     list's refresh, because the regrowth of a felled tree's stump is seen at the same
     moment it was before (without it the fingerprints moved on day 2 — the forest's
     regrow timing feeds the RNG).
   - `_free_slot()` reads a kept mask (node id → place → how many hold it) instead of
     scanning every person for each node taken: `slot_drop()`/`slot_take()` around the
     edits of a job's node or place (`set_job`, `_do_gather`'s re-weighs, a death, a
     departure, the demo's direct assigns). A job given a node without a place holds
     place 0, as the scan always counted it. `_cache_slot_check` (a test) compares every
     answer against the scan it replaces and heals the tables when a test edits a job in
     place; `test_people_memo` runs it over a town of 300.
   - `cold_kill()`: whether the cold can kill is asked once a tick and kept (the needs'
     three per-person asks; it only changes with the season or the weather, and those
     change at the tick's edges, after the people loop's first ask). The warm response and
     the weigh's cold checks ask `hz` directly: they run on the cold path or outside the
     tick, where a kept answer doesn't apply.
   - `world_view` keeps the beasts', nodes' and buildings' picture keys as it kept the
     people's (`_pkey`/`_skey`/`_nkey`), and the food ledger's "idle:<type>" sources are
     made once.
   What it measured (debug build, 500 people, one thread, three runs each): the tick
   21.8 → 21.7 ms, gathering's part −5%; the node-table cut grows with the nodes on the
   map (The Ford is parkland; a deep forest has thousands) and with the ids handed out.
   Not done, and why: hoisting the tribe-wide factors of `unit_needs` (the hunger drain's
   `inv.mul`/`soc.hunger_mult`/tradition terms) into per-tick fields — they are read per
   person because they can change within a tick (an invention is unlocked by practice in
   the people loop; society's state drifts with the stores as they are spent), so a
   hoist would freeze them at the tick's start and change the games, for ~1–3%.
1h. **The spike every few seconds: the vice round's safety recompute** (2026-12-05).
   The release bench showed what the debug parts table had hinted at: a ~25 ms tick about
   once every five seconds of game time (`unit_idle`, `soc.weights` and the people's "no
   task" all in the same tick — one spike in 160 ticks over 8 s, in three runs). It was
   the vice round's safety recompute (`society.safety_coverage()`, every `vice.every`):
   when a band is expected it asked `threat.force()` over every able hand (~300 people in
   a town of 500), and each person's `unit_atk()` and `arms.cd()` each recomputed
   `arms.wielded()`, which scans every weapon — per weapon `can_use()` asked `open()` →
   `story.holds()`'s boundary check, and `def()` was a linear scan of the weapon list,
   asked three times per weapon. What it cost, measured (release, 500, one thread,
   `--parts`): the recompute 27.5 ms, of which `wielded`'s scan 24.6 µs and `unit_atk`
   42.8 µs a person. Cuts, each keeping the games the same:
   - `force()` grew a `stop_at`: the coverage clamps `force/want` to 1 and every term of
     the sums is positive, so the scan ends once the partial product reaches `want` — the
     rest could only grow it and the clamped answer is the same. The other callers (the
     War Chief's odds, the war doctrine's refusals) keep the exact sum (`INF` by default).
     27.5 ms → 1.1 ms longest: a defended town stops after a few hands; an undefended one
     scans everyone, and there everyone is few.
   - `arms.def(id)` is kept by id (a pure lookup of the read-only config; it was a linear
     scan asked ~3 times per weapon per `wielded`).
   - `arms.open(id)` is kept on the invention state (`sim._cache_serial`,
     `sim.inv.known.size()`) — but only for a `when` that asks an invention or nothing,
     which is all the weapons ask today; a `when` of any other shape is checked fresh, so
     a new condition kind never meets a stale answer. `wielded`'s scan 24.6 → 12.6 µs.
   - The fog sweep behind the same recompute: `explored_coverage()` re-read every fog cell
     of the reach (~3,850 at The Ford, `D.is_water()` each) on every recompute. The land
     cells are kept now (`_cache_land_cells`, on the reach and the bridges) and only the
     `explored` flags are recounted (explore's longest fell to ~946 µs). It was the first
     guess at the spike, not the cause — but a real cut.
   What it measured (release, 500, one thread): the tick is the same ~17.3 ms — only the
   spike was removed; the longest spans fell from 25.4/24.7 ms (`unit_idle`/`soc.weights`)
   to 3.3–3.9 ms over 800 ticks in two 20 s runs. The replay fingerprints are identical
   (five games, three days), the suite passes (168), and the balance canary prints the
   same verdict as 1g.
2. **Movement** *(on hold pending a kernel that pays: §1f's evidence, 2026-12-05 — the
   walk is 5% of the tick and spread over small steps)*: `step_move`, `approach`, routing
   over fords (`D.route`) and round walls (`walls.gd`). Reads only static data, writes
   only the mover's position.
3. **Abort conditions as data**: the night rest (`_night_rest`), freezing, starving,
   attacked, flood (`weigh.hold_at_flood`), the target gone. CHECK runs them every turn;
   APPLY calls the existing `set_aside()` and `react.trigger()`.
4. **Work progress** *(on hold pending a kernel that pays, same evidence)*: gather,
   build, field, tend, craft, hunt: claims held for the task's
   life, yields and practice as deltas, takes from nodes as requests, "used up" and
   "done" as events. The per-person fields move into the packed arrays for good.
5. **What is left of `update_unit`** (life acts, festivals, children's play, reactions'
   own steps) moved over one by one; then the predators and the deer as kernels of
   their own.
6. **The sim beside the drawing**: the sim on its own thread. Designed in §8 below
   (2026-11-30), after measuring the drawn game: the tick is a third of a frame, and the
   frame is the tick, the drawing and the engine's rendering one after another.

## 7. Decisions (2026-11-30)

The questions this design left open, and how they were settled.

- **Tasks have a time limit.** No task runs until an abort happens to fire: stale
  priorities would linger. Every task type has a `max_duration` (today's `shift_end`,
  given by `give_shift()`), checked by CHECK like any other condition. Running out is an
  **end**, not an abort: the task finishes its current step the way a shift does now (a
  gatherer with a load brings it home first: `last_load`), then the person is free and
  DECIDE gives them what is needed now. Long, multi-stage tasks (expeditions, contracts)
  are re-weighed at each stage or after their `max_duration`, whichever comes first.
- **Hard transitions happen in COMMIT, the same turn.** A one-turn delay is fine for
  social reactions and ordinary aborts, but not for death or incapacitation. Damage is a
  request (several attackers can hit the same person in a turn): COMMIT sums it in
  `units` order, and a person at 0 hp is killed there (`kill_unit`), their claims
  released and their task cleared. Hard stops that follow from the blow, such as fleeing
  below the `flee_below` line or a child running, are set there too, not left for the
  next CHECK. The next snapshot marks the person dead or fleeing, so no dead or downed
  person runs a PROGRESS step.
- **The global tier is read once a turn.** Prices and hands per need stay fresh in the
  serial DECIDE step, as today. Every other global value comes from the turn's
  snapshot. A value is made fresher (per decision, or mid-turn) only when a specific
  rule shows it is needed: an oscillation or a stale-state bug in `tools/metrics.gd`'s
  reports or the replays, recorded here when it happens.

## 8. The sim beside the drawing (design, 2026-11-30)

### 8.1 What the drawn game does now (measured)

`--perf` on the game, a town of 300 (`--demo=town --people=300`), M1 Pro, release build:

| Render thread | Frame | fps | Sim ticks | Our drawing (`world_view`) | HUD | The engine's own |
|---|---|---|---|---|---|---|
| main (Godot's default) | 31 ms | 32 | 9.6 ms | 5.1 ms | 0.6 ms | 15.8 ms |
| its own (`thread_model.macos=2`, done) | 23.5 ms | 42 | 10.6 ms | 5.6 ms | 0.5 ms | 6.9 ms |

(The editor binary, which runs GDScript slower: 26 → 38 fps.)

- **The main thread does everything in turn**: input, the sim's ticks, the HUD, our drawing;
  with the render thread on, the engine's rendering is the only part beside it.
- **The tick is not fixed.** `main._process` runs `ceil(dt / STEP)` ticks of `dt / n`: at
  least one tick every frame, of the frame's length. At 42 fps that is 42 ticks a second
  where the design means 20 (CLAUDE.md: "a fixed 0.05 s step"), so the faster the
  drawing, the more the sim costs; and the games depend on the frame rate (the tests and
  tools tick 0.05 s, the game doesn't).
- At 4x or in the night's fast-forward each frame runs several ticks (up to 0.1 s × speed of
  game time): the frame waits for all of them, and the frame rate falls.

### 8.2 The goal

Each frame costs only what the main thread must do to draw; the sim ticks on its own core
at a fixed 0.05 s, 20 times a game second, as fast as speed asks and no faster. A slow
tick slows the game's clock, never the frame rate. The same seed plays the same game at any
frame rate (now it doesn't).

### 8.3 The frame

```
main thread                                    sim thread
-----------                                    ----------
SYNC (the sim is idle between ticks):
  queued orders applied (HUD, game master)
  the HUD reads the sim (as now)
  CAPTURE: what the drawing needs, copied          (waiting)
  the sim is given the game time to run      ---> TICK, TICK... (0.05 s each, for the
DRAW from the capture (no sim reads):                 game time given, at most a cap)
  world_view syncs its items, draws                <--- done: the sim is idle
  (the engine renders on its own thread)
```

- **One rule makes it safe: the main thread touches the sim only in SYNC, and the sim
  thread ticks only outside it.** No locks inside the rules, no shared reads while a tick
  runs (§1.1: a shared object read by two threads collapses; a list resized under a reader
  crashes).
- **Interpolation.** Ticks come 20 times a game second, frames 40–60 times a real second:
  each person is drawn between where they were at the last two ticks (the capture keeps
  both), so movement stays smooth.
- **Orders from outside wait for SYNC.** The HUD's buttons and a game master's verbs
  (`story.run()`, `improve.order()`, `contracts.seal()`...) run in SYNC, when no tick is
  running. Input events arrive at the start of a frame, before `_process`: either the
  frame waits for the sim before input is handled, or handlers queue their call (a
  Callable) for SYNC. Which one is the first open question (§8.6).
- **Async LLM replies** (`llm_client.gd`, signals on the main thread) are orders too: they
  run in SYNC.
- **Saving** reads the whole sim: in SYNC.

### 8.4 The capture

What `world_view` reads while drawing, copied in SYNC, so that DRAW reads no sim:

- **People**: a record per person of what their picture reads; `_unit_sig()` already lists
  it (CLAUDE.md: "anything a villager's drawing reads must be in that signature"): place
  (now and at the tick before), dead/buried/carried, indoors, asleep, hero, sick, doing,
  role, title, load and its kind, the water load, an ox, the skills' levels, job type,
  colour, hp for the bar, name, `say` (speech marks). `_draw_unit()` and its helpers then
  read the record, not `E.Unit`.
- **Buildings, nodes, walls, landmarks**: their items are redrawn only when their
  signature changes (`_touch`): their records are copied when the sim's counters say they
  changed (`structures_rev()`, the node tables), not every frame.
- **The world's state**: time of day, season, weather, night, flood, darkness, fog and
  wear arrays (already handed over as images), popups, the guardian, predators, the
  rivals' people.
- **Measured before building it**: the capture's cost in SYNC must stay well under the
  tick's (a person's record is ~25 field reads: ~300 × 25 at well under a µs each).

### 8.5 Phases

Each phase leaves the game working and is checked before the next.

1. **A fixed step.** `main.gd` ticks 0.05 s steps from an accumulator (the remainder
   carried to the next frame), with a cap of ticks a frame; the drawing interpolates each
   person's place between the last two ticks. Still one thread. The games become the same at
   any frame rate; the sim's cost a second halves at normal speed. Check: `--perf`, the
   look of walking at 60 fps, the replay of a game played through `main.gd` at two frame
   rates.
   *Done 2026-11-30.* `main.gd` banks the frame's game time and ticks whole STEPs (at most
   a tenth of a real second's worth a frame, as before; behind, no debt carried). People and
   beasts are drawn gliding (`world_view.glide()`, `upos(u)`, `ppos(p)`): when the sim has
   moved them, from where they are drawn to where they now are, over as long as the step
   they were given (`E.Unit._cache_dt`: the tick, or several for someone out of danger), on
   a picture clock (`world_view.clock` = the sim's time and the carry), so someone updated
   every other tick still walks smoothly; a jump farther than `GLIDE_SNAP` is drawn at once.
   Measured (editor build, 300 people): the sim's share of a frame 12 → 6.5 ms; the frame
   rate followed only a little (38 → 40–47 fps, runs here vary by ~10 fps), because the
   frame is now the main thread's other work. `--perf` now also prints the items' and
   layers' own drawing (their `_draw`, which the engine runs after `_process`) and the
   render thread's CPU. A frame at 300 people (editor build, ~22 ms): `world_view._process`
   7.4 ms (tracking, glides, syncing items, choosing sprites), the sim 6.5, our drawing
   callbacks 4.4 (people 1.8, ground effects 1.2, the labels' overlay 1.1, glow 0.2), the
   engine's own canvas work ~3.5, the HUD 0.5; the render thread ~2 ms of CPU beside it. At
   full Retina size the GPU's pixels add ~4 ms of waiting (a 640×360 window: 12.5 → 8 ms of
   "engine"). So phase 3 takes the sim's ~6.5 ms off the main thread, and the rest of the
   way to 60 fps is our own drawing: `world_view._process` first.
2. **The capture, one thread.** `world_view` draws people from records captured once a
   frame, then the buildings and the rest; the sim untouched by DRAW. Check: screenshots
   identical to before (every `--demo`), `test_*` unchanged.
3. **The sim thread** (*tried and dropped, §8.6*). The ticks move to a persistent thread; SYNC and DRAW as in §8.3;
   orders, LLM replies and saves in SYNC; `sim.dispose()` stops the thread. Check: `--perf`
   (the frame = SYNC + DRAW), a long play at 4x and 12x, the suite, a test that plays the
   same seed through the threaded loop and the plain one to the same fingerprint.

### 8.6 Tried: the sim on its own thread, between frames (2026-11-30, dropped)

After phase 1 and the drawing's savings (a release frame at 300 people: ~20.5 ms, ~48 fps),
a lighter form of phase 3 was built and measured, without the capture of 8.4:

- **The design.** The frame's ticks were handed to a persistent thread at the very end of
  the frame (a deferred call queued by a node that processes last: it runs after every
  item's `_draw`, checked in every frame), and waited for at the start of the next (the
  first handler of `SceneTree.process_frame`, and the `_input` of the tree's last node:
  Godot calls `_input` before the GUI, so no handler ever ran while the sim ticked). What
  the sim emitted while ticking was held and handed to its listeners on the main thread
  after the batch (a relay for the HUD's and audio's 14 connections and audio's
  `on_signal` ones from config/audio.json). The window it could use, measured before: ~7 ms
  a frame between the end of the drawing and the next frame.
- **What it measured** (release, alternating runs with `--sim-thread=off`, which ran the same
  batch at the same point on the main thread): no gain, ~20.5 ms a frame either way. A
  native sample (`sample`) of the running game showed why: the sim's thread was busy ~51%
  of the time (~10 ms a frame) for ticks that took ~5 ms on the main thread, and the main
  thread waited for it ~30% of its time. Two threads running GDScript at once slow each
  other wherever they touch the same objects (§1.1), and the sim and the drawing share a
  great deal even when neither writes what the other reads: `data.gd`'s tables, the
  configs, the scripts themselves.
- **So the sim stays on the main thread.** Overlapping it with the drawing in GDScript would
  need the two to share nothing, which they can't. What did pay was the render on its own
  thread (an engine thread, no GDScript) and making the serial work cheaper.
- **What sets the frame now** (release, 300 people, ~20.5 ms): our scripts ~9 ms (the sim's
  ticks ~5 averaged over frames, `world_view` ~4.4, the items' and layers' drawing ~3, the HUD
  ~0.4) and the engine's own per-frame work for ~6000 canvas items (one per person, tree,
  building and stake, for the depth sort) with the wait for the render thread. A smaller
  window was not faster in the runs made (the machine was busy then: load average 15–22),
  so the GPU's pixels are not the limit.
- **Not the canvas items either** (measured after, 2026-11-30, release, 300 people): the town
  has ~2,800 canvas items, ~620 of them visible; hiding a whole kind of them each frame
  (the decor chunks: ~2,300 of the ~6,000 draw calls; the trees and bushes; the people)
  left the frame at ~20 ms. Nor vsync (`--disable-vsync`: ~20–22 ms). What is left, the
  ~11 ms the main thread spends outside our scripts each frame, is the engine's own native
  work or a wait inside it, and the release build has no symbols to say which (a `sample`
  shows only addresses). Attributing it needs a symbolized engine build or the editor's
  visual profiler. The machine was loaded by other work during these runs (load average
  up to 38), so they should be repeated on a quiet machine before anything is built on them.

### 8.7 Frame times by scene, not averages (2026-11-30)

`--perf` now prints each second's frame-time spread (median, p95, p99, worst, frames over
16.7 ms), and the town demo takes `--night`, `--weather=<kind>`, `--wolves=N`, `--speed=1..4`,
so the scenes a player meets can be measured, not only a town by day. Release build, 300
people:

- **Nights froze**: for seconds at a time frames took 200–275 ms (4–8 fps). Not the ticks:
  `world_view`'s lights (76 ms a frame) and glow (76 ms) and the people's pictures each
  asked, per person, whether they carry a torch, and `near_warmth()` asked outside a tick
  (no lists held) builds the fires' grid again at every call. Now worked out once a frame
  with the lists held (`_find_torches()`): nights run at 38–51 fps, like days. Anything
  the drawing asks of the sim per person must be asked with the lists held, or once a frame.
- **Fast speeds**: the fast night and 4x ran up to 24 and 8 ticks in one frame. A frame now
  ticks at most `TICK_BUDGET_MS` (12 ms) and drops the rest, so they run as fast as the
  machine can and keep drawing (4x: ~30 fps, about 3x in fact).
- **By day** the median frame is 20–28 ms and p95 ~40 ms: a frame with a tick costs
  noticeably more than one without (a tick lands on about every other frame). Storms and
  a fight with a wolf pack are no worse than a quiet day.
- **Left**: a few single frames of 150–180 ms in a run (at nightfall and morning).

### 8.8 Open questions

- **Input before the sim is idle**: wait for the sim at the frame's start (simple; the wait
  is short when the tick fits in the frame), or queue the HUD's sim calls (more
  changes, but the HUD then speaks only in named operations, which is what a game master
  needs anyway: CLAUDE.md, "ready for an LLM game master").
- **The HUD's reads** (482 of them): they stay live, in SYNC. If the HUD grows costly in
  SYNC, its panels could read a summary made in SYNC instead (`*.summary()` exist).
- **Audio** (`audio.gd` listens to the sim's signals and reads state): signals emitted
  on the sim thread must reach the main thread deferred, or be collected during the tick
  and emitted in SYNC (the order kept).
- **What the player sees is up to a tick old** (50 ms at 1x): a click lands on the drawn
  picture, the order on the sim a moment later. The same as today within a frame or two.


### 8.9 River queries, building sight and save pauses (2026-12-03)

Compared with `0650125` on an M1 Pro, Godot 4.7.2. The river grid already
computes the distance from each cell centre to the nearest segment. A cell
more than one cell width from the bank can answer the water test directly.
Bank cells and out-of-map points still use the segment geometry. Each fog
refresh visits the union of standing buildings' sight cells, recomputed when
the positions or radii change. This matters in a town with overlapping huts.

In the release tick bench (8 simulated seconds), 1,000 people took 30.80 ms
per tick on the base and 28.36–28.90 ms after; at 300, 8.88 ms and
8.56–8.80 ms. These are headless tick costs. In the rendered 300-person town
at 1280×720 with vsync off, the baseline median/p95 was 20.6/36.2 ms.
Two runs of the change measured 21.4/46.5 and 19.9/26.0 ms. Each run sampled
320 frames after 60 warm-up frames in the seeded town demo, dismissing
decisions so play continued. Frame-time variation was larger than the
difference. A separate trial that skipped unchanged fog uploads and removed
zero-energy lights in daytime did not improve the frame measurements and was
dropped. Steady 60 fps remains open.

The save encoder now enumerates a script's persisted fields once per save.
On the same Bench.prepare towns, alternating three writes per implementation
with the headless editor binary, median synchronous write times fell from
203 to 112 ms (300 people) and 468 to 269 ms (1,000). The encoded payloads
were byte-identical in both comparisons. Saving still blocks a frame.

### 8.10 Terrain wear texture refresh (2026-12-03)

The world rebuilds its road and foot-wear texture once a second. The refresh
now fills the common ground colour in native code, reads wear from a local
packed array, and looks up each configured road appearance once per refresh.
On The Ford, 100 headless editor refreshes with photographic ground averaged
7.86 → 3.90 ms per call with every twentieth cell populated, and 26.83 →
6.64 ms with every cell populated (a stress case). The old and new RGBA
buffers matched byte for byte in both cases and with fallback ground.

A separate resolution check on the 300-person release benchmark at
5a40910 gave median frame times of 19.6 and 19.8 ms at 1280×720 and 19.8
and 24.7 ms at 640×360. Reducing the window size gave no consistent gain
in those runs. The texture measurements quantify a periodic CPU cost;
they do not establish a change in sustained FPS.
