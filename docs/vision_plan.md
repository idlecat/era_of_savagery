# From the code today to the vision

Written 2026-11-28, after a review of the docs and the code against [VISION.md](VISION.md).
§1 lists the gaps found, §2 sorts every system, §3–§5 order the work, and §6 holds the
decisions still to make, each with the default we proceed on until it is made.
[society.md](society.md) stays the model; this plan says what it must become and in what
order. Progress is recorded in society.md §14 (the model's findings) and the commit log;
§7 gathers the open work of the docs it retired.

**The north test (M5, next_step.md §8):** a city reached in play, storyteller off, by
policies alone. Every phase below is a step toward that, and the metrics runs measure
the distance to it.

## 1. Gaps at the November 28 review

1. **The docs described another game.** PRD.md, the opening of CLAUDE.md and the README
   called the project a Task Contract RTS. *Fixed with this plan* (VISION.md, the
   repointed openings; PRD.md and the other superseded plans retired to git history on
   2026-11-28, their open items in §7).
2. **Two economies in the code.** 16 `if soc.on … else <old rule>` branches (`sim.gd`,
   `careers.gd`, `improve.gd`, `folk.gd`, `hazards.gd`). `tests/_new_sim()` sets
   `soc.on = false`, so most of the suite tests the old need rule, not the game.
3. **Rivals are difficulty scalers, not societies.** `config/rivals.json`: a clan's era
   rises by day (`growth.era_days {2: 8, 3: 24}`), its size follows ours
   (`max_pop.per_our_pop`, war bands `per_our_pop`), coalitions start at our 250 people.
   None of it runs the society model.
4. **Authored pacing over emergent hardship.** The director caps hardships by tension and
   sends mercy gifts. Dilemmas fire at fixed thresholds (overpopulation, eras).
5. **Methods are hardcoded and the ladder stops at Bronze.** `D.TECHS` is a const of 9
   techs in `data.gd`, and 21 `has_tech("x")` checks in the rules carry literal effects
   (+2 attack, ×2 warmth reach, ×0.5 spoilage) or gates (who may quarry); 13 more in
   `hud.gd` and `world_view.gd` only read what is known, and may stay as reads. That breaks the config rule and society.md's rule
   that methods only change parameters. Nothing lies past the Tribal Code and bronze.
6. **Three kinds of progress that disagree.** Eras (by tech, 3), tiers (`rules.json`
   tiers: village 20, town 150, city 500) and society levels (`society.json` levels:
   band 20, camp 50, village 150, town 500, city 1,000).
7. **The time scale is unstated.** A season is 2 days, a year 8, so a 150-day game goes
   from band to ~650 people in ~19 game years, while births are a timer
   (`rules.json` births: one per 45 s per 8 lines).
8. **Person or household.** Resolved by D2 (families.md): a unit is a person, the
   household is their family, which owns and inherits; knacks, ranks, fatigue and speech
   stay the person's.
9. **The tuning targets an outcome.** The calculator and the metrics tune toward
   society.md's table of hands per need. Nothing checks that policies make different
   societies.
10. **Scale.** 1,000 working people tick in ~37 ms (target 25), every person a full
    agent. An advanced city needs more people than agents can carry.

## 2. Every system, sorted

| Group | Systems | What happens to them |
|---|---|---|
| **Core rules** | `sim`, `society` + `society_model`, `life`, `weigh`, `nature`, `hazards` (seasons, weather, sickness), `evolution` (knowledge by practice, oral loss, culture), `inventions`, `policy`, `improve` (by price), `careers` (as households' trades), `folk`, `roads`, `threat`, `hunt`, `arms`, `reactions` | Kept and extended. New rules go here. |
| **Reframe** | techs and eras, tiers, dilemma triggers, `rivals`, outposts and `contracts.settle` | Rebuilt on the model (§3–§5): methods as data, one level notion, dilemmas from state, rivals and far settlements as aggregate societies. |
| **Storyteller layer** (optional) | `contract_system` (research and war contracts, negotiation), `crisis`, `ranks`, `director`, `challenges`, `legacy` victory paths, `persona_engine` / `llm_client`, scenario scripts | Kept working, not extended. One switch (`storyteller`, off in a pure-sim mode) turns them off. The LLM game master later sits in the director's seat. |
| **Retire** | the `soc.on = false` paths; `D.TECHS` as a const; rival `per_our_pop`, `era_days`, the coalition threshold | Deleted once their replacement lands. |

## 3. Phase 0: one game, said once (small, first)

| # | Step | Done when |
|---|------|-----------|
| 0.1 | VISION.md and this plan; CLAUDE.md and README repointed; the superseded docs retired (§7) | *done 2026-11-28* |
| 0.2 | **One economy.** Delete the 16 `soc.on` branches and the old need rule; `soc.on` is gone; `_new_sim()` runs the model. Tests that pinned old-rule numbers are rewritten against the model, not switched off | *done 2026-11-28 (society.md §14.22): the game was on the model already, so replay's dumps differ only in the removed field and the baseline doesn't move; a known issue found (art takes the left-over hands), fixed with risk as a cost in households stage 2* |
| 0.3 | **Methods as data.** `D.TECHS` into `config/techs.json` (a culture pack may add some, like inventions). Each `has_tech("x")` effect becomes an effect in the shared format (`{stat, mul\|add, of}`, folded by `inv`) or a model parameter in `society.json` by method; the gates (who may quarry, what may be built) become `story.holds()` conditions | no `has_tech("<literal>")` left in the rules; `replay.gd` lines unchanged (a refactor) — *done 2026-11-28 (society.md §14.23): effects and `opens` in `config/techs.json`, fingerprints identical; parameters by method and packs adding methods still to come* |
| 0.4 | **One level.** The society level is derived each round from the methods in use and the size (society.md §7: the binding constraint); `tier_of()` reads it and keeps only names; eras become a reading of the methods held, for the chronicle | `rules.json` tiers and `society.json` levels agree by construction; `places_summary()` shows the level and its binding constraint — *done 2026-11-28 (society.md §14.24): one ladder in `society.json levels` (`reach`, `name`, `binds`); tiers are its names; buildings' `era` gates still to become method gates* |
| 0.5 | **The storyteller switch.** A New Game option (and `settings`) that turns off the systems of the storyteller group, the director's pacing and mercy gifts included | a 60-day game plays with it off, `check_invariants()` clean, `test_smoke` runs both ways — *done 2026-11-28 (society.md §14.25): `sim.set_storyteller()`, the New Game setting; off, 8 × 60 days break no invariant, but the tribe doesn't survive the rivals' unpaced raids (2 of 8 die out): the rivals' raids need a price, phase 3. After households stages 2-3 it does: 65 people at day 60, none die out (society.md §14.28)* |

Notes from the review of this plan (2026-11-28):

- **0.2 is the largest step.** About a hundred tests start from `_new_sim()`, which turns
  the model off; their numbers were pinned on the old need rule. Rewrite them by group
  (gathering, careers, improvements, hazards, folk), each group's commit passing, the
  branches deleted as their tests move. `tools/metrics.gd` and `pacing.gd` already run the
  model, so the balance doesn't move; `replay.gd` will (it plays with every system on, the
  model included, only where a test sim differs).
- **0.3 "replay unchanged" is strict.** An effect folded by `inv.mul()` multiplies in its
  own order, which may move the last bit of a float. Accept, as efbb217 did, a replay whose
  full-state dumps (`--dump`) differ only in renamed fields; a changed value is a bug.
- **Households stage 1 is built** (society.md §14.21, with step 0, the toolmakers' glut,
  §14.20): each person's own choice, balance-neutral at keep 0 and civic 1, so phase 0
  doesn't wait on it or undo it.

## 4. Phase 1: households (society.md §15, stages 2–5)

The heart of the goal: the planner's economy becomes a society of families acting in
their own interest. The order stays §15.10's:

- *Step 0 (the tools price) and stage 1 (each person's own choice: taste and a soft draw)
  are built, society.md §14.20-§14.21.*
- **Stage 2, purses and civic:** keep by level, civic falling with size and rising with
  order, the Steward's share fading, a tribute policy. *Built 2026-11-28 (society.md §14.26), with risk as a
  cost of a choice; balance-neutral.*
- **Stage 3, spending:** home upgrades, the tavern, workshops; public works by price and
  payback from the public purse. *Homes bought and owned built 2026-11-28 (society.md
  §14.27): families enlarge full homes from their purses, and growth follows them.; walls by
  safety's price from the public purse, *built* (§14.28). The tavern and workshops
  (ventures raised by households because they pay), *built* (§14.29), drawn as other
  buildings until they have models of their own.*
- **Stage 4, owned goods and traded prices:** a market where they meet. *Traded prices for purses built
  (society.md §14.30), the price level held at 1; choosing work by them waits for supply
  and demand measured as flows (tried: a town under-farmed). Owned goods *built* (§14.31): handed out to those
  with least, paid by the share kept; their effects each owner's, priced by the gain to the
  next who lack them.*
- **Stage 5, the consequences:** envy and the Gini, leaving, disputes as dilemmas,
  patronage. *Built 2026-11-28 (society.md §14.32): envy on spirits and mood,
  order's demand by the Gini, the households' dispute as a dilemma, masters and apprentices;
  leaving through the existing despair.*

Each stage is measured as §15.10 says, plus the divergence report (§5, phase 5) as soon as
it exists.

**Open steps of this phase** (the two phase-defining fixes of next_step.md §3, recorded
there in full):
- **B1 — traded prices as flows** (§14.30's own conclusion): demand and supply measured
  as flows, a price that clears them, a check that it tracks the planner's marginal
  value. Unifies the two-currency problem; the prerequisite of debt (D.2), employment
  (D.3) and the market's growth. Sequenced after the D5 decision (next_step.md §10).
- **B2/D10 — the art-comfort price** (§14.22, §14.26): the birth-projection experiment
  first (`--art-price=birth_projection` in `tools/metrics.gd`), counting the carvers as
  the control; adoption is the designer's call on the evidence of a larger matched-seed
  run.

## 5. Phases 2–5

**Phase 2: a longer ladder of methods, found by necessity.**
- Invention follows the binding constraint: the practice that leads to a method counts
  more while the price of the need it relaxes is high (a hungry winter teaches storage, a
  crowded town teaches law). This is one weight in `evo.practice()`, not a rule per tech.
- Past Bronze, institutions are methods like any tool: tallies and writing (records:
  spoilage, order's span), money (trade's cost, households' prices), law and courts
  (order's span, disputes), land tenure (H3 of §15.11), irrigation and the plough (land
  yield Y), iron (tools, arms), markets, and a state (tribute across settlements). Each
  is data: what practice and needs open it, and which model parameters it moves.
- Done when a long game climbs past the town on methods the tribe found, and a tribe
  that doesn't find them hits its level's ceiling instead.
- *Necessity and a first rung built 2026-11-29 (society.md §14.33): practice weighed by the
  shortfall of the need a method relaxes; tallies, the plough and law as data.*
- *The rest of the ladder built 2026-11-29 (society.md §14.34): writing, money, irrigation,
  iron, markets, the state. Done test, seed 2 over 120 days: 249 people with the methods,
  173 with the post-bronze ones forbidden (`evo.forbid`), stalled at the town. Still open:
  the city's ceiling in a longer game, and bronze, which these games never find.*
- *Bronze found 2026-11-29 (society.md §14.35): scouting is a priced choice, so tin beyond the
  fog is found; roads wait for the town and are priced by the walk they save.*

**Phase 3: every actor on one rule, at two resolutions.**
- Move the year's solve from `tools/society_calc.gd` into `society_model.gd`, stepped by
  the day: an **aggregate society** (people, hands per need, stocks, methods, standard).
- Rival clans and far settlements run on it: they grow to their own ceilings, learn, fall
  short in winter, raid when their safety price says war pays, trade when goods' prices
  differ, and pass methods on by contact. Delete `per_our_pop`, `era_days` and the
  coalition threshold. Their villages on the map are drawn from the aggregate
  (`rivals.develop()` reads it).
- Our home settlement stays agent-level. A settlement far from the camera may later run
  aggregated too, which is the road past a thousand people.
- Done when rivals differ from game to game for reasons a game master can read in
  `rivals.summary()`, and threat still grows with wealth (society.md §6: safety scales on
  wealth) without reading our size.
- *Built 2026-11-29 (society.md §14.36): the day in `society_model.gd`, each clan an
  aggregate society on it, raids priced by `raid_plan()`; `per_our_pop`, `era_days` and the
  coalition threshold deleted. Trade by prices built 2026-11-30 (§14.37). Still open: a far
  settlement of ours aggregated.*

**Phase 4: the player as influence.**
- The Council's policies grow with institutions: tribute and keep, land (common or
  household plots), labour, law, faith, trade, war. Each choice moves parameters only.
- Dilemmas come from conflicts in the state: a strike when tribute is high and civic low,
  land disputes, succession, schism, a rich family's founding. All in the shared dilemma
  format; the fixed-threshold triggers (overpopulation at 20, era dilemmas) become
  conditions on the state (the binding constraint, coverage, the Gini).
- Direct control of people stays (Tier 1), but nothing in the society's course needs it.
- Done when a game can be played to a city by policies and dilemmas alone.
- *Begun 2026-11-30 (society.md §14.37): Land, Courts, Labour and Markets policies opened by
  their methods; conditions on the state; the strike, the field dispute and the rich family's
  offer as state dilemmas; overpopulation on food. Still open: succession and schism, the era
  dilemmas' fixed texts, and the done test: the town's ceiling (215) was a mispriced site,
  fixed 2026-11-30 (§14.38); seed 2 reaches 328 by day 200 (265 without the late methods),
  still climbing, not yet a city.*
- *Succession and schism built 2026-11-30 (society.md §14.39): an office lost to a death or a
  departure is the state `vacant`, and the succession fills it (the blood, the ablest, or
  empty); a large tribe short of spirit splits over a prophet. An era's dawn names the need
  most short. Still open: the done test, a city by policies and dilemmas alone.*

**Phase 5: measure emergence.**
- A **divergence report** in `tools/metrics.gd`: games under different policy sets
  (`tests/policies/*.json`) and lands, compared on structure (hands per need, Gini,
  institutions held, size, wars). Bands for how far apart they must be.
- A **stylized-facts check** (VISION.md §4) against the model's own runs.
- Done when both run in CI beside the balance canary (warnings, not failures).
- *Built 2026-11-30 (society.md §14.39): `tools/metrics.gd --emergence` (the divergence
  report and five stylized facts; `--lands`), the policies `commons`, `households` and
  `warlike`, and a CI step beside the canary that warns. First reading: the groups diverge
  (ratio 1.76); food's share against methods and wealth against raids fail in 30-day games.*

## 6. Decisions still open

| # | Decision | Default we proceed on |
|---|----------|-----------------------|
| D1 | **The time scale.** Does a game year stand for a generation once past the band (shown at a rate that grows with the society), or stay literal? | Unchanged until phase 2; the phases don't depend on it |
| D2 | Should multiple people share a household? | Decided 2026-12-01: yes, as [families.md](families.md) designs it (a family pools ownership, each person still chooses work; marriage open). Steps 1–4 and 6 built 2026-12-02/03: `E.Family` owns the purse, goods and homes; children are born into their parent's family; crowded families split into branches; heads succeed; families wear a colour and are asked about in dilemmas; unused skills fade; marriage between families allies them (step 7, confirmed 2026-12-03) |
| D3 | **Realism or a visible climb.** Do food shares move toward history's 60–80%, or keep society.md's faster curve? | Keep the faster curve; match history's shapes, not its numbers (VISION.md §4) |
| D4 | **The PRD features.** Contracts, ranks, crisis command, victory paths: optional layer, trimmed, or retired? | Optional storyteller layer, kept working, not extended (§2) |

## 7. Other open work

Gathered on 2026-11-28 from the docs this plan retired (ROADMAP.md, city_proposal.md,
simplify.md, society_plan.md, PRD.md, and the built sections of make_it_fun.md; all in git
history). Each item names the phase it belongs to, or none.

**Core**
- **First playtest.** Follow the [winter playtest](make_it_fun.md#winter-playtest) on The Ford. During the broader hour at 2×, also note confusing sites, winter signs and unwanted pauses.
- **Hides come too slowly for cloth**: at day 120 the city had 0 hides and 0 cloth, so the
  weavers had nothing to weave (households stage 3-4, or a price on hides).
- **Art takes the left-over hands** (society.md §14.22): risk as a cost (stage 2) didn't
  make the fix safe; with it, births take the stores lower (§14.26). Open.
- **Coverage per tribe or per settlement**: one tribe-wide coverage today, so outposts
  share the village's healers and tools; per settlement belongs with phase 3's
  aggregates.
- **Inventions have no knowers**: the `known` factor reads techs only; methods as data
  (0.3) is where inventions and techs become one kind of thing.
- **The famine exception to `rest_below`** (`vice.steward.starving`): under the one rule,
  food at a critical gap should simply outweigh rest, a price, not a flag.
- **Growth and the city curve** (society.md §14.19): ~130 people at day 120 against the
  old city plan's ~500; phase 2's methods are meant to lift it, D1 frames it.
- **The steward's food near-misses** stay above G1's band (75-100%, band 60-90%), and the
  food bands want 16-20 seeds, not 4-8, before they are tuned.
- **LLM contexts stay small at scale**: every summary a persona reads is capped by counts
  (as `careers.in_words()` and the treasures are); check each new one at 1,000 people.
- **Looks keep pace**: stone wall blocks that follow the ring; a town that looks denser
  than a camp; a baked model for each new building.
- **The LLM game master over MCP**: waits until phases 0-4 have settled the operations it
  would expose.
- **More culture packs**: breadth after depth.
- **Numbers still in the code** (from a hardcoded-rules audit, 2026-11-28; its no-change
  part landed in efbb217): the stat pipeline (`unit_atk`/`unit_def`/`unit_speed`/
  `work_mul`: bronze, obsidian, the weapon rack, base speed, loads, sickness) into a
  `rules.json` stats table; and numbers in famine, winter herds, knowledge spread, rival
  parley thresholds, the field wedge, children's play, trade trips, hunt crits, contract
  sanitize bounds and the starting stock. For each, ask first whether the model should
  decide it (delete or fold it in) before moving it to data; most go with 0.3.

**Deliberate absences** (decisions, not oversights):
- People are **ungendered**: no rule reads sex; marriage is between any two people, and
  there is no gendered division of labour.
- No **boom-and-bust at town scale** yet: the sim's growth levels off rather than
  oscillating (D9's good/bad years are the open answer).
- No **pastoralism**: herds are hunted, not herded.
- No **travel on water** (F.6): rivers are crossed at fords and bridges, not plied.
- No **captives** (F.7): the beaten die, flee or are absorbed, never taken.

**Storyteller layer** (designed, not built; kept so, unless the layer is revisited, §2)
- Site factors for buildings (a river band, a ghost's site, `site_value()`) and timing (a
  best season per building, a food reserve beside `wood_reserve`).
- The frozen river (only if winters prove lacking); a reactive successor nemesis (only if
  the late game drags; the director's `bored()` is built).
- Partials: the forecast and the lookout tower; trait-pair crew friction; winters that
  remember two years back; the nemesis on the peaceful setting; "flee to new land"; the
  Council's LLM proposing challenges; trials through contracts; the temple in rank rites
  and festivals.
- Numbers left to the designer: the director's normal cap and decay (decay is the lever,
  make_it_fun.md G3), the dilemmas' `min_gap`, the director's `hold_while` as tension.

