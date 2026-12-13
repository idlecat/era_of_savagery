# V2 overall design

Status: design proposal, engine-independent. [VISION.md](VISION.md) says *what* v2 promises and how the promise is tested. This document says *how a system that keeps that promise is built*: its components, data, algorithms and storage. It assumes nothing about the game engine, the language or the current code base. Where it uses a section number like "V§4", it means a section of VISION.md.

## 1. Design goals and constraints

The design is driven by eight requirements from the vision:

1. **Scale.** The world holds millions of people across thousands of settlements over centuries. The cost of a step must depend on the number of nodes and active links, never on population. Per-person state exists only for **sampled** people: player picks, Great Persons, and the kin their sampling makes into facts.
2. **Determinism.** The same world seed, rule set and command log produce the same authoritative state, regardless of thread count. Across camera schedules and refinement orders, what must agree is set by the comparison contracts (§11): aggregates and Great Persons exactly; facts about named people compatibly.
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
- Ids are **derived, not allocated**, wherever detail is lazy. A **movement** and a **person** have different ids:
  - A slot's movement id is `H(world_seed, "slot", pair_id, seq)`, the same however and whenever it is reached.
  - A person's id is the id of their chain's **root**. That is the first tracked movement of an unnamed migrant, or the id they already had if they were named before leaving (a named departure takes an explicit slot entry carrying it). A chain is resolved back to its root before any person on it is exposed (§6.2), so sampling at the end of a chain first and at its start later yields one person.
  - Ids for things that are created by an event (a Great Person, a household founded at a refinement) derive from the event id and an index.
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
| Composition (inside each cell) | adults × children × elders, each capped | ~10–30 |
| Age (for member counts) | single years, by role | ~80 |
| Origin group (inside each cell) | native, or arrived in a tracked inbound bin | 1 + tracked bins |

For each (type, tier) cell: a household count by composition, integer member counts by single year of age, and integer stock totals per good. Immigrants are a labelled subset of the cell's **members** by origin group (V§4): per group, member counts by cell and age; a group is a sub-table, not a copy. Provenance belongs to **people, not households**:
- A household has no origin group, and a marriage, split or relabelling moves each member with their own label.
- A child born locally is native, whoever the parents are.
- A group's counts change only through person-level events (arrival, death, onward move, return), so it always equals its recorded arrivals minus its recorded exits.
- Which household an immigrant lives in is left to the exchangeability assumption like everyone else's. For the node as a whole: productive capacity (land, tools), institutions (policy values), and the settlement context derived each step (prices, food per head). A settlement's books are about a thousand integers, plus a small table per tracked origin group. Region nodes use five-year age bins. Means are always derived (totals ÷ count) and never stored.

**What the books leave out is declared.** Which members share a household is not stored. When a household-level outcome needs it, the rule set's **exchangeability assumption** assigns members to households: households of one composition in one cell are exchangeable, and the ages of one role are spread over them without replacement (V§3). Ageing is a shift of the age vectors at the year boundary, not a draw.

### 3.4 Ledger

- **Flow records.** For each link pair, people moving between its two ends are numbered by a pair-scoped **sequence number** as they move. A record is a **date bin** over a range of sequence numbers. It holds the composition counts of that range, and the explicit entries for slots already claimed.
  - Bins start seasonal and later merge into years, then decades (§6.5).
  - Sequence numbers never change, so slot ids are stable across merges.
  - Its leavers are positions in the origin's **departure table** for that season and lane: the season's household event table for departures, over all exits at once (every destination bin and the competing exits such as deaths), laid out so a household's leavers to all of them together never exceed its members (§6.2). Merging coarsens a bin's dates but keeps the season tables, up to a retention horizon.
- **Lanes.** A slot is in the causal lane if its migrant left from the causal reserve (§3.6), and in the observational lane otherwise. Each lane has its own claim sets, so picks and Great Persons never contend for a slot (V§4). A bin's leaver counts, household counts and capacities are kept per lane, and each lane's allocation (below) uses only its own: non-reserve leavers over non-reserve households, reserve over reserve.
- **Siblings** carry no key. Two slots are siblings when one origin household's claims took both. A household resolved at the origin takes, season by season backwards, an index in its origin's departure table whose composition fits, and reads that index's leavers to every bin at once (§6.2). A destination-first person's siblings stay unresolved until their origin household is resolved. The cost is per bin, never per migrant, and sibling numbers follow the bins' own leaver counts by construction.
- **Layout.** Each bin has a keyed pseudo-random permutation of its sequence range. It is computed by a small cipher over the range, with its inverse, and never stored. Every count the bin holds is laid out in a fixed canonical block order over the bin's *unclaimed* slots, sorted by the permutation; a slot's descriptor, fate, current cell or onward match is the block its position falls in. Descriptors and fates use two independent permutations, so a slot's fate is independent of its origin household's type and tier within a bin, which is a declared approximation.
  - A claim removes the slot and one unit of its block together, so no other slot's assignment moves, whatever the order or lane of claims. The layout's positional rules — the first living position, and the like — govern **unclaimed** slots only: a claimed slot's fate is its person's facts, driven by the coupled split at its cell (§5.3); when an outcome lands on a named member, the bin's counts move with that slot's explicit entry, and the unclaimed layout shrinks by the anonymous share alone.
  - Fates are laid out in date order with the living last, so a new death takes the first living position and history does not move.
  - Position queries use the block counts and a sorted list of the bin's claimed positions: O(log claims) per lookup, never O(migrants).
- **Fate tables.** Each bin keeps, as counts, what became of its migrants: still in the destination (by cell), dead (by later date bin), moved onward (by onward bin), returned. A bin of onward movers records how many came from each of its origin's origin groups. Fate tables merge with their bins.
- **Migrant stocks** `D(A→B)` are derived: the sum of B's origin groups from A. They change with every arrival, death, onward move, return and tier change, through B's own step, and are read by the migration rule.
- **Goods and obligations**: trade flows, debts, taxes and military commitments. Each is a record with one source, one destination, a due date and a settlement entry. Goods are reserved at the source from creation.

### 3.5 Cause log and fact journal

- The **cause log** is the append-only list of dated events with scope: what happened, where, when, for how long, and to whom (cells, a node, a link, a person). Shocks, policies, wars and Great Person events all go here. It is how a snapshot explains its past (V§5).
- The **fact journal** is the append-only list of **established facts**: a person exists with these attributes, a slot was claimed by this person, a household existed at this date, this person did this. A fact is never edited. A later fact may supersede the *current* value (a person's wealth now), but never the history.
- Reconstructed detail that has acquired identity *is* recorded as facts. Reconstructed detail that hasn't (an unnamed crowd, wording) is never stored, and is regenerated deterministically when shown.

### 3.6 Entity store

- **Sampled people**: id, the household they belong to, current attributes (age, health, skills, wealth share, occupation), relations (as ids), and an index into their facts.
- **Households of sampled people**, in two strengths (V§5):
  - **Attached** (observation): an identity overlay on the cell, holding the household's id, composition, named members and facts. It stays counted in its cell and is governed by the cell's draws through the coupled split (§5.3). Its stocks are its share of the cell's and are not stored.
  - **Detached** (cause): **carved out of its cell** — the cell's household count and its member and stock totals each drop by its amounts — and stepped on its own state. Only causes detach: a Great Person rule, an appointment, a commitment that needs a concrete party.

  Either way the books and the entity store never count anyone twice: attached members are inside the cell's counts, detached ones outside them.
- **Great Person registry**: person id, the event that created them, and their influence inputs (§6.4).
- **The causal reserve** is not an entity store but a label of the books: a seeded share of each cell's households, drawn at world creation and when households form. The label travels with its household through relabelling, splits, marriages (a union across the label always leaves the reserve; the reserve's share is held by a polity-level controller that labels forming households, outside the reserve as well as in it, at the rate that keeps the polity's share, with the count allocated over its settlements as if nobody were named; a named person never enters it, and a settlement's shortfall of anonymous forming households moves, keyed, to settlements with some to spare and is logged as a clamp) and dissolution, so the reserve's counts move only with dated household events, camera-invariant up to logged clamps; a polity-level event names, in its definition, the node whose reserve it draws from. Picks, refinement and crowds never draw from it, and Great Persons draw only from it (§6.1).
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

**Integration and randomness policy** (V§3). Three levels of agreement are kept apart: exact accounting, identical realized outcomes, and statistical agreement.
- **Rates are hazards.** Over `dt`, with total hazard `h`, the chance of any exit is `1 − exp(−h·dt)`, shared among competing outcomes by their hazards.
- **The node's step is the unit of randomness.** At a step's start the node reads its context, fixes the step's hazards and draws the step's counts, keyed by `(node, step start)`.
- **Dates are lazy dyadic splits, not entries.** A step's count for an outcome is split between the step's two halves by a binomial keyed by `(node, step, outcome, interval)`, each half again, down to days. The split probability is the outcome's conditional timing, declared per kind of outcome. For exits from a pool with total hazard `h`, it is `(1 − e^{−h·Δ₁}) / (1 − e^{−h·Δ})`, where `Δ₁` is the first half and `Δ` the interval: exits come early, since the pool depletes. For events that do not deplete their pool, such as births to a stable set of couples, it is proportional to length. Uniform dates for exits looked right in whole-against-split tests, because both views shared them, but at `h·T = ln 4` they put 37.5% of the season's exits in the first half instead of 50% (review 6), which matters when a shock or an arrival mid-step redraws the rest. Only the splits a query needs are computed. The count in any interval is a pure function, costing O(log days), and pending storage is one count per (cell, composition, age, outcome) with a nonzero value: bounded by the books' size, never per event. A named person's date within a day bucket is drawn on their own key. Production, consumption and wear accrue at the step's rates, with dated events on their dates.
- **Splitting re-times; it never re-draws.** A split at a date that is not a world event (a zoom, a scheduler's delivery boundary) only selects which pre-dated changes fall before it. A whole step and its sub-steps give identical outcomes.
- **World events re-open the step.** A shock, a command or a Great Person event dated inside the step re-draws the remainder of the step from that date, keyed by the event id. Arrivals draw their own remaining exposure, leaving the incumbents' draws untouched. Event dates are camera-independent, so the camera never re-opens a step.
- Different **step lengths** (a quiet region's year against seasons) agree only statistically. That is a resolution difference, gated against the all-seasonal run.

### 5.2 Scheduling

- The **calendar** is world dates. Each node has a step length: a season by default, longer for quiet regions, days for a zoomed settlement. **Intervals are half-open**, `[start, end)`. A transfer created by a step that ends at `e` is due at `e` or later, and is applied by the receiver's step whose interval contains its due date. A transfer due exactly at `T` therefore belongs to the step that *starts* at `T`, never to one that ends there.
- A **global event queue** holds dated items: cause-log events, record due dates, scheduled policy changes and Great Person checks.

**Baseline: the global barrier.** All nodes step the same interval `[T, T+Δ)`, where `Δ` is the season, cut short by the next world event anywhere. Each interval runs in three phases:
1. **Compute.** Every node steps in parallel, reading only its own books and the context snapshots published at `T`. Outgoing transfers are buffered, not delivered.
2. **Exchange.** The buffers are gathered and sorted by (due date, record id).
3. **Commit.** Transfers due in the next interval are handed to their receivers; contexts at `T+Δ` are published; commands dated `T+Δ` are applied.

After commit, the date `T+Δ` is **complete**: every transfer due before it exists and is placed. Equal dates and first-ever links need no special case, because nothing is delivered before the exchange phase has seen every sender. This form is the scheduler for the four-settlement experiment and for every world until the extension below has passed its tests.

**Extension, passed step 0's toy tests: pairwise conservative synchronization.** Quiet regions should not be cut into seasons by transfers elsewhere. The extension lets nodes take different step lengths and synchronize only with their **potential senders**. A node's potential senders are:
- every node with a transport link to it, since transfers are created only along transport links, and a longer journey is a chain of legs, held in transit by its record;
- every polity it belongs to.

They are not limited to the nodes that have sent before. The command queue is not among them.

**Commands carry their date.** Every command is recorded in the command log with the world date it takes effect, so a replay reproduces it under either scheduler. Only the dating of an interactive command differs between the two forms:
- **Global barrier:** an interactive command is dated at the next interval boundary and applied in the commit phase. A command scheduled for a known date (a scenario, a game master's timed event) cuts the interval like any world event. Nothing is ever re-opened by a command, which keeps the experiment's rule simple.
- **Pairwise extension:** a node's step has three horizons, kept apart:
  - **Planned:** the step's end is announced as a promise (below).
  - **Computed:** the step has been run, but its context and transfers are held privately.
  - **Committed:** they are published to other nodes.

  A step may be **computed** as far ahead as its inputs allow, but **committed** only up to the **interactive horizon**: the world's displayed date. An interactive command is dated no earlier than that horizon, so it can only fall in a step that is planned or computed, never in a committed one. A command inside a computed step discards that computation and re-runs the step, re-opened at the command's date (§5.1). Nothing it produced had been published, so there is no rollback and nothing dependent to invalidate. A quiet region's year step is not cut into days: it is computed once and simply commits when the displayed date passes its end. Without a player (a headless run, a replay), the horizon is unbounded and commands come from the log with their dates.

**Progress protocol.** A horizon rule alone ("start `[s, f)` once every potential sender has reached `f`") deadlocks: two mutually linked nodes at `s` with zero lookahead each wait for the other. The protocol breaks the cycle with **promises**:
1. A transfer is always due at or after the end of the step that created it (§5.2, above). So as soon as a node **plans** its next step `[s, f)`, before it can start it, it announces the promise "nothing from me is due before `f`".
2. A promise is never shortened. An event inside the step re-opens its draws (§5.1) but not its end.
3. A node may start `[s, f)` when every potential sender's promise is at or past `f`.
4. Then the node with the **smallest announced end** can always start, since every other promise is at least its own end. Ties start together. So some node always progresses.
5. Polities promise their next step end like nodes. Commands need no promise (above).
6. Under the interactive horizon a promise is about **committed** output: it is the end of the step after the node's last committed one. A step computed ahead has created transfers that no receiver may see yet, so computing ahead promises nothing. A receiver therefore waits for its senders' commits, not their computations. Step 0's consequence: a year-stepping region linked to a day-stepping zoomed settlement cannot compute its year until the displayed date reaches the year's end (it needs the zoomed node's committed transfers), and then computes it in one go. The region keeps its year steps; its state shows up to a year late, which is what a quiet region's step already means.

> **glm-5.3 / claude:** a command queue promising the minimum committed date would have capped every node at the slowest one, so one day-stepping zoomed settlement would chop every quiet region's year into days. Hence computing ahead and committing at the interactive horizon in the pairwise form, and boundary dating under the barrier, where nothing waits on promises.

Context reads reach only into the past, and the **version** read is fixed by logical dates, not by which thread commits first: a step starting at `s` reads each neighbour's snapshot at that neighbour's latest *announced* step end at or before `s`. Since promises are never shortened, that date is determined once the neighbour has announced a step ending past `s`. The reader waits for that announcement, then for that exact snapshot to be committed. Reading "whatever is committed" would let thread timing change rates. Context sources that are not senders (a hub whose prices a node reads) are waited for the same way, though their promises never hold a step back. The extension is adopted only after its tests pass. Step 0 ran them on a toy world whose steps are pure functions (`scheduler.py`, `test_scheduler.py`), with thread schedules drawn at random; all pass, and each rejected rule fails its case:
- the equal-date and first-link counterexamples: one history in 200 schedules, equal to the barrier's, both senders' transfers seen in canonical order. Taking the potential senders to be the nodes that have sent before missed the first link in 67 of 200 schedules;
- the mutual-link test with zero lookahead (§11), and a three-node cycle on 30-, 90- and 360-day steps: no deadlock. The plain horizon rule deadlocks at the first step;
- the equal-date context race, separately from transfer delivery: A starts at `T` while B is finishing a step ending at `T`, and A reads B's snapshot at `T` in every schedule. Reading whatever is committed gave a different history in 134 of 200 schedules;
- a day-stepping zoomed settlement beside a quiet year-stepping region, with commands arriving throughout at the displayed date: the region kept its year steps, no command fell in a committed step (143 commands, 40 of them inside the region's year; 43 computed-ahead steps discarded and re-run), and a headless replay of the command log gave the same history;
- replay fingerprints identical to the global barrier's under random thread schedules. This holds **on the barrier's own step plan**: random worlds with zero and positive delays, first links, context-only edges and dated commands give the barrier's history bit for bit. On mixed step lengths the extension gives one history under every schedule, but not the barrier's, since step length is a resolution difference (§5.1) and the barrier cuts every node at every command. The batching check below covers that difference.

What the toy does not cover: real step costs and threads (its schedules are interleavings, not OS threads), polities as senders, and re-planned step ends (its plans are fixed, as rule 2 requires).

- **Cost of the extension: batched arrivals.** A person who leaves early in a quiet region's year-long step arrives no earlier than the step's end, so arrivals from long-step nodes come in batches, up to one step late. This is bounded two ways:
  1. **Resolution selection limits it.** A node whose outflow to an active neighbour exceeds a declared share of that neighbour's inflow is not quiet, and its step is shortened (§6.6).
  2. **It is measured.** The batching check (§11) compares arrival timing and the receiver's outcomes against a run with every node on seasonal steps, within a declared tolerance.

### 5.3 The step of one node

Each node runs the fixed step order from the rule set:
1. Apply dated events and record amendments.
2. Draw exits per (cell, composition, age), as one multinomial (die, leave, stay) against current integer totals, over the cell's **full membership**: attached people included, detached ones not. Detached people use the same rule, drawn individually on their own state.
3. Births to survivors.
4. Household events and relabelling: whole households move between cells, with whole members; exits and births are assigned to households by the exchangeability assumption.
5. Production, consumption, wear.

Ageing is the shift at the year boundary.

**The coupled split.** A cell's drawn counts are then apportioned over its labels in a fixed hierarchy:
1. **Camera-invariant labels first.** The causal reserve and origin groups are allocated as one multivariate hypergeometric draw over their joint atoms (reserve × origin group), keyed by (cell, outcome, date). An overlapping person, such as a named immigrant, is one atom, never two buckets.
2. **Named against anonymous** within each atom, by a hypergeometric draw keyed by (cell, atom, outcome, date).
3. **Which named members.** Each named member of the atom gets a key for this outcome and date, and the lowest keys receive it: uniform without replacement. Id order only breaks ties.

The counts were drawn before anyone was labelled, so **no aggregate depends on who is named**, except through the clamp below, no named member is drawn twice, and a named member's rate is the cell's. Which named member is hit does depend on who else is named, so facts about a person agree across observation schedules only statistically (V§8, comparison contracts).

**Established facts constrain household outcomes.** Household-level outcomes (step 4) are drawn for the whole cell by the exchangeability assumption. They are **not** apportioned like member outcomes: a household spans members of several origin groups (an immigrant parent, a native parent, a child born here), so it has no single atom over member labels. Instead, a household event is resolved in two stages:
1. **Households.** The event is apportioned over the *household* labels only: the reserve label and composition.
2. **Members.** For each selected household, the members the event involves are drawn jointly with their provenance. That is the child who comes of age, the member who leaves in a split, or everyone in a dissolution, drawn from the cell's member counts by role, age and origin group with a keyed hypergeometric draw. The draw is over the **full** counts, named members included, for all the households involved, named or not; the named members the facts involve are then taken out, and if the anonymous remainder needs more of a label than the anonymous members hold, that is a clamp. The draw is made even when every household involved is named. Household counts and member-origin counts are then both updated, so neither is duplicated nor dropped.

Within stage 1, outcomes are allocated as follows:
- first, the outcomes the facts force on observed households (a household whose last children come of age; one that cannot lose a child it doesn't have);
- then the rest among **all** of the atom's remaining households, observed and anonymous alike, constrained by the observed households' known compositions. Observation pins which households can take which outcome; it never shields a household from the stochastic ones.

If the forced outcomes exceed the drawn count, or leave too few households to take it, the count moves to the nearest feasible value. This **clamp** is the only way observation touches an aggregate. It is minimal: contradicted cells are set to what the facts allow, the surplus anonymous households are taken out of other cells, and households are shifted one outcome at a time until the person-level count drawn in stage 0 holds, each step keyed; a member-label clamp likewise clips and refills the fewest labels. In step 0's combined settlement, clamps came about once per thirty named household-seasons, mostly member-label clamps, with a mean correction under two households. Each clamp is logged with its cause and size, and the observation-effect gate (V§8: clamp rate, correction size, downstream divergence and Great Person differences, against unobserved paired runs) judges them (§11).

Rules are evaluated **once per (cell, composition), on the representative household** (mean stocks of the cell, the composition's members), against the node's context.
- Where a rule's threshold falls inside a cell's spread, the cell is split by a finer tier (targeted splitting, V§9 Q7). This is configured per rule set and checked offline against the reference (§11). Nonlinear rules away from thresholds and the exchangeability assumption are separate error sources, measured separately.
- Rules that couple households (markets, matching) are evaluated at the **context**: the node computes aggregate supply and demand and sets prices, and every household rule reads the price.

### 5.4 Between nodes

**Departures.** The step produces departures as counts per cell, origin group and destination. The destination is chosen by a migration rule that reads both ends' contexts, the link cost and the migrant stock `D(A→B)`. Each departure is appended to the pair's sequence. Its composition goes into the current season's bin, with its provenance (which of A's origin groups the people came from). The people are carved out of the origin's books in the same step, and their origin group's fate table (if any) records the onward move.

**Arrivals** join the destination as a new origin group for their bin, and are stepped from their arrival date. Causal-lane arrivals keep the reserve label at the destination, so the reserve is closed under migration and stays camera-invariant.

**Transfers** are applied inside the receiving node's step at their due dates, in canonical order (due date, then record id). The scheduler guarantees that every transfer due in a step is known before the step starts (§5.2). The result is therefore the same for any thread schedule.

### 5.5 Parallelism

Within a step, a node is independent: it reads only its own books, its neighbours' published context snapshots (§5.2), and `R`. Steps run in parallel over nodes; transfers are applied at their due dates, in canonical order. The cost per interval is O(nodes × cells × compositions × rules) plus O(transfers) plus O(origin groups) plus O(active sampled entities). None of these terms involves population.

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

- **Pick (observation).** The player selects someone by a filter (a settlement, a household type, "an apprentice"). The pick draws one member of the node outside the causal reserve, from cells (attached members included), detached entities and people in transit, with `R(purpose = "pick", node, pick_id)`. The pick id is assigned from the command log, so the same command log returns the same person. A pick can also name someone already on screen: a view's background people are drawn deterministically with the view's own keys, so "the person on this screen" has a stable id, and picking them names exactly that person. Either way the person and their household are **attached**: identity and facts are added, and nothing leaves the cell.
- **Great Person (cause).** An event rule fires: a breakthrough, a war, a revolt, a founding. Its definition names the agent it needs (age range, skills, tier).
  - The candidates are the node's **causal reserve** (§3.6): reserved households in its cells, and causal-lane people in transit. No pick, refinement or crowd ever names a member of the reserve, so the pool is camera-invariant, not merely its size.
  - The **attributes** are drawn from the reserve's counts. If it has no eligible member, the event definition's fallback applies (the nearest eligible age in the reserve, or no Great Person, logged); its inputs are camera-invariant, so its answer is the same in every schedule.
  - The **identity** is `H(event_id, "great")`; one drawn in transit claims a causal-lane slot and resolves to its chain's root (§3.1).
  - **Kin** are claimed through the causal lane (§3.4).
  - The person and their household are **detached** (§3.6).
  - Great Persons are budgeted per node and era, and only events above a significance threshold create them.
  - Their attributes then become rule inputs (§6.4).

  The price is that a picked person never becomes great by the world's own hand (the steward's instruments can still make them so, as a cause), and that reserve members are not shown as individuals until drawn.

Population is not changed by either.

### 6.2 Drawing a sampled person's world

When someone is sampled, their immediate world is drawn at once:
- **Household.** Drawn from their cell: a composition from the cell's histogram, the other members' ages from the cell's age vectors by the exchangeability assumption (still as counts unless they are sampled too), and for a detached household, its stock share.
- **Kin abroad.** A household resolved at an origin reads how many of its members left, and where to, from the origin's **departure table** for each season (§3.4), never from a draw of its own. The table is the departure part of the season's household event table (§5.3): how many households of each composition lost how many members to departures. It keeps **only the households that lost someone**, and covers every destination bin of that season together. Deaths and the households that lost nobody are not stored (below).
  - Household indices are laid out over the (composition, members lost) blocks by a keyed permutation. The leaver positions are the households' losses back to back in that order, and the destination bins are laid out over the positions by a second keyed permutation. So a household's leavers to all destinations together are exactly what the event table gave it, never more than its eligible members, and every bin's count is exact.
  - "Where did household `h`'s leavers go" and "which household did slot `s` leave" are each a block lookup and a permutation step: O(blocks), never O(migrants).
  - **Across seasons** a household is resolved backwards from what is known of it now. Departures are not the only change to a household, so in each season, newest first:
    1. Its births in the season are read from its members' ages, which are facts.
    2. Its own deaths in the season are drawn, keyed, by the exchangeability assumption, and become facts.
    3. That gives its size after the season's departures. It then takes either an unclaimed lossy index whose composition after departures is that size, or "lost nobody".
    4. The odds between the two are the unclaimed lossy candidates against the node's *current* count of households of that size, less the households already resolved as "lost nobody" there (an urn).
    
    So at every season the household holds exactly the members it had then: those born before, and those who later left or died. It can never have lost more than it had. The "lost nobody" weight is a declared approximation that costs no storage. In step 0, five resolved households per world had kin abroad 55% of the time against 58% for the same households in truth, with 6% fewer leavers. With every household resolved, it was 54% against 58% and 11% fewer; without the urn, 42% and 34% fewer. Review 6's first rule, "composition after departures = what is known later", counted members born later as present earlier.
  - An earlier rule allocated each bin's leavers on its own and chose a household's index in each bin independently. Each bin was exact, but one household could be given three leavers out of two members across two simultaneous bins, or more than it ever had across seasons (review 6; step 0 shows both).
  - A destination-first claim on slot `s` names index `h(s)` in its season's table, and resolves that origin household's **whole chain at once**: back to the first kept season, and forward through the later seasons (an unclaimed index whose composition before departures is the size it was left with) to an unclaimed current household of the size it ends with. Resolving only backwards from `h(s)`, as first written, left the later seasons unclaimed, so each size's unclaimed indices stopped matching from one season to the next and households resolved later found none: in step 0, with a third of slots claimed from the destination, about half the households could not be resolved, against none with whole chains. It is the same lesson as chain identity (below): a claim takes its chain in both directions. Without births and deaths, whole chains always find an index, since each keeps every season's counts balanced; with them, the "lost nobody" approximation below makes this a counted shortfall rather than a guarantee. If no unclaimed index fits, the household has no record in that season; this is counted, like an exhausted lane.

  The tables are fixed facts of each season's history, not claim-dependent layouts, so a claim never conditions on another.

  **Merging keeps the tables.** A merged bin coarsens how its dates are presented, but keeps each season's departure table. The tables are what link a household's seasons: two seasons' capacities cannot be added without knowing whether they describe the same households, and the books do not know that (review 6). Beyond a declared **retention horizon**, a season's unclaimed links are dropped: a household resolved afterwards has no record of kin who left before the horizon. That loss is declared and counted. While a season's table is kept, a slot claimed after a merge is dated inside **its own season**, the one its table says its household lost it in. Dating it anywhere in the merged bin contradicted that season for about three quarters of slots in step 0; only once the table is dropped is the date drawn inside the bin. Step 0 also checked that every slot keeps its household across the merge, and that with claims made before and after it, from both ends, every household resolves, every leaver is claimed exactly once and no household loses more than it had (`test_merge.py`). Adding the seasons' tables into one instead left three quarters of the year's leavers with no household.

  **What the tables cost** (step 0, `table_memory.py`: a 5-million-person world of 5,000 nodes, four seasons a year, 0.5% per member per season leaving and as many dying):

  | Kept per season | 10 years | 60 years |
  |---|---|---|
  | Full tables (every household, deaths included) | 257 MB | 1.5 GB |
  | Households that lost someone, deaths included | 27 MB | 163 MB |
  | Households that lost someone to departures only (the rule above) | 16 MB | 95 MB |

  The households that lost nobody are 80–95% of a full table, which is why they are not stored. A table's entries grow with a node's departing households until its compositions fill. So a small node pays about one entry per departing household, and a 25,000-household node about 150. The proposed horizon is one generation, **25 years: about 40 MB** for this world. That is the departure-table payload alone, not a total world-memory estimate; the complete budget in §13 includes the larger flow/fate stores, journals and runtime overhead.
- **The relative's fate** is read off the layout, never drawn from a shrinking pool:
  - *Still at the destination:* the relative is named (attached) in the laid-out cell of the destination's origin group.
  - *Died:* a dated death becomes a fact, and the books are untouched.
  - *Moved on:* the slot is matched by position to the onward bin's slot in the block with that provenance, and resolution continues there.
  - *Returned:* the slot is matched to a slot of the return bin.

  The walk is one bin at a time in date order, so its cost is the chain's length times a log of the claims per bin.
- **Identity.** Before anyone on a chain is exposed, the chain is walked back to its root and forward to the person's current slot, and every slot on it is claimed together. The person's id is the root's (§3.1). Links match by position among unclaimed slots, so a claim on one end of a link must take the other end too; claiming only backwards breaks every later link on that pair (step 0).
- **Siblings across years** are the slots one origin household claimed. For a person sampled at the destination first, asking for their siblings resolves their origin household as an origin-side claim (placed first as a constraint, then attached), which reads its leavers from the allocations of the origin's other bins.

Both sides look up with the same procedure and each reads only its own claims in its own lane, so the pairing doesn't depend on which side was sampled first (V§4).

### 6.3 Refinement and coarsening

**Refine** a node or a part of one (a district, the applicants for an office). Refinement for display attaches; it never detaches.
1. Collect the constraints: claimed slots that name this node as an origin or a destination, sampled people and their households, Great Persons, and open obligations.
2. Place the constraints first, in id order.
3. Allocate the free remainder canonically. For each cell, draw the needed households by `R(purpose = "refine", node, cell, index)`: a composition from the histogram, and members by the exchangeability assumption from the age vectors.
4. Check feasibility. Totals must match, signatures must hold, and every constraint must be satisfied.
5. Commit. Named households that acquire identity become facts (attached). Households shown only as background stay regenerable and are not stored.

**Failure.** If no feasible allocation exists, nothing is committed. A report names the violated constraint, and the coarse state stays authoritative.

**Coarsen.** Drop the regenerable background. Attached entities keep their identities and facts and stay in their cells; detached entities, facts and obligations are kept. Stop rendering-only detail.

### 6.4 Sampled people over time

**Attached** people advance as a share of their cell's draws, assigned by the coupled split (§5.3); their ages advance with the shift. **Detached** people advance at their node's step boundary by the same household rules, on their own state, drawn individually and keyed by their own id. Nobody is counted twice: the node's members partition exactly across cells (attached included), detached households, transit and records (§11), and every change to a named person is a dated fact.

A **Great Person's influence** is a named input of specific rules: a leader's skill multiplies a battle's strength, an inventor's skill sets the chance of a breakthrough. The influence lasts while they live and is logged as a cause. This is the only way an individual changes aggregates, and it works identically whether or not anyone is watching.

### 6.5 Ledger compaction

On the world calendar, bins older than the retention window merge: seasons into a year, years into a decade.
- Counts add up. Claimed slots stay as explicit entries.
- Sequence numbers, and so slot ids, are unchanged.
- A claim after a merge draws its exact date inside its own season while that season's departure table is kept (§6.2), and inside the bin once it is dropped.

Fate tables and origin groups merge with their bins. An origin group below a size floor folds into one pooled group per pair, whose members are then exchangeable across arrival bins: a declared approximation. Beyond the retention window, a pair's groups fold into its pooled group whatever their size, so a hub's tracked groups stay at the window's width, never at its history's length.

**Pooling coarsens dates, never links.** When groups pool, their bins' fate tables pool with them into one **pooled fate table** per pair. It holds the pooled migrants' fates, including onward moves by onward bin, laid out over the union of the pooled bins' unclaimed slots by one permutation. An onward bin from a pooled group records that group as its provenance.

**Pooling keeps chronology too.** The pooled table keeps each pooled bin's arrival date range as an **arrival block**. Its fates (deaths, onward moves, returns) are matched in date order, each to the lowest-permutation unclaimed arrival whose block began no later than the fate's date.
- **It never fails.** Every recorded fate came from someone who had arrived, and eligibility sets are nested by date, so a greedy match in date order always finds one.
- **Claims cannot disturb it.** A claim removes a slot together with the fate the greedy match gave it, which leaves every other match unchanged.
- **Merged bins get the same guarantee.** Within a merged bin, a claimed slot's exact arrival date is drawn inside its range and before its fate's date.

So a person can never move on, die or return before arriving, even through a pool. The match is computed over counts per (arrival block, fate block), so its cost is in blocks, not migrants. A chain walk through a pooled group still matches by position, from the onward slot to a slot of the pooled A→B bins, and continues to the root. It never stops at the pool. Provenance never folds into the native population, and the cost is one table per inbound pair. Migrant stocks are sums over origin groups, which merging does not change, so compaction never changes behaviour. Memory per pair grows with the number of bins and tracked origin groups, not with the number of migrants.

### 6.6 Choosing resolution

Resolution follows **simulation importance and error, never the camera alone**:
- A region splits into settlement nodes when its internal spread is large: unequal shocks, a war front, a famine in part of it.
- A region also splits when an event or a sampled entity needs a specific settlement.
- Settlements merge back into a region when they are quiet and similar. A node is **quiet** only while its outflow to every active neighbour stays below a declared share of that neighbour's inflow; past it, the node's step is shortened so its arrivals are not batched (§5.2). Splitting is a refinement and merging is a coarsening (§6.3): claimed slots, sampled entities, facts and obligations are kept and re-scoped; only the regenerable remainder folds back into the region's books.

The camera can request detail for display. That refinement is incremental (§4) and changes no rule input. Splitting and merging are dated, camera-independent operations, so the world is the same whatever was watched.

## 7. Persistence

- **Snapshot + journal.** A save is the latest snapshot plus the command log and the fact journal since then.
  - A snapshot holds the books (column-wise), the ledger, the entity store, the scheduler queue, the rule-set version and the seed, with watermarks into the durable cause and fact journals. Facts are retained once in those journals, with only a recent window cached in memory.
  - Replaying the command log from a snapshot must reproduce the next snapshot exactly. This is also the regression test for determinism.
- **What is never stored:** unnamed reconstructed detail. It is regenerated from `R`.
- **Dormant compression.** Dormant sampled people are kept as packed records plus a compressed fact list. Ids, facts and anything referenced are never dropped.
- **Versioning.** Rule sets are versioned. An old save runs under its own version, or is migrated by an explicit, logged migration.
- **Initial worlds** are data: a scenario file (the experiment's fixed four-settlement world) or a seeded generator. A save records which and the seed; nothing else in the design depends on the difference.
- **Size.** It grows with nodes × cells × ages, links × retained bins and fate edges, tracked origin groups, and sampled people × their facts. Sparse departure tables also grow with departures until their composition blocks fill (§6.2). Historical facts grow with elapsed time even when current population is constant. §13 replaces the earlier rough estimates with a reproducible CPU/RAM/disk budget; packed state, resident memory and a complete save are different quantities.

### 7.1 Proposed storage decision

**Use SQLite as the transactional save container and index, with versioned packed chunks for simulation state.** This is a recommendation for the first persistent prototype, not a claim that its performance has been measured. It works with any core runtime in [ENGINE_OPTIONS.md](ENGINE_OPTIONS.md). JSON remains the authoring and external command format; it is not the representation of millions of saved counts.

| Stored material | Representation and access |
|---|---|
| Manifest and versions | SQLite rows: schema version, world/branch id, seed, rule-package content hash, RNG/math/codec versions, calendar, current committed snapshot generation and journal watermark |
| Books, entities, departure tables, bins and fate blocks | Immutable chunks, initially 64 KiB–1 MiB uncompressed; explicit little-endian fixed-width columns, sparse arrays with offsets where occupancy is low. No native object dumps, pointers or platform-sized integers |
| Commands, causes and facts | Append-only rows with sequence, logical date, kind, subject and scope; payload in a restricted deterministic CBOR encoding (integer map keys, sorted encoding, no authoritative floats). IDs use fixed 8-byte blobs, preserving unsigned 64-bit values |
| History indexes | B-trees on `(subject, date, sequence)` and `(scope, date, sequence)` where needed; sequence is the tie-break. Index references to history rather than duplicating full biographies in entity records |
| Large payloads | Independently Zstandard-compressed chunks with an uncompressed-length limit and SHA-256 checksum of the canonical uncompressed bytes. Small journal payloads may remain uncompressed. Codec/version is recorded; compression never participates in simulation hashes |

The save contains the exact rule package, scenario inputs and name data needed for replay, or an embedded immutable content-addressed copy; a version label alone cannot recover a package that has disappeared. Asset caches, textures, audio and generated narration are separate, regenerable stores. Cross-platform fingerprints hash canonical uncompressed state, never SQLite page order, row iteration order or compressed output. Read operations always have explicit ordering. JSON-facing IDs are strings, since many clients cannot represent 64-bit integers exactly.

**One writer owns persistence.** The simulation publishes a committed, immutable state view to a bounded background writer queue. Queries and history paging use readers; the tick never waits on a per-person SQL query. SQLite WAL mode with `synchronous=FULL` provides the proposed durability boundary. Batch command commits for at most 250 ms of wall time; a command is called *durable* only after its transaction commits. Simulation effects and the UI may appear sooner, but the UI must not label them saved. An explicit Save waits for the durable watermark. In headless benchmarks durability is a separately declared setting, not silently disabled in reported save timings.

Checkpoint a coherent logical state, including pending seasonal draws, scheduler horizons and queue contents—not arbitrary mixtures of worker progress. Write chunks for a new snapshot generation in bounded transactions, then atomically publish its manifest and watermark. A crash before publication leaves the previous generation usable; orphan chunks can be collected later. Keep the previous committed generation until the new one has been verified. A reader can see one generation, never half of each. Start with full checkpoints every five wall-clock minutes or 64 MiB of command-tail growth, whichever comes first; tune against measured replay latency. Replay deterministic commands after the watermark to rebuild derived facts, checking their hashes rather than applying both replayed and recorded effects twice.

Do not make a fresh full snapshot on every short autosave interval (§13.4). Start with streaming checkpoints, a 32 MiB buffer budget and backpressure; skip redundant pending checkpoints rather than accumulate whole-world copies. Dirty-chunk reuse is a later optimization with the same manifest contract. Long-lived readers must release old transactions so WAL checkpointing can finish. Saving a portable copy uses SQLite's backup API or a completed checkpoint/close, never a live copy of just the database file while its WAL is outstanding.

**Retention is semantic, not a database cleanup policy.** Expire only unresolved departure links allowed by §6.2, and merge only the bins allowed by §6.5. Established identities, facts and referenced links remain, including after death; move them to cold indexed history rather than delete them. SQL `VACUUM`, WAL checkpointing and semantic history compaction are three different operations. Major schema/rule migrations create a new validated save generation or copy and keep the source until successful. The load boundary rejects unsupported versions, invalid references and oversized decompression requests before activating the world.

### 7.2 Storage alternatives and decision gate

SQLite is recommended because transactions, recovery, portable backup and indexed history queries are already provided. Custom binary files plus an append log can improve sequential throughput, but would make this project own transaction publication, recovery, indexing and migration. Parquet/Arrow are useful exports for metrics and analysis; they do not provide the mutable save's transaction protocol. A server database is unnecessary for a local single-player world. A directory of one JSON file per entity adds parsing, object and filesystem overhead without solving consistency.

Before adopting the container, benchmark the baseline and stress profiles in §13: checkpoint while ticking, kill the process during every publication phase, replay after recovery, page a person's history, and migrate a copy. If database overhead dominates, first change chunk sizes, indexes and batching; replace the container only with measured evidence. Native SQLite and Zstandard libraries, their versions, licenses, packaging and platform CI support are deployment decisions even when the core language has been chosen.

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

Zooming is an observation, so the daily view is a **constrained realization** of the season (V§3), not a second model with dynamics of its own:
- **Input:** a refined settlement (named households, stocks, context), an interval [d₁, d₂], the season's pre-drawn, pre-dated changes that fall inside it (exits, births, household events), the season's production, consumption and wear for the interval, and the dated world events inside it.
- **Output:** days that realize exactly those changes on their dates and spend exactly those totals, plus whatever the books do not carry: who walks where, which member runs which errand, conversations.
- **Obligations:**
  - It changes no count, date or stock the season drew; the books are the same whether or not the interval was shown.
  - Facts it creates (a named person seen doing something) go to the journal, and never contradict a drawn change.
  - It uses `R` keyed by its own purposes.
  - A player's act at daily cadence is a command: a world event that re-opens the season from its date (§5.1).

A free-running daily solver, calibrated to the seasonal rates, would make zooming a causal act and is not part of the design.

## 10. Narration

An optional narrator, such as an LLM, reads queries and the fact journal and produces text. It **never writes facts**. It can propose events or dilemmas only as commands, through the same validation as anyone. Text is marked as narration. The simulation and reconstruction run fully without it.

## 11. Validation infrastructure

- **Invariant checker**, run after every step and every refinement:
  - Integer totals add up; members partition exactly across cells (attached people inside them), detached households, transit and records; named members never outnumber their cell's counts; origin groups and fate tables balance against their bins; no named household contradicts its established composition; every clamp is logged.
  - Stocks reconcile against production, consumption, wear and transfers.
  - Facts are never contradicted.
- **Reference oracle:** a plain, slow, fully person-level model that calls the same rule set per household. It is the judge for the coarse model (V§8).
- **Experiment harness:** paired seeds, shock schedules, camera schedules, the paused order test, the merge test (including siblings resolved across a merge), the behaviour and composition gates, the scaling check (below), and a batching check comparing long-step arrivals with an all-seasonal run (§5.2).
- **Comparison contracts.** Every comparison names its contract (V§8):
  - Thread schedule only: identical authoritative state.
  - Paused endpoint order, same-side order fixed: identical established facts.
  - Observation schedule: identical aggregates and Great Persons until a clamp fires (a machinery check: with a tenth of households named the first clamp comes within about two seasons), then agreement in distribution within the observation-effect gate; laid-out fates, descriptors and matches of unclaimed slots identical; unnamed members' realized fates agree in distribution only — the named/anonymous split of each draw is the declared divergence, measured; facts about people named in both schedules compatible; each journal consistent with the books.
  - Sampling across a compaction: prior facts preserved, later claims feasible and consistent.
  - Simulation resolution: exact accounting, behaviour within declared tolerances.
- **Order and camera fuzzing:** random interleavings of pick, refine, coarsen and step on the same world, each checked under the contract that applies to it.
- **Counterexample tests,** written before the machinery they test (V§8), each built to fail if its mechanism is wrong:
  - sampling coupling; uniform named outcomes, including named immigrants; the unnamed divergence: two schedules, one naming a member of a shared atom, with identical aggregates (no clamps), equal per-head unnamed rates, and individual unnamed fates possibly different through the named/anonymous split — measured, and checked to be exchangeable;
  - concrete against mean;
  - Great Person identity under picks, with every eligible non-reserve member named and with an empty reserve;
  - the unobserved A→B→C chain with deaths, and identity along it sampled from either end, with a return and a person named before leaving;
  - a scarce fate claimed observational-first against causal-first;
  - household transitions (2+2 against 1+3 children), unobserved and **observed before ageing**, counting clamps;
  - whole against split seasons;
  - equal-date and first-link delivery, and the two-node zero-lookahead test for the pairwise extension (step 0's toy: passed, §5.2).
- **The new joint-consistency cases** (V§8): all of a bin's eligible households resolved, with claims summing exactly to its leavers and no household over capacity, before and after a merge; every household resolved across two simultaneous destination bins and a competing exit, and backwards across seasons, never losing more members than it had; a pooled chain with arrivals on both sides of an onward departure date; mixed-origin households through coming of age, splits and dissolution; the reserve through a cross marriage with a named partner; provenance through immigrant–native and mixed-group marriages and a locally born child; kin multiplicity, including after a merge and with lane-correct denominators; identity through a pooled intermediate group from both ends; dense observation for the observation-effect gate.
- **Scaling check** at two population sizes measures, besides coarse-step time and book size, the **worst-case** claim latency (a rare descriptor at the end of a large flow, a long chain) and pending-event storage. Both must stay flat as population grows.
- **Replay fingerprints:** hash the snapshot at each date. The same seed and command log must give the same hashes for any thread count.

## 12. Feasibility

### 12.1 Assessment by component

| Component | Difficulty | Feasibility | Why |
|---|---|---|---|
| Books, step engine, counter-based randomness | Low | High | Small fixed tables, integer arithmetic, well-known techniques |
| Season-keyed draws with lazy dyadic dates (split = re-time) | Medium | High | Counts split on demand by keyed binomials; storage per outcome, never per event; splits follow each outcome's conditional timing (exits early, by the hazard); whole-against-split and partial-season survival tests confirm both |
| Coupled split (observation-neutral aggregates) | Medium | High | Draw counts first, apportion after through one label hierarchy, named members chosen by keyed rank; aggregates are naming-invariant, and unnamed fates are invariant under claims but only distributionally invariant under naming (the named/anonymous split) — checked by the coupling, uniformity and unnamed-divergence tests |
| Facts as constraints, with clamps | Medium | Medium | Simple to run; clamps are frequent (mostly member labels) and decorrelate trajectories, but the step-0 gate found no bias at ordinary or dense observation, 1,600 seeds; the real gate needs that many seeds too |
| Causal reserve | Low–medium | High | One more label; cross unions leave it and a polity-level controller recruiting anonymous forming households holds its share, which step 0 showed it cannot do from its own households; dense naming of one settlement still thins that settlement's own reserve slightly (Great Person composition shifts of 1–2 points, inside the gate); its members are not shown until drawn |
| Scheduler, global barrier | Low–medium | High | Compute, exchange, commit; a date is complete after the exchange |
| Scheduler, pairwise extension | High | Medium | Potential senders plus planned-end promises about committed output; step 0's toy passed every scheduler counterexample under random interleavings, and the rejected rules fail them; still untested on real threads, real step costs and polities |
| Ledger, slots, lanes, compaction | Medium | High | Append-only sequences with derived ids; compaction is a fold over bins |
| Origin groups, fate tables, bin layouts, departure tables, root identities | Medium–high | Medium | Person-level provenance, per-season departure tables over all exits (households resolved backwards by composition) and date-ordered pooled matching keep counts exact and chains linked in order; all lazy, per bin and block; departure tables keep only households that lost someone (~40 MB for 5 million people over a 25-year horizon, the largest store), and resolving backwards weighs "lost nobody" by today's histogram (leavers ~6% short in step 0); whether pooled dates lose too much is open |
| Sampling, kin claims, Great Persons | Medium–high | Medium–high | The mechanics are simple; the counterexample and fuzz tests decide |
| Refinement with constraints | High | Medium | Feasibility can fail in corner cases; Failure keeps the system safe, but how often it fires is unknown |
| Coarse-model accuracy (the behaviour gate) | Research | Uncertain | This is what the experiment answers. Exchangeability may lose too much, and representative households may need more state |
| Constrained daily view | Medium | Medium | No calibration needed; the open question is whether it is rich enough to be worth showing |
| Macro layer (polities, war, policy) | Medium | High for the machinery | Polity-scale books emitting events through the existing queue; the rules themselves are as uncertain as the coarse model's and are gated the same way |
| Player legibility at a fast clock | Design | Uncertain | Not an engineering question; needs play tests |

### 12.2 Build order

0. **Counterexample tests** (§11, V§8), each on a few hand-built cells and bins with the smallest machinery that can run it. First the joint-consistency cases, where totals, identities, household membership, provenance and causal claims must describe one realization: Great Person exhaustion, the reserve through a cross marriage, uniform named outcomes, observed households before ageing, provenance through marriage and local births, mixed-origin household transitions, kin allocation with every eligible household resolved, scarce fates across lanes, and identity and chronology along a chain, including through a pooled group. Then dense observation against the observation-effect gate. Then the rest: sampling coupling, concrete against mean, the unobserved chain with deaths, whole against split seasons, equal-date delivery, and worst-case cost. Their results decide what the books carry. Any of them failing sends the design back here, not forward. The harness is [experiments/v2_step0](../../experiments/v2_step0/README.md). It covers the joint-consistency cases, chain identity through pools and returns, and the observation-effect gate on a combined ten-year settlement, and lists what it changed in this design: second-stage draws over full counts, minimal clamps, chain claims in both directions, and a reserve that recruits outside itself. It also ran the scheduler cases for the pairwise extension (§5.2), which pass on a toy world; they showed that a promise must be about committed output. Kin allocation after a merge and Great Person exhaustion were run last: a destination claim must take its household's chain forward as well as back, and a claim after a merge is dated in its own season. Still open from this list: worst-case cost at scale.
1. **Rule set and reference oracle.** Then check the oracle's demography for credibility. Before it, decide what the core runs in ([ENGINE_OPTIONS.md](ENGINE_OPTIONS.md): measured, GDScript is about 37× slower than one Rust thread at the step's hot loop, fine for the experiment world and two orders of magnitude short at world scale; floating point must be made identical across platforms whatever the choice).
2. **Books, step engine and the invariant checker.** Run on one node, then on four nodes with flows, under the global barrier (§5.2).
3. **Ledger, slots, origin groups, sampling and refinement,** with the paused order test and the merge test.
4. **The experiment.** Behaviour and composition gates against the oracle, the scaling check, and simple Great Persons. **This is the decision point for the whole design.**
5. **World scale.** Regions, resolution selection, parallel stepping, dormant packing, and a first cut of the macro layer (§5.6): taxes and levies, one war shape, one institution. The pairwise scheduler only after its tests pass again on the real engine (step 0 ran them on a toy).
6. **Player layer.** Map, settlement and person views; the steward's instruments; the follow ledger.
7. **Temporal zoom,** as the constrained daily view.

Step 0 is days of work. Steps 1–4 are a small, headless program, on the order of ten thousand lines in any general-purpose language. How long they take depends on what step 0 finds: if the books, the coupled split and the fate tables survive their counterexamples as designed, it is weeks. If the books must carry more, the estimate is redone then. Step 0 is also what turns this estimate from a guess into a measurement. Steps 1–4 decide whether the rest is worth building.

### 12.3 Main risks

1. The coarse model fails the behaviour gate and needs state that grows with population. That would break the scale requirement.
2. The counterexamples show the books need more than composition histograms, age vectors and exchangeability, such as household-level correlations that no bounded table carries.
3. Constrained refinement, or the fate-table walk, fails too often in ordinary play.
4. The constrained daily view is too thin to be worth showing.
5. A fast clock is unreadable to players.

The first three are found cheaply in steps 0–4. The last two are found only once the world exists, so they are pushed behind a working core rather than ahead of it.

## 13. Resource budgets and architecture decisions

These are **planning calculations, not measured whole-game performance**. The executable worksheet is [resource_budget.py](../../experiments/v2_step0/resource_budget.py): `python3 experiments/v2_step0/resource_budget.py` (or `--json`). It uses decimal MB/GB; explicitly named MiB/GiB are binary. The draw-kernel measurements in [ENGINE_OPTIONS.md](ENGINE_OPTIONS.md) and departure-table estimates in §6.2 are evidence for particular components, not validation of the totals below.

### 13.1 Workloads and targets

Size by represented state and retained history, not implied population alone. Two worlds with five million people can have very different costs if one has many more settlements, migration links, observations or historical obligations.

| Input | Baseline world | Stress world |
|---|---:|---:|
| Implied population, contextual only | 5 million | 20 million |
| Tracked spatial nodes `N` | 5,000 | 10,000 |
| Historical directed pairs `L` | 20,000 | 40,000 |
| Mean retained nonempty flow bins per pair `B` | 64 | 128 |
| Mean active origin groups per node `G` | 16 | 32 |
| Retained people `P`, including named kin | 50,000 | 200,000 |
| Retained households | `P/2` | `P/2` |
| World history | 300 years | 300 years |
| Departure-table payload for 25-year horizon | 40 MB | 160 MB |
| Seasons/year; pairs emitting this season | 4; 25% | 4; 25% |

The departure payloads are budget inputs: the baseline follows §6.2's toy workload; the stress value is a fourfold allowance, not a new measurement. Named kin must be included in `P`, not counted as free additions to a pick. `B` is measured occupancy after compaction, not a guarantee of constant history size: keeping 25 years seasonal, another 75 yearly and 200 decadal can retain up to `100 + 75 + 20 = 195` nonempty bins per continuously active pair. Fate edges and arrival blocks can grow faster than bins; the calculation explicitly assumes two edges per bin and must be rerun for a high-connectivity hub.

Proposed initial targets on an **8-core, 16 GiB desktop with an SSD**: the baseline advances at least one season per wall second, core resident memory stays below 2 GiB, and background save work never blocks the UI thread. A 60 Hz UI has a 16.7 ms frame budget; give core-to-UI publication at most 2 ms of that, independently of the duration of a seasonal update. A four-seasons-per-second fast clock is a stretch goal. For stress tests allow 4 GiB core RAM and a slower clock; reserve the rest for the renderer, assets, OS and checkpoint spikes. These targets need product approval through play tests, but make engineering comparisons concrete now. GPU/VRAM, art, audio and the visible daily scene are outside these core numbers and need their own scene benchmarks.

### 13.2 CPU: operations, throughput and sensitivity

Let `A = 240` active composition cells per node, `R = 12` rule evaluations per active cell and `D = 1,000` random draws per node per season. These are assumed mean occupancies. Do not multiply by every age and origin label blindly; additional nonempty subdivisions must be counted and included in the measured workload.

Baseline work per season:

- Rule evaluations: `N × A × R = 5,000 × 240 × 12 = 14.4 million`.
- Random draws: `N × D = 5 million`. The engine note measured about **55 ns/draw** for one particular small-binomial native kernel; large-population binomial/hypergeometric sampling and reconstruction may cost much more.
- Entity transitions: `P = 50,000`; emitting pairs: `0.25L = 5,000`; origin-group updates: `NG = 80,000`.

Use this explicit model, with timings in seconds:

`Tseason = (NAR × trule + ND × tdraw + P × tperson + 0.25L × tflow + NG × tgroup) / E + Tserial`

For the worksheet, `trule = 100 ns` **excluding random draws**, `tdraw = 55 ns`, `tperson = 2 µs`, `tflow = 2 µs`, `tgroup = 0.2 µs`, effective parallelism `E = 4` on eight hardware cores, and `Tserial = 25 ms`. Everything except the cited kernel timing is an assumption to benchmark; flow costs presume batched records, not individual migrants. `E` includes load imbalance and memory contention, not just thread count. Reconstruction, rendering and checkpoint encoding need additional capacity or scheduling outside this steady-state allowance.

| Result | Baseline | Stress |
|---|---:|---:|
| Rule evaluations/season | 14.4 million | 28.8 million |
| Draws/season | 5 million | 10 million |
| Estimated wall seconds/season | 0.485 | 1.004 |
| Simulated years/wall second | 0.515 | 0.249 |
| If both rule and draw costs are 10× higher | 4.344 s/season | 8.721 s/season |

The CPU limit is thus not settled by choosing a language. At the nominal baseline costs, one season/second has headroom but four seasons/second does not. Increasing core count cannot eliminate the serial term. A ten-years-per-second clock permits only 25 ms per season, already consumed by the assumed serial work. To reach it, reduce evaluated work, shorten the serial path or validate longer simulation steps; skipping rules because a city is offscreen would violate the observation contract.

Benchmarks must report rule evaluations, draw counts and distributions, active cells, origin groups, transfer/fate blocks, clamp work and named transitions alongside p50/p95/p99 wall times. Include the worst occupied hub, a war/shock burst, a long reconstruction chain and a checkpoint in progress. Batch rule execution over typed arrays; avoid per-person allocation and dictionary/string dispatch in these loops. Give named-person/history queries a bounded worker budget; a long query can return a pending operation rather than freeze a frame.

### 13.3 RAM: packed state is not process memory

The worksheet uses **3,000 64-bit values per node** (24 KB), a more conservative allowance than §3.3's thousand-integer sketch. This includes books and auxiliary counts but excludes the separately listed origin groups and history. The following are proposed average encodings, not guaranteed maxima: origin groups use 256 bytes as a sparse table; flow bins 192 bytes; fate edges 32 bytes; retained people 512 bytes; households 160 bytes; relationship entries 16 bytes. A dense origin-age table or a large bin will exceed these averages and must be charged explicitly.

| Packed component and formula | Baseline MB | Stress MB |
|---|---:|---:|
| Books: `N × 3,000 × 8` | 120.00 | 240.00 |
| Origin groups: `N × G × 256` | 20.48 | 81.92 |
| Flow bins: `L × B × 192` | 245.76 | 983.04 |
| Fate edges: `L × B × 2 × 32` | 81.92 | 327.68 |
| Departure tables | 40.00 | 160.00 |
| People: `P × 512` | 25.60 | 102.40 |
| Households: `(P/2) × 160` | 4.00 | 16.00 |
| Relationships: `P × 6 × 16` | 4.80 | 19.20 |
| Hot fact cache: `P × 12 × 64` | 38.40 | 153.60 |
| Pending events: `N × 64 × 32` | 10.24 | 20.48 |
| **Packed subtotal** | **591.20** | **2,104.32** |

Add **50%** for lookup indexes, allocator slack, handles and runtime bookkeeping, then a **512 MiB** bounded database/history cache and **32 MiB** checkpoint buffers: `RAM = 1.5 × packed + 544 MiB`. That gives **1.457 GB baseline** and **3.727 GB stress** (about 1.36 and 3.47 GiB). This assumes packed arrays; millions of maps/objects can exceed the allowance substantially. An immutable snapshot mechanism must share or stream chunks and charge copied dirty pages; cloning the entire world for every save adds another packed subtotal and can break the budget.

The largest baseline term is flow history, not the sampled people or the 40 MB departure table. Doubling retained bins adds about **328 MB packed / 492 MB resident** before caches. Growing from two to ten fate edges per bin adds another **328 MB packed**. Retaining 50,000 more people adds about **73 MB packed** at these household, relation and hot-history ratios. A world with stable population still grows as facts accumulate; only the recent fact window is resident, while older facts are paged from disk.

### 13.4 Disk capacity, save throughput and write amplification

Disk includes the full journals, not just live books. Assume an average retained population of `P/2` over 300 years, **two durable facts/person/year at 64 bytes each**, **two cause entries/node/season at 64 bytes each**, and **100,000 commands at 128 bytes each**. Record widths include small headers/payloads but not indexes. These rates are assumptions; logging every errand instead of consequential events changes the result by orders of magnitude.

For the baseline: facts are `(50,000/2) × 300 × 2 × 64 = 960 MB`; causes are `5,000 × 4 × 300 × 2 × 64 = 768 MB`; commands are `12.8 MB`. Thus raw historical payload is **1.741 GB**, besides a **553 MB** snapshot. The snapshot excludes the hot fact cache, since those facts already live in the journal. Apply a provisional **2:1 overall payload compression** and **25%** for SQLite pages, indexes and fragmentation. Neither compression nor the index ratio is measured yet; the uncompressed case is included.

| Save capacity | Baseline GB | Stress GB |
|---|---:|---:|
| Raw snapshot | 0.553 | 1.951 |
| Raw journals over 300 years | 1.741 | 5.389 |
| One live save, assumed 2:1 compression + 25% overhead | 1.433 | 4.587 |
| Same save with no compression | 2.867 | 9.174 |
| Live save plus one previous snapshot generation | 1.779 | 5.806 |
| Maintenance peak, with compression assumption | 4.249 | 14.051 |

The maintenance peak budgets the retained save, a full replacement database for `VACUUM`/migration, a newly building snapshot and a WAL allowance of one encoded snapshot. It is an operational allowance, not a SQLite hard bound: long readers or stalled checkpoints can grow WAL further, so monitor its size and defer maintenance when space is insufficient. Without compression, the same peak is about **8.5 GB / 28.1 GB**. Reserve at least **10 GB free per baseline world / 30 GB per stress world** before full-copy maintenance; additional save slots and backups consume additional space. Fact retention is unbounded in principle, so always estimate from the actual world before a copy.

At a conservative effective **100 MB/s** of end-to-end snapshot encoding and writing, the raw snapshot alone takes **5.5 s baseline / 19.5 s stress**. Rewriting it every 15 seconds would require **36.9 / 130.0 MB/s** continuously before WAL and index writes. This is why durable command append and full checkpoints have different cadences (§7.1). Compression can reduce device bytes while increasing CPU; measure both. Loading must be benchmarked separately: it adds decompression, validation and index reconstruction, so a sequential SSD bandwidth figure is not a load-time promise.

Durable history growth is `r_fact × average retained people + r_cause × nodes × seasons`, multiplied by elapsed world years. Great Person creation, naming rate, immediate-kin expansion and biography detail are therefore storage-policy decisions. Do not drop established facts to hit a disk target. Budget their rate before introducing a new event stream, and coalesce repeated current-value updates only where they are explicitly not historical facts.

### 13.5 Decisions to record before world-scale implementation

Language/runtime selection is covered by [ENGINE_OPTIONS.md](ENGINE_OPTIONS.md). The following decisions are equally consequential; each should become a short decision record with alternatives, workload evidence and a revision trigger.

| Decision | Proposed default | What would force reconsideration |
|---|---|---|
| Save container and history encoding | SQLite WAL, packed little-endian state chunks, deterministic CBOR journal payloads, Zstandard for large chunks (§7.1) | Checkpoint/recovery/history-query benchmarks miss their budgets after batching and chunk tuning |
| In-memory layout | Structure-of-arrays for books and bulk entity fields; compact sparse blocks for history; stable ID indexes | Occupancy measurements show dense storage is cheaper, or index rebuilding dominates load |
| Numeric and replay contract | Fixed quantity units with checked integer arithmetic; versioned RNG and deterministic math; canonical serialization | A rule cannot meet accuracy/overflow constraints at the chosen units; change is a versioned migration |
| Scheduling and concurrency | Global barrier first, deterministic merge order, bounded worker pool; effective parallelism measured at four, not assumed eight | Validated world-size throughput requires the pairwise extension; retain the same replay tests |
| Persistence concurrency | One writer, immutable committed snapshot view, bounded queues, no database calls in inner simulation loops | Writer backlog grows continuously under the target clock; reduce checkpoint frequency or add dirty-chunk reuse |
| History resolution and retention | 25-year unresolved departure-link horizon as proposed in §6.2; retain referenced facts and identity chains; cold history paging | Reconstruction quality gate fails, or actual bin/fate growth exceeds §13.3–§13.4; changing the horizon changes what can be reconstructed |
| Core/UI boundary | Batched summaries and event deltas, published at most 10 times/second; UI renders/interpolates at its own frame rate | Profiled query traffic favors in-process sharing over IPC; never expose mutable core arrays to the renderer |
| Sampling and biography budget | Count picks, Great Persons and all materialized kin together; cache a small recent history window | Visits or kin recursion grow retained state faster than budget; add progressive history loading, not deletion of exposed identity |
| World topology | Track nonempty directed pairs and explicit fate edges; instrument high-degree hubs and polity memberships | Pair/edge density, rather than population, drives cost beyond the baseline |
| Clock and checkpoint cadence | One season/second baseline target; durable append within 250 ms; full checkpoint every five minutes or 64 MiB command tail initially | Measured replay/load latency or play-test legibility requires a different tradeoff |

The UI boundary itself has a calculable cost: `5,000 summaries × 64 bytes × 10 publications/s = 3.2 MB/s` before encoding. Publishing the whole map at 60 Hz costs 19.2 MB/s and adds repeated decoding/allocation for no simulation benefit. Prefer changed-node deltas and one reusable snapshot buffer. An external game master gets the same versioned queries and commands, with a world-date/sequence watermark so it can tell which state it read.

Before step 5, replace the worksheet's assumed bytes and timings with measurements from the actual formats and kernels. Record peak RSS, save bytes, temporary disk high-water mark, checkpoint CPU time, recovery time and p95 reconstruction latency for both profiles. Keep the calculator and measured reports separate: a passing correctness gate does not establish a resource budget, and a fast draw microbenchmark does not establish whole-world throughput.
