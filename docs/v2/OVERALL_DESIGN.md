# V2 overall design

Status: design proposal, engine-independent. [VISION.md](VISION.md) says *what* v2 promises and how the promise is tested. This document says *how a system that keeps that promise is built*: its components, data, algorithms and storage. It assumes nothing about the game engine, the language or the current code base. Where it uses a section number like "V§4", it means a section of VISION.md.

## 1. Design goals and constraints

The design is driven by eight requirements from the vision:

1. **Scale.** The world holds millions of people across thousands of settlements over centuries. The cost of a step must depend on the number of nodes and active links, never on population. Per-person state exists only for **sampled** people: player picks, Great Persons, and the kin their sampling makes into facts.
2. **Determinism.** The same world seed, rule set and command log produce the same world, regardless of camera, thread count, or the order in which detail was requested.
3. **Exact accounting.** People and goods are integers, moved by explicit transfers. Every change has a dated cause.
4. **Three classes of truth.** Established facts, unresolved structure and reconstructed detail are stored separately, and the boundaries between them are enforced by the data model, not by convention.
5. **One rule set, many resolutions.** A single set of household rules is run per household where detail exists and on representative households where it doesn't.
6. **Rules are data.** Rates, thresholds, events and their verbs live in versioned rule files. Code provides the machinery.
7. **One command surface.** The UI, an external game master (LLM or script) and the tests change the world through the same named commands, and read it through the same queries.
8. **History has actors above the household.** Countries trade, fight, tax and govern (V§1); that behaviour is modelled at polity grain, by its own rules (§5.6), not left implicit in household rates.

## 2. System overview

```
             ┌───────────── clients ─────────────┐
             │ map view · settlement view ·      │
             │ person view · game master · tests │
             └───────────────┬───────────────────┘
                     commands │ ▲ queries / event stream
             ┌───────────────▼─┴─────────────────┐
             │        Command & Query API        │  validation, ids, permissions
             └───────────────┬───────────────────┘
   ┌──────────────┬──────────┼───────────┬──────────────┐
   ▼              ▼          ▼           ▼              ▼
Scheduler ──▶ Step engine  Ledger    Reconstruction  Sampling
 (calendar,   (rules over  (flows,   (refine,        (picks,
  event       cells,        slots,    coarsen,        Great Persons,
  queue)      entities &    stocks)   constraints)    claims)
              polities)
   │              │          │           │              │
   └──────────────┴────┬─────┴───────────┴──────────────┘
                       ▼
               World state store
   books · ledger · cause log · fact journal · entity store
                       │
                       ▼
          Persistence (snapshots + journal)

  Optional, outside the deterministic core:
  Daily solver (temporal zoom)   Narrator (LLM text over facts)
```

The **deterministic core** is everything inside the box: scheduler, step engine, ledger, reconstruction, sampling and the state store. It has no clock of its own, no rendering, no network and no non-seeded randomness. The **daily solver** and the **narrator** are plug-ins with narrow contracts (§9 and §10).

## 3. Data model

### 3.1 Identity

- Every persistent thing has a **typed 64-bit id**: node, household, person, record, event, fact, polity. Ids are never reused.
- Ids are **derived, not allocated**, wherever detail is lazy. A slot's person id is `H(world_seed, "slot", pair_id, seq)`, so the same virtual person has the same id however and whenever it is materialized. Ids for things that are created by an event (a Great Person, a household founded at a refinement) derive from the event id and an index.
- `H` is a fixed, versioned hash. A counter-based generator (§5.1) is built on it.

### 3.2 The world graph

- **Spatial nodes** form a tree: world → region → settlement. A node is either a **region node**, holding aggregate books for an area whose settlements are not tracked separately, or a **settlement node**. A region can be split into settlement nodes, and settlement nodes merged back, as importance changes (§6.6).
- **Links** form a graph over nodes: transport (cost, capacity, seasonality), and the pairs that have exchanged people or goods. Links are created when a flow first arises and are the unit for ledgers.
- **Membership** is a separate graph: polities, jurisdictions, overlapping claims, stateless populations. A node belongs to zero or more polities with dated membership, so geography and political membership never get confused (V§1). A polity is itself a small state-holding entity stepped by the macro layer (§5.6). And the spatial tree is a home, not a cage: a population without fixed settlements — nomads, a refugee column — is a node with region-like books, re-parented as it moves by a dated, camera-independent operation.

### 3.3 Books: the coarse state of a node

A node's books are a small fixed-shape table, stored **column-wise** (one array per quantity):

| Dimension | Example | Size |
|---|---|---|
| Household type | single, couple, couple with children, extended | ~4 |
| Wealth tier | poor, middling, rich | ~3 |
| Age class (for member totals) | child, adult, elder | ~3–5 |

For each (type, tier) cell: an integer household count, integer member totals by age class, and integer stock totals per good. For the node as a whole: productive capacity (land, tools), institutions (policy values), and the settlement context derived each step (prices, food per head). A node's books are a few hundred integers. Means are always derived (totals ÷ count) and never stored.

### 3.4 Ledger

- **Flow records.** For each link pair, people moving between its two ends are numbered by a pair-scoped **sequence number** as they move. A record is a **date bin** over a range of sequence numbers. It holds the composition counts of that range, and the explicit entries for slots already claimed.
  - Bins start seasonal and later merge into years, then decades (§6.5).
  - Sequence numbers never change, so slot ids are stable across merges.
  - A bin also records the origin's household count by type over its date range, so a later kin claim has its denominator (§6.2): the chance a household of type T lost a member to the pair is the bin's leavers of type T over the origin's households of that type then — an approximation at year and decade grain.
- **Migrant stocks** `D(A→B)`: the people from A now living in B, by tier. They are updated by arrivals, deaths and returns, and read by the migration rule.
- **Goods and obligations**: trade flows, debts, taxes and military commitments. Each is a record with one source, one destination, a due date and a settlement entry. Goods are reserved at the source from creation.

### 3.5 Cause log and fact journal

- The **cause log** is the append-only list of dated events with scope: what happened, where, when, for how long, and to whom (cells, a node, a link, a person). Shocks, policies, wars and Great Person events all go here. It is how a snapshot explains its past (V§5).
- The **fact journal** is the append-only list of **established facts**: a person exists with these attributes, a slot was claimed by this person, a household existed at this date, this person did this. A fact is never edited. A later fact may supersede the *current* value (a person's wealth now), but never the history.
- Reconstructed detail that has acquired identity *is* recorded as facts. Reconstructed detail that hasn't (an unnamed crowd, wording) is never stored, and is regenerated deterministically when shown.

### 3.6 Entity store

- **Sampled people**: id, the household they belong to, current attributes (age, health, skills, wealth share, occupation), relations (as ids), and an index into their facts.
- **Households of sampled people**: members (ids for the sampled, counts for the unsampled), stocks, and type. A materialized household is **carved out of its cell** — the cell's household count and its member and stock totals each drop by its amounts — so the books and the entity store never count anyone twice, and the unsampled members live only in the entity's counts.
- **Great Person registry**: person id, the event that created them, and their influence inputs (§6.4).
- Two tiers of storage:
  - **Active entities** are in focus or in a live event, kept as rich objects.
  - **Dormant entities** are packed fixed-width records plus a compressed fact list, advanced only at their seasonal boundary.

### 3.7 Rule set

The rule set is a versioned, data-only package:
- **Household rules:** verbs with parameters, such as eat, work, wear, bear, die, leave, marry, relabel.
- **Context rules:** prices, food per head, migration attraction.
- **The step order.**
- **Event definitions:** shocks, policies, and the events that create Great Persons.
- **Type signatures and tiers.**
- **Names and language data:** sampled people are named people; name pools, titles and kinship words are data, versioned with everything else.
- **Budgets and tolerances.**

Every save and every fact records the rule-set version it was made under.

## 4. Resolution model

There are two independent axes (V§3):

| Who is represented | How time is stepped |
|---|---|
| **Region** — one set of books for many settlements | **Coarse step** — a year or more, for distant, quiet regions |
| **Settlement** — books per settlement | **Season** — the default step |
| **Refined settlement** — books plus named households for the people and constraints that need them | **Day** — temporal zoom, one settlement at a time (§9) |
| **Sampled entity** — a named person or household, inside any of the above | |

Refinement is **incremental**, not all-or-nothing. Opening a settlement materializes only the households the view or a constraint needs: a street, a family, an applicant pool. The rest stays as counts in the same books, minus what was taken out. The cost of looking is proportional to what is looked at.

## 5. Core algorithms: the step

### 5.1 Deterministic randomness

There is no shared random stream. Every draw is `R(world_seed, purpose, subject_id, date, index)`: a counter-based generator keyed by the hash of those values.
- Adding a draw for one purpose cannot shift another.
- Nodes can be stepped in parallel in any order.
- A draw is a pure function, so asking twice gives the same answer. This is what makes lazy reconstruction reproducible.

Integer outcomes from probabilities use **binomial and multinomial draws** built on `R`, so populations stay integral.

### 5.2 Scheduling

- The **calendar** is world dates. Each node has a step length: a season by default, longer for quiet regions, days for a zoomed settlement.
- A **global event queue** holds dated items: cause-log events, record due dates, scheduled policy changes and Great Person checks.
- The scheduler advances by **conservative synchronization — pairwise, not global**. A node's step ends at the earliest of: its own next boundary, the next dated event whose scope includes it (its node, an ancestor, a polity it belongs to), or the next arrival due at it. Two rules make parallel execution exactly reproducible:
  - **A step never crosses an arrival date.** An arrival is never due before the end of the step that created it, so a node waits, before beginning a step, for every live sender whose current step ends *strictly before* the step's own end; all arrivals inside its interval are then known, and the step applies each at its due date, splitting there — safe because rules are rates over `dt` plus dated events (V§3). Pending arrivals are in transit, owned by their record.
  - **Context reads reach only into the past.** A step reads a neighbour's context as the snapshot published at the neighbour's last completed step end before this step's start — never one dated after its own start — waiting for that step end if it is still running.

  Both rules point strictly backwards in time, so no two steps can wait on each other and the step-dependency graph is a DAG ordered by dates: any execution order produces the same world. Synchronization is pairwise: a long quiet step is cut only by interactions *involving that node* — a transfer between two other nodes never slows a region down.

- **Cost of pairwise synchronization: batched arrivals.** Because an arrival is never due before the end of the step that created it, a person who leaves early in a quiet region's year-long step arrives no earlier than that year's end. Arrivals from long-step nodes therefore come in **batches at step ends**, late by up to one step. This is the price of letting quiet nodes take long steps, and it is acceptable only while their outflows are small. It is bounded two ways:
  1. **Resolution selection limits it.** A node whose outflow to an active neighbour exceeds a declared share of that neighbour's inflow is not quiet, and its step is shortened (§6.6).
  2. **It is measured.** The batching check (§11) compares arrival timing and the receiver's outcomes against a run with every node on seasonal steps, within a declared tolerance.

  The global barrier, where every node steps to the next interaction anywhere, is the simpler form and has no batching. It is fine for the four-settlement experiment (§12.2), but cannot scale, because any transfer anywhere would cut every quiet region's year into seasons.

### 5.3 The step of one node

Each node runs the fixed step order from the rule set:
1. Apply dated events and record amendments.
2. Draw exits per cell, as one multinomial (die, leave, stay) against current integer totals. Sampled people use the same rule, drawn individually.
3. Births to survivors.
4. Ageing between age classes.
5. Household events and relabelling: whole households move between cells, with whole members.
6. Production, consumption, wear.

Rules are evaluated **once per cell, on the cell's representative household** (means derived from totals), against the node's context.
- Where a rule's threshold falls inside a cell's spread, the cell is split by a finer tier (targeted splitting, V§9 Q7). This is configured per rule set and checked offline against the reference (§11).
- Rules that couple households (markets, matching) are evaluated at the **context**: the node computes aggregate supply and demand and sets prices, and every household rule reads the price.

### 5.4 Between nodes

**Departures.** The step produces departures as counts per cell and destination. The destination is chosen by a migration rule that reads both ends' contexts, the link cost and the migrant stock `D(A→B)`. Each departure is appended to the pair's sequence. Its composition goes into the current season's bin, and the people are carved out of the origin's books in the same step.

**Transfers** are applied inside the receiving node's step at their due dates (never earlier than the end of the step that created them), in canonical order (by record id) when several fall together. The result is therefore the same for any thread schedule.

### 5.5 Parallelism

Within a step, a node is independent: it reads only its own books, its neighbours' published context snapshots (§5.2), and `R`. Steps run in parallel over nodes; transfers are applied at their due dates, in record-id order. The cost per interval is O(nodes × cells × rules) plus O(transfers) plus O(active sampled entities). None of these terms involves population.

### 5.6 Polities: the macro layer

Household rules alone make a demography, not a history: the vision's world has countries that trade, develop institutions and fight (V§1), and the design needs one home for that.

- A **polity** is a node-like entity with its own small books — a treasury, forces, laws and offices as policy values — plus its memberships (§3.2). The same scheduler steps it on the same calendar, at its own cadence (annual by default), by rules in the same rule set.
- **Polity rules** read aggregates of their member nodes (taxable capacity, the wealth distribution, discontent proxies) and emit dated events and transfers: a declared war becomes levies — transfers of people with return dates — and battle events; a tariff becomes a cost change on a link; a coronation fires a Great Person check (§6.1). A polity never touches a member node's books directly, only through events and transfers, so the one-owner and accounting laws hold unchanged.
- Polities are themselves subject to importance: most are a page of numbers and a policy list; one at war gets event-level detail. Cost scales with polities and their interactions, never with the people under them.
- The first experiment (V§8) excludes this layer entirely; the slot exists so that war, trade policy and institutions have somewhere to arrive without redesigning the core.

This layer stays in the design, though not in the first experiment. Without it, V§1's countries that trade, fight and govern would have no place to go. Its rules are gated the same way as the household rules once a world exists to test them in.

## 6. Core algorithms: detail on demand

### 6.1 Sampling

There are two sources, with opposite obligations (V§5):

- **Pick (observation).** The player selects someone by a filter (a settlement, a household type, "an apprentice"). The pick draws one member from the node's **camera-invariant partition**: cells plus materialized households plus people in transit. It uses `R(purpose = "pick", node, pick_id)`, with the pick id assigned from the command log, so the same command log returns the same person. A pick can also name someone already on screen: a view's background people are drawn deterministically with the view's own keys, so "the person on this screen" has a stable id, and picking them promotes exactly that person. Either way the pick makes them concrete without changing any rule input.
- **Great Person (cause).** An event rule fires: a breakthrough, a war, a revolt, a founding. Its definition names the agent it needs (age range, skills, tier), and the draw takes them from the same camera-invariant partition, with `R(purpose = "great", event_id)`. If the person drawn was already picked, they are the same person.
  - Great Persons are budgeted per node and era, and only events above a significance threshold create them.
  - Their attributes then become rule inputs (§6.4).

Either way, a sampled person is **promoted**: their household is materialized and carved out of its cell (§3.6) — or, for someone in transit, their slot is claimed (§6.2) — into the entity store, people, stock share and all. Population is not changed.

### 6.2 Drawing a sampled person's world

When someone is sampled, their immediate world is drawn at once:
- **Household.** Drawn from their cell: its type signature, the other members' ages (still as counts unless they are sampled too), and its stock share.
- **Kin abroad.** For each pair whose flow left this node, the chance that this household lost a member to it is the bin's leavers of matching type over the origin's households of that type then — the denominator the bin records at creation (§3.4). If the draw says yes, a slot is **claimed**: the first unclaimed slot on this side whose descriptor matches, scanned by sequence number. The claim becomes a fact, and the slot's person becomes a sampled entity at the destination.
- **Siblings across years** share a sibling-group key, computed from the slots' descriptors, so both sides agree on who is kin.

Both sides scan with the same procedure and each reads only its own claims, so the pairing doesn't depend on which side was sampled first (V§4).

### 6.3 Refinement and coarsening

**Refine** a node or a part of one (a district, the applicants for an office):
1. Collect the constraints: claimed slots that name this node as an origin or a destination, sampled people and their households, Great Persons, and open obligations.
2. Place the constraints first, in id order.
3. Allocate the free remainder canonically. For each cell, draw the needed households by `R(purpose = "refine", node, cell, index)`, with members as multinomial draws from the cell's age-class totals, checked against the type signature.
4. Check feasibility. Totals must match, signatures must hold, and every constraint must be satisfied.
5. Commit. Named households that acquire identity become facts. Households shown only as background stay regenerable and are not stored.

**Failure.** If no feasible allocation exists, nothing is committed. A report names the violated constraint, and the coarse state stays authoritative.

**Coarsen.** Fold non-sampled refined households back into cell totals. Keep sampled entities, facts and obligations. Stop rendering-only detail.

### 6.4 Sampled people over time

Sampled people advance at their node's step boundary, by the same household rules, drawn individually with the same rates the cells use and keyed by their own id. Nobody is counted twice: the node's members partition exactly across cells, materialized households, transit and records (§11), a promotion moved the person out of the books, and every later change to them is a dated fact.

A **Great Person's influence** is a named input of specific rules: a leader's skill multiplies a battle's strength, an inventor's skill sets the chance of a breakthrough. The influence lasts while they live and is logged as a cause. This is the only way an individual changes aggregates, and it works identically whether or not anyone is watching.

### 6.5 Ledger compaction

On the world calendar, bins older than the retention window merge: seasons into a year, years into a decade.
- Counts add up. Claimed slots stay as explicit entries.
- Sequence numbers, and so slot ids, are unchanged.
- A claim after a merge draws its exact date inside the bin.

Migrant stocks are separate from bins, so compaction never changes behaviour. Memory per pair grows with the number of bins, not with the number of migrants.

### 6.6 Choosing resolution

Resolution follows **simulation importance and error, never the camera alone**:
- A region splits into settlement nodes when its internal spread is large: unequal shocks, a war front, a famine in part of it.
- A region also splits when an event or a sampled entity needs a specific settlement.
- Settlements merge back into a region when they are quiet and similar. A node is **quiet** only while its outflow to every active neighbour stays below a declared share of that neighbour's inflow; past it, the node's step is shortened so its arrivals are not batched (§5.2). Splitting is a refinement and merging is a coarsening (§6.3): claimed slots, sampled entities, facts and obligations are kept and re-scoped; only the regenerable remainder folds back into the region's books.

The camera can request detail for display. That refinement is incremental (§4) and changes no rule input. Splitting and merging are dated, camera-independent operations, so the world is the same whatever was watched.

## 7. Persistence

- **Snapshot + journal.** A save is the latest snapshot plus the command log and the fact journal since then.
  - A snapshot holds the books (column-wise), the ledger, the entity store with every established fact to date, the cause log, the scheduler queue, the rule-set version and the seed.
  - Replaying the command log from a snapshot must reproduce the next snapshot exactly. This is also the regression test for determinism.
- **What is never stored:** unnamed reconstructed detail. It is regenerated from `R`.
- **Dormant compression.** Dormant sampled people are kept as packed records plus a compressed fact list. Ids, facts and anything referenced are never dropped.
- **Versioning.** Rule sets are versioned. An old save runs under its own version, or is migrated by an explicit, logged migration.
- **Initial worlds** are data: a scenario file (the experiment's fixed four-settlement world) or a seeded generator. A save records which and the seed; nothing else in the design depends on the difference.
- **Size.** It grows with nodes × cells, links × bins, and sampled people × their facts. It does not grow with population.

Rough orders for a large world:
- 10³–10⁴ nodes × a few hundred integers: about 1–10 MB.
- 10⁴ links × tens of bins: about 1–10 MB.
- 10⁴–10⁵ sampled people at under 1 KB packed: about 10–100 MB.

## 8. Command and query API

Every change is a **named command with structured arguments**, validated at the boundary: ids whitelisted, numbers clamped, rules never bypassed. The core commands are:
- `step(until)`
- `fire(event_id, scope)`
- `set_policy(polity, key, value)`
- `pick(node, filter)`
- `follow(person)`
- `appoint(office, person)`
- `refine(node, part)` / `coarsen(node)`
- `split(region)` / `merge(nodes)`
- `zoom(settlement, from, to)`

Every readable state is a **query returning a plain structure**, for example `summary(node)`, `ledger(pair)`, `person(id)`, `causes(scope, dates)` and `trace(figure)`. `trace` walks from an aggregate change to its dated causes and sampled people (V§6).

The core emits an **event stream** that clients subscribe to: event fired, fact added, Great Person created, refinement failed.

The UI, the game master and the tests use exactly this surface. The command log is what saves and replays record.

## 9. Temporal zoom: the daily solver contract

The daily solver is any detailed simulation that can satisfy this contract (V§3):
- **Input:** a refined settlement (named households, stocks, context), an interval [d₁, d₂], and the dated world events inside it. The seasonal rule does not run over a zoomed interval — the interval is refined out of it — so there is no separate budget to reconcile against: the solver's deltas are the interval's only entries, and the books accept exactly those.
- **Output:** the state at d₂, plus the deltas (births, deaths, departures, consumption, production, wear) as ledger entries.
- **Obligations:**
  - The deltas reconcile exactly against the books.
  - Facts created during the zoom go to the journal.
  - The solver uses `R` keyed by its own purposes.
  - Over many intervals its rates agree with the seasonal rule within declared tolerances. This is calibrated offline (§11).

If calibration fails, the fallback is a **presentational** daily view. It generates illustrative days that spend exactly the seasonal books, with no second solver.

## 10. Narration

An optional narrator, such as an LLM, reads queries and the fact journal and produces text. It **never writes facts**. It can propose events or dilemmas only as commands, through the same validation as anyone. Text is marked as narration. The simulation and reconstruction run fully without it.

## 11. Validation infrastructure

- **Invariant checker**, run after every step and every refinement:
  - Integer totals add up; members partition exactly across cells, materialized households (sampled people live inside them), transit and records.
  - Stocks reconcile against production, consumption, wear and transfers.
  - Facts are never contradicted.
- **Reference oracle:** a plain, slow, fully person-level model that calls the same rule set per household. It is the judge for the coarse model (V§8).
- **Experiment harness:** paired seeds, shock schedules, camera schedules, the paused order test, the merge test, the behaviour and composition gates, the scaling check at two population sizes, and a batching check comparing long-step arrivals with an all-seasonal run (§5.2).
- **Order and camera fuzzing:** random interleavings of pick, refine, coarsen and step on the same world, asserting identical established facts and identical Great Persons.
- **Replay fingerprints:** hash the snapshot at each date. The same seed and command log must give the same hashes for any thread count.

## 12. Feasibility

### 12.1 Assessment by component

| Component | Difficulty | Feasibility | Why |
|---|---|---|---|
| Books, step engine, counter-based randomness | Low | High | Small fixed tables, integer arithmetic, well-known techniques |
| Scheduler with conservative synchronization | Medium | High | Standard in discrete-event simulation; rates over `dt` make splitting a step safe |
| Ledger, slots, compaction | Medium | High | Append-only sequences with derived ids; compaction is a fold over bins |
| Sampling, kin claims, Great Persons | Medium–high | Medium–high | The mechanics are simple; the order-independence argument needs the fuzz tests to confirm it |
| Refinement with constraints | High | Medium | Feasibility can fail in corner cases; Failure keeps the system safe, but how often it fires is unknown |
| Coarse-model accuracy (the behaviour gate) | Research | Uncertain | This is what the experiment answers. Representative households may need more state |
| Daily solver calibration | High | Medium–low | Two models of different grain must agree on rates; the presentational fallback bounds the risk |
| Macro layer (polities, war, policy) | Medium | High for the machinery | Polity-scale books emitting events through the existing queue; the rules themselves are as uncertain as the coarse model's and are gated the same way |
| Player legibility at a fast clock | Design | Uncertain | Not an engineering question; needs play tests |

### 12.2 Build order

1. **Rule set and reference oracle.** Then check the oracle's demography for credibility.
2. **Books, step engine and the invariant checker.** Run on one node, then on four nodes with flows. The scheduler may start in its simple global-barrier form here; the pairwise form (§5.2) is needed only once quiet regions must take long steps.
3. **Ledger, slots, sampling and refinement,** with the paused order test and the merge test.
4. **The experiment.** Behaviour and composition gates against the oracle, the scaling check, and simple Great Persons. **This is the decision point for the whole design.**
5. **World scale.** Regions, resolution selection, parallel stepping, dormant packing, and a first cut of the macro layer (§5.6): taxes and levies, one war shape, one institution.
6. **Player layer.** Map, settlement and person views; the steward's instruments; the follow ledger.
7. **Temporal zoom,** through the daily solver contract.

Steps 1–4 are a small, headless program: on the order of ten thousand lines in any general-purpose language, and weeks of work, not months. They decide whether the rest is worth building.

### 12.3 Main risks

1. The coarse model fails the behaviour gate and needs state that grows with population. That would break the scale requirement.
2. Constrained refinement fails too often in ordinary play.
3. Daily and seasonal resolutions can't be calibrated, leaving the daily view presentational.
4. A fast clock is unreadable to players.

The first two are found cheaply in steps 1–4. The last two are found only once the world exists, so they are pushed behind a working core rather than ahead of it.
