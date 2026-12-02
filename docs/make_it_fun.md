# Making it fun: what the fun is, and how it is measured

Written 2026-11-23 as a design plan (sections A-I: contracts as the showpiece, winter as a
boss fight, rivals as characters, the opening, failure as a story, the council's
challenges, ranks, the camp's buildings). Those sections are built, and the README
describes the systems; their designs and the measurements that tuned them are in git
history (this file before 2026-11-28). Under [VISION.md](VISION.md) most of them are the
optional storyteller layer. What still applies is below: what the fun is, and the
measures (G1-G3) that every change is checked against. They are **playability guards**,
not targets for the society's shape (VISION.md §4). What is still open is in
[vision_plan.md](vision_plan.md) §7.

## What the game's fun is

**Steering the society** begins with something worth watching even if the player lets it
run. In a lean winter, a familiar gatherer may range farther for food as stores fall.
The Council can change its hunting policy. Someone watching should have a reason to care
which choice the Council makes, and something in the world to look for afterward.

**Attachment** gives that choice a human stake. A player can follow the same worker
through meals, risks and reunions. **Building** gives choices a visible history as homes,
workshops and walls change the camp. Contracts add **negotiation** with a leader who has
opinions and **anticipation** as the crew's plan meets weather, wolves or raids.

Keep the player's attention on people and collective choices. The original scope
excludes new resource types, individual unit management, additional combat detail,
district placement, production queues and building-by-building staffing or upkeep.
These experiences should work with the offline game.

## Winter playtest

On The Ford, save before a winter hunting decision with the storyteller off. Let one
branch continue under *Hunt what comes*. Reload and choose *Hunt everything* at the
same point. Keep other player choices and the observation period the same. The policy
raises hunting yield and slows herd recovery. Whether it helps this village through
winter depends in part on whether anyone hunts.

Ask the player three questions, giving them time to watch before explaining the rules:

1. What first made you think food might run short?
2. What do you expect the hunting decision to change? Where will you look?
3. Following one worker, what did you see that supported or surprised you?

Record the player's words and the moment they pointed to. Compare the two branches'
hunters, food stores and later herds. Record a winter with ample food or no hunting
as observed. The seeded reports below measure differences across runs. This session
checks which differences a player can see and explain.

---

## G. How the fun is measured: the headless harness

The sim is deterministic, headless and config-driven with a full test harness — use it.
Targets are **bands with two tails, not one-sided minimums**, and they must respond to
play (that is the measurable form of "decisions matter"):

- **G1. Metric runs**: a test-style script that plays N seeded games per config variant
  under at least two scripted policies (e.g. a hoarding autopilot vs a feasting one) and
  reports:
  - *Skill sensitivity* — the headline: the distributions below must **differ between
    policies**. If hoarders and feasters starve at the same rate, food decisions are
    theater.
  - Food-floor near-misses (the stores under half a day's eating; until 2026-11-27 food < 15%
    of cap, which read a camp with days of food as a close call once the granaries held a
    winter, `society.md` §14.5): 60–90% of runs at least once, **not**
    ~100% — a threat in every single run that never kills is a jump-scare without
    teeth, and it means granaries bought nothing.
  - Real famine consequences (a starvation death, a sickness wave while the stores are under
    half a day's eating, or a family leaving in
    `life`'s discontent) in 10–25% of year-1–2 runs: some runs must actually pay, or
    players learn the floor is safe. Starvation deaths *cluster* in badly-played runs,
    ~0 in well-played ones — that spread is the point.
  - Deaths by day 20 as a band (some runs lose someone early; a game where nobody can
    die before day 20 has no weather), contracts interrupted per run, dilemma/pause
    frequency per game-hour (feeds the pause ceiling), days between meaningful events,
    time-to-era-2.
  - *Forecast calibration* (A0): of contracts that were interrupted, how often was a
    top-scored forecast reason the actual abort reason. Below ~60% and players will
    learn to ignore the forecast — which kills A0 and A1's callbacks with it.
- **The scripted policies are game-master scripts**, as pi suggested, so the harness
  doubles as a smoke test of the GM surface: a policy is a JSON file
  (`tests/policies/*.json`) of rules "when `holds(cond)`, do `story.run(actions)` /
  `improve.order(type)` / `policy.set_choice(id, choice)`", plus a dilemma picker (an
  option index, or the option tagged with the policy's bias, e.g. `hoard`). Three to
  start: **steward** (no player choices: the built-in defaults — the baseline),
  **hoarder**, **feaster**. Skill sensitivity = how far hoarder and feaster land from
  the steward baseline and from each other. If something the policy needs has no verb,
  that is a GM-surface bug to fix, not a harness hack.
- **Policies must also run the signature loop** — seal contracts, answer emergencies —
  or "interrupts per run" and forecast calibration measure nothing. The verbs exist
  but as a chain inside the HUD (`negotiation_ctx` → `llm.negotiate` or
  `Persona.propose` → `sanitize` → `create`; interrupts via `contracts.resolve`;
  dilemmas via `sim.resolve_event(id, idx)`). Make the seal one operation,
  **`contracts.seal(kind, directive, reply := {})`**: with no `reply` it asks
  `Persona.propose()`; with one (the LLM's answer, or a game master's plan) it
  sanitizes that. Not a separate `seal_offline`: the HUD awaits the LLM, then calls the
  same `seal()` with the reply, so there is one path through `sanitize()` and the
  offline fallback is the default rather than a fork. The steward policy calls it bare.
- **G2.** Wire the metric run into CI as a balance canary: config edits that shift the
  distributions show up as diffs.
  **Built:** `tools/metrics.gd --baseline=<file> [--write-baseline]` compares each policy's
  G1 summary with `tests/balance_baseline.json` (2 runs x 8 days, steward and feaster, The
  Ford; about 75 s) and reports every metric that moved past `TOLERANCE` (shares by 0.26,
  counts by 35% or at least 0.6), as GitHub `::warning` annotations on CI. The CI step is
  `continue-on-error` and the tool never fails: a canary, not a gate, since every gameplay
  change moves a deterministic run. Not yet known: whether Linux CI reproduces the macOS
  baseline exactly; the first CI run will show it (small float drift stays inside the
  tolerances).
- **G3.** Tune the director's per-level caps against these curves, not by feel.
  Measured with `tools/metrics.gd --cap=N --decay=N` (8 seeds x 12 days, 2026-11-24):
  Findings: on normal the **cap barely binds** (2.0 to 4.5 changes little); **decay is the
  lever** (slower easing holds more back: fewer deaths and contract interrupts, the
  feaster's deaths 3.1 → 1.1 at decay 0.4; faster easing the reverse). **Harsh is set by
  its multipliers, not its cap** (5 vs 7 the same): it is a much harder game (famine
  38–63%, the first starvation deaths). **Pauses per hour don't move** with either knob
  (~0.15): the pause rhythm comes from dilemmas and contracts, not hardships. Near-misses
  stay 75–100% everywhere: the food floor is not the director's to fix. Choosing the
  numbers is the designer's call (how harsh normal should be); none are changed yet.

Why these bands: ~100% near-misses with ~0 starvation deaths (the first draft) describes
a floor that always triggers and never bites. Scarcity should be *felt* in most runs,
*paid* in some, and escapable by good play. The bands state where the game should be;
the steward baseline measures where it is. A baseline outside a band is a finding (the
distance is the tuning work); only a band *no policy can reach* gets revised.
