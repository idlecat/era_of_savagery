# V2 vision: one human world, from societies to individual lives

Status: design exploration, not an implementation commitment. This document tracks the proposed v2 direction; [the current vision](../VISION.md) remains the implemented game's north star until we explicitly adopt a replacement.

## 1. The ambition

Simulate human society across scales. Watch countries trade, migrate, develop institutions and fight; enter a city to understand its households and economy; follow one person to see how that history becomes a life. The world continues beyond the camera. Local actions can change larger outcomes, and larger events constrain local lives.

The player should be able to say: **“This person belongs to the world I was watching, and what happens to them matters to that world.”**

Countries, cities, households and people are candidate levels, not a claim that all societies fit a modern state hierarchy. Bands, nomadic communities, overlapping jurisdictions and stateless populations must have a place. Geography and political membership are different relationships.

## 2. The essential promise—and its limit

We simulate consequential history continuously at an affordable resolution and reconstruct unobserved detail when needed. Zooming into a country reveals cities with populations, institutions and histories consistent with what happened to that country. Entering a city reveals households and people consistent with its history.

**Reconstruction is constrained inference, not recovery of a uniquely determined hidden past.** An aggregate population and grain stock cannot identify every birth, meal or marriage that produced them. We should promise a coherent persistent world, not claim every unvisited person was secretly ticking all along.

Three classes of truth:

- **Established facts:** recorded events, observed people, policies, treaties, transfers and outcomes. Refinement cannot contradict them.
- **Unresolved structure:** distributions, cohorts and constraints that stand for detail not yet allocated to individuals.
- **Reconstructed detail:** one feasible realization of that structure, made persistent when it acquires an identity or consequence. Narrative wording must not manufacture consequential facts.

A city cannot become rich merely because we opened its screen. A person cannot have fought in a war whose location and dates make their participation impossible. An observed parent cannot be replaced on the next visit.

## 3. What actually runs

The active simulation is a mixture of resolutions, not a global country/city/person mode. One city might run households and people while its surrounding region runs cohorts and other countries run regional aggregates. A country containing a detailed city is a summary over that city plus its unresolved remainder—not a second simulation spending the same grain.

Coarse actors need internal structure. A country represented by one homogeneous average loses inequality, regional famine, political factions and migration pressure. Its minimum state likely includes regional populations and age cohorts, stocks and productive capacity, distributions of wealth and skills, institutions, transport links and outstanding commitments. Which distributions are sufficient is an empirical question.

The working proposal from external model feedback is a continuously maintained skeleton with three parts:

- **Population and resources by group:** age cohorts crossed with wealth tiers, with population counts, resource totals and relevant productive capacity. Separate age and wealth histograms are insufficient if poverty and age jointly determine mortality or migration. Quantile summaries may describe inequality, but moving quantile boundaries must not manufacture changes in wealth or identity.
- **Households, not only persons, as the grouped unit.** In most societies we want to model, the household pools food and assets, so a person's hardship depends on who they live with: a prime-age adult supporting four children in a poor tier fares worse than one supporting none. A person-level (age × wealth) table cannot express that. The candidate coarse state is therefore a distribution of **household types** (size and dependency ratio × wealth tier), with age margins carried alongside and kept consistent with them — not derived from them afresh at each step (that re-rounds every transition), and not the reverse either, since vital rates key on age while pooling and household events key on composition. Types should be a small named set (single, couple, couple with children, extended), not the full cross-product of size × dependency × wealth: a settlement of a few hundred spreads too thin over crossed cells, and rates read from half-person cells are noise. This matches the current game, where the family owns the purse. It is the first candidate structure the experiment in §8 must try to break, and the gate there now measures the composition of the dead, so a pooling failure cannot hide behind a matched body count.
- **Directional connections:** trade, migration and debt ledgers, plus commitments to cross-settlement relationships. A connection reserves compatible obligations at both ends before either end is expanded into people. Kinship is a relationship constraint, not a conserved material transfer.
- **Dated causes:** shock and policy logs recording where, when, for how long and to whom an event applied. A famine's current population loss alone cannot establish which generations lived through it.

These are candidate sufficient statistics, not a proven minimum. If they cannot explain a feasible local history, add the missing structure or narrow the model's scope.

A spatial hierarchy helps accounting, but trade, families, epidemics, political affiliation and knowledge form networks across it. A country is never literally an isolated unit.

**Resolution has two axes, not one.** *Who* is represented: cohorts, household types or named people. And *how finely time is stepped*: daily routines (errands, meals, walks) or seasonal/annual transitions (work, harvest, birth, death, migration). The current game is named people at daily resolution. The v2 workhorse is probably **named households at seasonal resolution**: cheap enough to keep for every retained person and fine enough to carry consequential life events. Daily routine is a *temporal* zoom. It runs only for a focused settlement, and only while the world clock is slow enough for days to be watchable. It never runs while years are passing. This answers most of open question 6: there is one calendar, and the clock's speed chooses which temporal resolution can be shown. Daily routine must then be calibrated so that a season of it yields the same transitions, within tolerance, as the seasonal rule it stands in for.

Crossing the temporal boundary is itself an accounting operation, not a camera trick. A shown season spends from the seasonal books at daily granularity — meals eaten, work done, tool wear — and when the clock speeds back up, the seasonal rule continues from the updated stocks; totals must reconcile across the zoom exactly as a spatial refinement does. The arrow points both ways: while days are shown for one settlement, the rest of the world still advances in seasonal steps, so world-dated events — a migrant arrival, a tax demand, a declaration — enter the shown days at their actual dates, neither deferred nor invented early.

Different resolutions share causal assumptions and accounting laws. They need not execute identical algorithms: detailed work and coarse production are different approximations of the same model, calibrated against each other. “Same rules” must not mean pretending an average worker behaves like a whole unequal society.

## 4. Crossing a resolution boundary

**Refine:** preserve the parent's totals and established history; allocate its unresolved state into children; generate a jointly feasible local history and current state; validate constraints; only then make that state authoritative. A stable world seed and stable identities make repeated requests reproducible. Independent random seeds alone cannot ensure compatible histories.

**Coarsen:** fold local stocks and distributions back into the parent, retaining identities, important relationships, durable events and obligations. Stop updating irrelevant motion and errands. Returning to a known person advances their life from retained state; it does not invent a replacement.

**Boundary-first materialization:** before filling in a settlement, establish its shared boundary commitments: incoming and outgoing migrants, debts, trade obligations and any cross-settlement kinship already implied by the world. Give each shared connection one canonical identity and record referenced but unresolved endpoints as placeholders. Expanding either endpoint must honor the same connection. Create these commitments when the relationship or flow arises, not only when the camera arrives; do not preallocate a hidden graph of every human relationship.

Local random choices may derive from `(world_seed, node_id, epoch_id)`, but stable person and relationship identities must survive epochs. An epoch id versions a node's unresolved remainder: it advances whenever that remainder's composition changes (a death, a transfer, an amendment), so no draw is ever made against a stale composition; draws already materialized from earlier epochs are established facts, not stale guesses. Separate random choices by purpose so adding a cosmetic detail cannot reroll a marriage. Seeds make choices repeatable; shared constraints and a canonical allocation procedure make choices compatible. Test A-then-B against B-then-A explicitly, including cases where a shared commitment record couples both endpoints. Under the pin-and-amend discipline below, order independence stops being a hope and becomes checkable: the two orders must produce an identical set of established facts, and any difference is a leak of the discipline, not a tolerance question.

**Proposed rule: every unresolved quantity has exactly one owner.** No pool is shared between nodes: a settlement owns its own unresolved households and stock. A cross-settlement coupling (30 migrants from A to B in a given season, a grain debt, a marriage across them) becomes a **commitment record** with a stable id, whose members are drawn once, as a pure function of `(world_seed, record_id, index, purpose)` against the owning side's unresolved composition at the record's date, and memoized. Whichever side refines first writes the resulting facts; the other side reads them. So far this is only memoized lazy evaluation. It is **not** order-independent "by construction"; the discipline that makes it so has two parts:

- **Pin and reserve at creation.** A record's people are pinned inside the owner's accounting — still counted in its totals, but no other draw may take them. A record's goods are reserved — excluded from the owner's free pool from the moment the commitment exists, so they cannot be consumed before the transfer. This answers the scarce-resource case directly: a record never pulls out of an owner something the owner has already spent, because the owner was never free to spend it.
- **Amend only through dated events.** Between a record's creation and its execution, shocks happen: pinned people die, reserved grain burns. The coarse update may touch a committed pool fractionally (a famine kills 0.4 of a pinned person in the books), but every such effect is resolved to specific members by one memoized draw — a dated amendment to the record — never by a refining side's local choices. Both refinement orders read and write the same amendment list, so they produce identical established facts. A record is never silently violated: if a shock consumes its members, the record is amended, and the amendment is a dated cause like any other.

The corollary gives the rule its teeth: **no cross-owner coupling may exist without a record.** Kinship across settlements is then not an exemption but a consequence — every cross-settlement family tie must have a dated record (a migration, a marriage, a founding) that explains it, and world generation must materialize records for the initial ties before anyone refines. A symmetric constraint such as siblings in two settlements is handled like any other: the record owns the joint draw, checked feasible against both endpoints' compositions at creation, and constrains both. A pool genuinely shared by two nodes should never arise; if it does, that is a design bug, not a test to pass.

> **glm-5.3:** I have turned the "likely exception" into a rule — kinship is a consequence of the record discipline, not an escape from it. Attack this: a cross-owner coupling that cannot be written as a record with pin-and-amend semantics falsifies Q2's candidate answer, and the §8 order test is where it would show.

**Exchange:** goods, migrants, taxes, disease and military commitments cross between coarse and detailed areas through explicit timed transfers. Each transfer has one source, one destination and one settlement of its accounting; no duplicated people or resources.

**Time:** all resolutions share world dates. A coarse update may cover a longer interval but must honor intervening interactions before advancing beyond them. Zoom cannot create a second calendar. Visible daily routine is a temporal refinement of a seasonal step (see "two axes" in §3), not a separate clock.

**Failure:** if no feasible refinement exists, report the unresolved constraint and keep the coarse state intact. Never silently rewrite established history to make the new scene work.

## 5. History worth remembering

Keep the causal skeleton continuously: wars and their regional consequences, harvest shocks, migration flows, policies, construction, epidemics, technological change and demographic transitions. Retain enough temporal information that a current snapshot does not have to explain an entire century by invention.

Not every reconstructed person needs a diary. Most need a consistent age, household, occupation, assets, relationships and a few consequential life events. More detailed biographies should be justified by play. A generated explanation is not evidence that the simulator ran that event.

**Observation commitment:** a person whose identity is exposed becomes a retained entity (`pinned_entity`) rather than an anonymous member of an `unresolved_cohort`. Promotion transfers their population membership and allocated assets out of the unresolved remainder; it does not add a person to the world. Casual crowd rendering need not expose a persistent identity. Consequential participation can also pin someone without a camera visit.

Offscreen, retained people advance through inexpensive life transitions—aging, health, work, household formation, birth, death and inheritance—at seasonal or annual boundaries, with intervening shocks and obligations processed at their actual dates. Their transitions and the unresolved population's transitions share one demographic and resource budget; a cohort mortality update must not kill them a second time. This is the single-owner discipline of §4 at the person boundary: a retained person is pinned, and coarse dynamics touch them only through dated events. Related people need compatible joint transitions, not independently sampled marriages or children. Death ends active life updates but preserves facts that living relatives or records still reference.

The external suggestion of roughly 1–2 KB per retained person is a hypothesis to benchmark, not a memory guarantee: relationship graphs, histories, indexes, runtime objects and save representation all add cost. Visiting many people creates a growing persistence obligation. Measure that growth and compress dormant records without deleting established identity or consequences.

LLMs may render accounts or suggest candidate stories, but deterministic validated machinery owns authoritative state. The simulation and reconstruction must work offline. An LLM cannot repair a population mismatch with prose.

## 6. The player's experience

Start from a question rather than a zoom animation: Why is this country's output falling? Follow the problem to a city losing skilled households, then a family weighing migration, then the person whose apprenticeship was interrupted. Change an institution or intervene locally, advance time, and see who benefits and how the larger figures change.

Observation should not grant prosperity, change random outcomes by rerolling, or erase people. Camera focus and simulation importance are distinct: an offscreen war or followed person's crisis may need more detail than an uneventful visible district.

The leading role to prototype is an **institutional steward or patron**: an enduring office that sets laws, charters, tariffs and relief policies, and acts locally through appointments, commissions and patronage. This connects decades of social change with individual lives without requiring an immortal embodied ruler. It is a working recommendation, not yet a user-approved choice.

**The steward's cadence is why it survives a fast clock.** Its levers — laws, charters, tariffs, relief, appointments — are seasonal and annual instruments, and its decisions arrive as dated events at seasonal boundaries: a failed harvest, a succession, a petition. That is the same shape as the current game's dilemmas, which pause the clock, and it works unchanged while years pass per second: the player answers a few weighty questions a year and watches the figures move. When the clock is slow and days are shown, the player's instruments narrow to what a day can hold — an errand, an audience, an appointment — while world-dated events still arrive at their actual dates (§3). The real risk is not the role but **legibility at speed**: if a policy's consequence takes twenty silent years to show, the fast clock is a screensaver and the player learns to stop answering. The top clock speed must therefore be bounded by how quickly a decision's effect becomes visible on screen — a watchable season or two, not a decade — and that latency is a measurement to make once a player is in the loop.

Authority, information and resources constrain intervention. A local appointment needs an eligible person and an institution able to appoint them; relief spends a budget and takes time to arrive. The player influences mechanisms rather than granting outcomes. Their jurisdiction need not cover the whole simulated world: observing another country does not imply governing it.

An observer/experimenter mode remains useful and may be enjoyable in its own right; lack of stakes is a design risk, not proof it cannot work. Embodied play would need a lineage or succession of office to span decades. First prove that moving between scales answers useful questions and makes decisions meaningful.

## 7. What we preserve and what changes

Preserve the existing emphasis on explainable human rules, material constraints, policy-driven divergence, data-defined parameters and readable causes. Preserve deterministic simulation without mandatory LLM calls. Preserve the game-master contract: every scale's state is readable as a plain summary, and every way to change it is a named operation with JSON-shaped arguments. A refine or coarsen request is one of those operations, so an external caller can ask for detail exactly as the camera does, under the same accounting.

Reconsider immortal individuals, compressed chronology, settlement-only accounting and explicit per-person simulation as the sole source of truth. A whole-history world probably needs aging, birth, death, inheritance and institutional continuity. Existing city systems are a laboratory and a possible detailed solver, not proof that they can be wrapped in a country object unchanged.

Non-goals for the first version: every historical era, a literal simulation of every human, a complete diary for everyone, and perfect equality between all possible resolution schedules.

## 8. Evidence before scale

Build a small experimental world: **two regions with two settlements each, grain and tools, over ten world years**, populated by people in pooling households, with ages and wealth spread across three cohorts and three tiers. The detailed state is fixed; the coarse state is the experimental variable. Include production, consumption, tool wear, aging, births, deaths and migration. Choose initial ages near cohort boundaries so the run actually exercises life transitions. Compare an always-detailed reference with a coarse run that repeatedly refines and coarsens settlements.

**The reference is not the current game.** The current game has no ageing and runs at daily resolution, and ten world years of it would cost far too much. The reference is a new, small, person-and-household model at seasonal resolution, with households pooling food. It is a test oracle: written plainly, with its rules listed in one data file and checked for credibility on its own (life expectancy, famine mortality and migration rates within ranges from historical demography) before it judges anything. The coarse model must use the **same rule file**, aggregated. Any difference between the two must come from aggregation, not from rules being written twice. How a rule *aggregates* — one representation both executed per person and folded into a coarse update — is open question 7; for this first experiment a hand-derived aggregation is acceptable if its derivation is recorded and spot-checked against the reference on cases. Calibrating the daily game to that seasonal model is a separate, later experiment.

Run two coarse variants against the same reference: **(a) age × wealth cells only** (the 3×3 table), and **(b) household types × wealth**. If (a) passes the behaviour gate, household structure is not needed at this scale and §3 is overbuilt. If only (b) passes, we have the first concrete answer to open question 1.

The behaviour gate must measure **composition, not only counts**: the age and dependency-burden distribution of shock deaths and of out-migrants, and the post-shock household-type distribution of survivors. A coarse model can match the body count while killing the wrong people — spreading deaths evenly over cells where pooling concentrates them in high-dependency households — and a count-only gate would call that a pass. To compare fairly, attach a measurement-only household realization to variant (a): the same reconstruction machinery applied to its state at each measurement point, used for reporting only, never fed back into its dynamics. Matching composition is the specific prediction of the household hypothesis in §3, so this is the instrument that can refute it.

Use fixed initial conditions and policy/shock schedules across paired runs, then repeat across seeds. Test no-shock controls and a **40% harvest loss** applied to one settlement for one harvest, with identical geographic and temporal scope at both resolutions. Time the shock to land while at least one migration record from the affected settlement is in flight, and include a run in which coarse mortality touches a committed pool fractionally before either side refines: these exercise the pin-and-amend rule (§4), and a shock that silently consumes promised people must fail the accounting gate. Include several camera schedules and a paused A-then-B/B-then-A reconstruction test, with a mechanical pass condition: both orders produce an identical set of established facts — identities, record memberships, amendments, transfers — and any difference is a leak of the §4 discipline, not a tolerance question.

Drive every camera schedule, shock and policy through the same named operations an external game master would call (§7) — refine, coarsen, fire event — never through test-private hooks. The experiment then doubles as the first validation of that contract.

Two initial rejection gates, adapted from the external feedback:

- **Accounting:** zero unexplained change across paused refinement/coarsening, including goods in transit and assets assigned to retained people. Population counts must match exactly. Prefer exact quantity units for stored resources; if floating-point machinery is used, declare a numerical tolerance rather than claiming bit-exact sums. During advancing time, reconcile stocks against explicit production, consumption, wear, births, deaths and transfers—these quantities are not all physically conserved.
- **Behavior:** provisionally reject the coarse model if the mean shock-induced change in cumulative out-migration or deaths differs from the detailed reference by more than **15% of the reference shock effect**, across paired seeds. Measure each outcome per initial resident of the affected settlement over the ten-year window; subtract the corresponding no-shock control first. For a reference effect near zero, use a separately declared absolute tolerance; do not divide by zero or quietly change denominators. Choose the absolute tolerance and sample size before evaluating results, and report uncertainty; an inconclusive sample is not a pass. Concretely: run a pilot of at least five paired seeds, estimate the standard error of the paired difference in each gated outcome, then fix N so that standard error is at most one third of the 15% gate. With populations of a few hundred, seed noise can swamp a 15% difference, and an underpowered pass is the most likely way this experiment lies. Declare the near-zero absolute tolerance up front as well (proposed: when the reference effect is below 2% of the settlement's initial residents, require the difference to stay within one percentage point of that per-resident rate).

The 15% threshold is a proposed experiment budget, not an established accuracy standard. Failing it rejects this coarse model or its retained state, not every possible multiscale simulation. Also measure reconstruction latency, memory per retained person including relationships, and offscreen update cost as visits accumulate; numerical correctness alone does not establish scalability.

Acceptance questions:

- Do totals and established facts survive a paused round trip exactly?
- Do observation order, save/load and repeated visits preserve identities and avoid rerolling?
- Are transfers accounted for once across different update intervals?
- Are in-flight commitments amended through dated events, never silently consumed by a shock, with identical amendments in either refinement order?
- Do coarse and detailed populations produce similar outcome distributions under the same shocks and policies, within declared tolerances?
- Can a followed person's life advance offscreen without breaking family or event constraints?
- Can a local intervention alter an aggregate outcome through explicit accounting?
- Does work scale with active detail and retained causal structure rather than total implied population?
- Can a player trace a national change to local causes without mistaking reconstructed biography for recorded history?

We require exact accounting and factual continuity. We seek statistical agreement for future behavior, not bit-identical trajectories after changing the approximation. If camera placement materially changes outcomes, resolution selection must be driven by simulation error and importance, or the design's promise must be reduced.

## 9. Open questions after external feedback

The user supplied another model's recommendations: grouped demographic/resource state, boundary-first commitments, retained observed people, a four-settlement experiment and institutional stewardship. Sections 3–8 incorporate those proposals with qualifications; they have not been implemented or validated.

1. Which joint distributions and dated constraints suffice for the four-settlement model? What counterexample forces additional state? *Candidate answer:* household types × wealth (§3), tested against age × wealth alone, with the composition of shock deaths and migrants as the instrument that can refute it (§8).
2. What canonical allocation procedure preserves shared relationships and scarce resources regardless of refinement order, without generating everyone upfront? *Candidate answer:* a single owner for every unresolved quantity; records that pin and reserve at creation and are amended only through dated, memoized events; and the discipline that no cross-owner coupling exists without a record, kinship included (§4). Still open: whether any naturally arising coupling resists record form — the experiment should actively try to construct one.
3. What is the memory and update budget after observing thousands or millions of people, including their relatives and obligations? *In scope:* §8 measures memory per retained person and offscreen update cost as visits accumulate; the budget is declared once measured.
4. What absolute error floor, sample size and performance budgets should be declared before the experiment? Does its detailed reference itself produce credible behavior? *Proposed protocol:* pilot first, then fix N so the standard error is a third of the gate, with the near-zero tolerance declared up front (§8); the reference's credibility is checked against historical demography before it judges anything. The concrete numbers wait for the pilot.
5. Should the player inhabit an enduring institution, a dynasty, or an unconstrained experimenter role? What limits create meaningful local and national decisions? *Working recommendation:* the institutional steward (§6), whose cadence fits the fast clock. Still open whether its decisions stay legible at years per second — that is a measurement, not a debate.
6. How do visible daily routines relate to years of demographic change without separate or contradictory calendars? *Proposed:* temporal resolution is a second axis chosen by clock speed (§3), crossed as an accounting operation, with the player acting at whichever cadence the clock is in (§6). Still open: whether a season of daily routine can be calibrated to the seasonal rule cheaply enough, and the top clock speed at which consequences stay visible.
7. *New:* §8 promises "the same rule file, aggregated", but the mechanism of that aggregation is unsolved. What rule representation can be executed per person and aggregated mechanically — a rule like "each household eats min(grain, need)" does not aggregate linearly — and what aggregation error per class of rule is accepted? Until this has an answer, "same rules" is a calibration promise, not a mechanism.
