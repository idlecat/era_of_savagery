# V2 step 0: counterexample harness

Step 0 of the build order in [OVERALL_DESIGN.md](../../docs/v2/OVERALL_DESIGN.md) §12.2: small hand-built cases, each written so that the design could fail it, run before the machinery they test exists. It is engine-independent like the design (Python, standard library only), and `experiments/.gdignore` keeps Godot from scanning it.

```sh
python3 -m unittest discover -s experiments/v2_step0 -v      # 66 tests, ~30 s
python3 experiments/v2_step0/table_memory.py                 # what departure tables cost a 5-million-person world
python3 experiments/v2_step0/gate.py [seeds] [--polity]      # the observation-effect gate, 1600 seeds, ~1 min on 10 cores (--polity ~3)
```

- `resource_budget.py`: analytical CPU/RAM/disk worksheet for [OVERALL_DESIGN.md §13](../../docs/v2/OVERALL_DESIGN.md#13-resource-budgets-and-architecture-decisions), separate from the mechanism tests and benchmarks. Run `python3 experiments/v2_step0/resource_budget.py` or add `--json`; inputs are assumptions, not measured whole-world performance.
- `keyed.py`: keyed randomness (OD §5.1). Every draw is a pure function of its key: binomial and hypergeometric draws by inverse CDF on one keyed uniform, and a keyed permutation (a Feistel cipher with cycle walking) that is never stored.
- `mechanisms.py`: the smallest form of each mechanism, as the docs describe it. Where a review made the docs replace a rule, the replaced rule is kept as `old_*`.
- `settlement.py`: one settlement's coarse books over ten years with the mechanisms together: households by composition and reserve label, adults by origin group, children by single year of age, attached (named) households inside those counts, two-stage household events with minimal clamps, the reserve and its controller, immigration by arrival bin, Great Persons from the reserve. `Settlement.check()` runs the OD §11 invariants after every season. Switches keep the replaced rules: `PICKS = "detach"`, `CLAMP = "redraw"`, `RESERVE = "reserve-born"` (and `"recruit"`, within one settlement). `Polity` and `run_polity` run four settlements sharing the reserve controller (`RESERVE = "polity"`), only the first observed and shocked.
- `gate.py`: the observation-effect gate (V§8) on that settlement.
- `chain.py`: migration chains over a few settlements: departure bins with provenance and fate layouts, onward links by position, pools with dated greedy matching, root identities, exposure. Switches keep the replaced rules: `CLAIM = "back"`, `ID = "movement"`, `POOL_MATCH = "undated"`.
- `mechanisms.DepartureTable` / `resolve_back`: one origin season's departures over every exit, read from its household event table, and a household resolved backwards across seasons by composition. `MergedBin` / `resolve_chain`: seasons merged into a year with their tables kept, and a household's whole chain claimed from either end (`summed_table` keeps the rejected merge). `great_person_draw`: a Great Person's attributes from the reserve, with its fallback.
- `scheduler.py`: the scheduler (OD §5.2) on a toy world whose steps are pure functions (transfers admitted in canonical order against a room, contexts read at a version, dated commands re-opening a step). `Barrier` is the baseline; `Pairwise` is the extension with promises, run under a seeded thread schedule (a random interleaving of plan, start, finish and commit), optionally interactive (a displayed date, computing ahead, committing up to it, commands issued while it runs). Switches keep the rejected rules: `start_rule = "reached"` (the plain horizon rule), `"past"` (potential senders = those that have sent), `read_rule = "latest"`.
- `test_step0.py`, `test_settlement.py`, `test_chain.py`, `test_departures.py`, `test_merge.py`, `test_great_person.py`, `test_scheduler.py`: the counterexamples. Wherever a replaced rule exists, the test also checks that the counterexample catches it, so a passing test is known to be able to fail.

## Covered

| Counterexample (V§8, OD §11) | Test class | Old rule it catches |
|---|---|---|
| Sampling coupling: aggregates independent of naming; named members at the cell's rate | `CoupledSplit` | — |
| Uniform named outcomes: one death among a hundred named | `CoupledSplit` | id-order assignment always kills the lowest id |
| Whole against split seasons: lazy dyadic dates | `DyadicDates` | — |
| Kin allocation: two households and one migrant; every household resolved; two from one household; exchangeable marginals | `KinAllocation` | independent `Binomial(L, 1/H)` loses or doubles the migrant ~50% of the time |
| Scarce fate across lanes; claims never move another slot; history stays put | `Layout` | the shrinking-pool fate draw depends on claim order |
| Pooled chronology: an onward move in year 5 never pinned on a year-20 arrival; claim stability | `PooledChronology` | the date-blind pooled layout |
| Observed households before ageing: facts never contradicted, clamps counted | `ObservedHouseholds` | — |
| Reserve through a cross marriage with a named partner | `Reserve` | the ½ rule with forcing lets naming move the reserve |
| All mechanisms together for ten years: every invariant every season, unobserved, ordinary and dense observation, with and without a shock | `test_settlement.Invariants` | — |
| Identical aggregates and Great Persons until the first clamp | `test_settlement.Contract` | member labels drawn from the anonymous only change the books with no clamp |
| The observation-effect gate can fail | `test_settlement.Gate` | detached picks (named people outside the hazards) fail it |
| Identity along a chain, sampled from either end; exposure never changes anyone else's id | `test_chain.ChainIdentity` | claiming only back to the root; a new id per movement |
| A person named before leaving, with returns home | `test_chain.NamedBeforeLeaving` | — |
| Chronology through a pooled group | `test_chain.PooledChronology` | the undated pooled match |
| A household's leavers across simultaneous destination bins and a competing exit | `test_departures.AcrossExits` | each bin allocated on its own (review 6's counterexample) |
| A household resolved backwards across seasons | `test_departures.AcrossSeasons` | an index per season chosen independently |
| Partial-season exits follow the hazard | `test_departures.HazardDates` | uniform dates within the season |
| A household resolved backwards when births and deaths also change it | `test_departures.WithBirthsAndDeaths` | review 6's rule (composition after departures = what is known later) counts the unborn |
| Every slot keeps its household across a merge | `test_merge.SlotsSurviveTheMerge` | — |
| Claims before and after a merge, from both ends, then every household resolved: each leaver once, nobody over capacity | `test_merge.EveryHouseholdAcrossTheMerge` | a destination claim resolved only backwards (about half the households left with no index) |
| A merged year's tables | `test_merge.SummedMerge` | adding the seasons' tables (three quarters of the leavers belong to nobody) |
| The date of a slot claimed after a merge | `test_merge.ClaimDateAfterMerge` | dating it anywhere in the merged bin (about 3/4 contradict the household's season) |
| Great Person exhaustion: no pick, one, every eligible non-reserve member, everyone; reserve with no eligible member; empty reserve | `test_great_person.Exhaustion` | drawing from the anonymous members, nearest age when all are named |
| Every non-reserve household of the combined settlement named | `test_great_person.InTheSettlement` | — |
| Two mutually linked nodes at zero lookahead; a three-node cycle on unequal steps | `test_scheduler.ZeroLookahead` | the plain horizon rule deadlocks |
| Equal-date delivery from two senders, one on its first link | `test_scheduler.EqualDateDelivery` | waiting only for nodes that have sent before (67 of 200 schedules wrong) |
| The equal-date context race | `test_scheduler.ContextRace` | reading whatever is committed (134 of 200 wrong) |
| Pairwise against the barrier on the barrier's step plan; one history on mixed steps | `test_scheduler.AgainstBarrier` | — |
| A zoomed day-stepping node beside a year-stepping region, commands at the displayed date, replayed headless | `test_scheduler.Interactive` | — |

## First finding, in isolation

**Clamp rate against observation density** (coming of age in two-child households; the toy truth is itself exchangeable):

| Households | Observed | Clamp rate per season | Mean correction (households) |
|---|---|---|---|
| 20 | 2% | 0.008 | 0.008 |
| 20 | 10% | 0.021 | 0.021 |
| 20 | 30% | 0.065 | 0.070 |
| 20 | 75% | 0.370 | 0.469 |
| 100 | 10% | 0.002 | 0.002 |
| 100 | 75% | 0.248 | 0.481 |

In isolation, under ordinary observation the clamp is rare; the combined runs below show it is not once member labels are drawn too. Under dense observation it is the norm, even here, where the truth is exchangeable: a draw that ignores the facts conflicts with them once facts pin much of a cell. So the observation-effect gate (V§8) is not a formality. Dense observation of small settlements is exactly where it will be decided, and the downstream measurement, not the clamp count, is what matters. If the gate fails there, the candidates are: carry more household state (for example, counts of households by number of children near a transition), or limit how densely one settlement can be named.

## What the combined runs found, and changed in the docs

1. **Second-stage draws over the full counts.** The members (origin groups, ages) involved in a household event must be drawn over all members, named included, as if nobody were named, and the named ones taken out afterwards; the draw is needed even when every household involved is named. Drawing from the anonymous members only, or skipping the draw when only named households moved, changed the books before any clamp in most runs. (V§3, OD §5.3.)
2. **Clamps are frequent, small, and unbiased.** With a tenth of the 200 households named, the first clamp came around season 2 and runs had ~24 clamps (one per ~33 named household-seasons, mean correction 1.3 households); with three quarters named, ~138. Most are member-label clamps: a named household's exact members are rarely the few members a draw picks. The isolated test above (table) measured household-composition clamps only, which is why it looked rarer. Making clamps minimal (fix only contradicted cells, keyed) instead of redrawing the remainder barely changes how far runs drift apart: after the first clamp, trajectories mostly decorrelate within the decade (mean |population difference| at year 10: 18-21 against 35 between independent seeds).
3. **The gate passes, and needs many seeds.** 1,600 paired seeds, deaths and out-migration per initial resident, shock effect and no-shock level:

   | | Deaths, shock effect | Deaths, no shock | Out-migration, shock effect | Out-migration, no shock |
   |---|---|---|---|---|
   | Ordinary (10%) | -0.07 ± 0.16 pp | +0.05 ± 0.12 pp | +0.02 ± 0.13 pp | +0.02 ± 0.09 pp |
   | Dense (75%) | -0.02 ± 0.17 pp | +0.03 ± 0.12 pp | +0.04 ± 0.13 pp | -0.05 ± 0.10 pp |

   Tolerance ±0.33 pp (a third of the behaviour gate's floor and of 15% of the reference effects, +1.8 pp and +1.3 pp). All pass; the negative control fails. At 40 seeds every cell was inconclusive, at 400 most were: because trajectories decorrelate, the paired difference has the noise of independent seeds.
4. **Chains must be claimed both ways.** Links match by position among unclaimed slots, so exposing someone mid-chain must claim forward to where they are now as well as back to the root; claiming only backwards broke identity on every seed. With chain claims: one id from either end, exposure never changes another person's id, no duplicates among 482 people named before leaving (137 back home), and dated pooling never moves anyone before arrival (undated: 32 of 2,205 chains). (V§4, OD §6.2.)
5. **Great Persons, by event id** (review 6): after the first clamp 68% (ordinary) and 74% (dense) of events have a different person, so the share that differ is reported, not gated; their attribute shares are gated for bias. Origin passes; composition is inconclusive at 1,600 seeds (two adults +0.9 ± 1.1 pp against ±2.0; with children, dense, +2.0 ± 1.1 pp against ±2.7). Recruiting within one settlement, the gate's Great Person part did not pass; with polity recruitment it does (finding 8).
6. **Departures and dates** (review 6): per-bin leaver allocations let a household lose more members than it had across simultaneous bins and across seasons; one departure table per origin season, over all exits, resolved backwards by composition, cannot. Exit dates now follow the hazard (50% of a season's exits in its first half at hT = ln 4, not 37.5%).
7. **The reserve must recruit outside itself.** Recruiting only reserve-born households, the reserve fell from 4.8% to 2.8% of households in ten years (worst seed 0.7%): at a few percent, most of its unions cross the label and leave it. A controller that also labels anonymous non-reserve households as they form holds it at 4.7%. Under dense observation recruitment runs short of anonymous households (~2 logged clamps per run, share 4.4%), and the drawn Great Persons' share from households with children rises by 2.1 ± 1.5 pp (base 54%): within a third of the tolerance, but real. No Great Person met an empty reserve in 1,000 draws. (V§5, OD §3.6.)
8. **Polity-level recruitment** (`gate.py --polity`: four settlements, the first observed): the polity's reserve holds at 4.7% under any naming, but the densely named settlement's own reserve still sags to 4.3%, because recruits from elsewhere cannot fill it. At 4,800 seeds every gated cell passes, demographic (largest |mean| 0.06 pp, ±0.05–0.09 against ±0.33) and Great Person attributes. Dense naming still shifts the observed settlement's Great Persons measurably: two adults +1.21 ± 0.68 pp (tolerance ±2.02), with children +1.59 ± 0.67 pp (±2.78). At 1,600 seeds the two-adults cell was inconclusive (+0.94 ± 1.17). A cap on naming density per settlement is the remaining lever; it is not needed to pass here.
9. **What departure tables cost** (`table_memory.py`): for 5 million people in 5,000 nodes, full per-season tables take 257 MB a decade and 1.5 GB over 60 years, 80–95% of it households that lost nobody. Keeping only households that lost someone to departures takes 16 MB a decade; a one-generation horizon of 25 years is ~40 MB, the design's largest single store. That needs a backward resolution that does not assume departures are the only change: review 6's rule counted members born later as present earlier. The new rule reads births from ages, draws the household's own deaths as facts, and weighs "lost nobody" by today's histogram as an urn (`resolve_with_facts`). It never gives a household more leavers than it had; its declared bias is kin abroad 55% against 58% in truth with five households resolved per world (leavers 6% short), 54% against 58% with all resolved (11% short), and 42% (34% short) without the urn.

10. **The scheduler's pairwise extension passes on a toy** (`test_scheduler.py`): every case of OD §5.2 gives one history under every thread schedule, and the barrier's own history when run on the barrier's step plan. Two things it changed in the docs. A promise must be about *committed* output: a step computed ahead under the interactive horizon has made transfers no receiver may see, so it promises nothing, and a year-stepping region beside a zoomed node computes its year only when the display reaches its end. And "identical to the barrier" holds on the same step plan only; on mixed step lengths the difference is a resolution difference, for the batching check. Over 12 interactive runs, 143 commands (40 inside the region's year) discarded and re-ran 43 computed-ahead steps, and no command fell in a committed step.

11. **Kin across a merge** (`test_merge.py`): keeping each season's table through the merge keeps every claim and resolution exact, but two rules had to change. A destination claim must take its origin household's whole chain, forward to a household now as well as back: resolved only backwards from the slot's season (the docs' first wording), the later seasons stay unclaimed, each size's unclaimed indices stop matching across seasons, and with a third of slots claimed from the destination about half the remaining households (797 over 40 worlds of 40) found no index. With whole chains, none. And a slot claimed after a merge is dated in its own season while the table is kept, not anywhere in the bin. Without births and deaths whole chains are exact; with them the "lost nobody" urn of finding 9 makes exhaustion a counted shortfall.
12. **Great Person exhaustion** (`test_great_person.py`), hand-built: the reserve draw and its fallbacks are the same whatever is named, down to every non-reserve member; naming the whole combined settlement never touches the reserve's counts. The rejected anonymous-pool sketch changes the person with a single pick and, with every eligible member named, falls back to another age.

## Not yet covered

- The scheduler on real threads and step costs, polities as senders, and the batching check (arrival timing from long-step nodes against an all-seasonal run).
- Whole-chain resolution with births and deaths across a merge, measured (exhaustion counted under the urn).
- Worst-case cost: claim latency and pending storage as population grows. The chain walk recomputes pool matches per step here; the docs' per-block counts are not built.
- Calibration: the settlement's rules are a toy; the gate's verdict is about the mechanisms, not about any real rule file.
