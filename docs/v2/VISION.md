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
- **Households, not only persons, as the grouped unit.** In most societies we want to model, the household pools food and assets, so a person's hardship depends on who they live with: a prime-age adult supporting four children in a poor tier fares worse than one supporting none. A person-level (age × wealth) table cannot express that. The candidate coarse state is therefore a distribution of **household types** (size and dependency ratio × wealth tier) with the age table derived from it, not the reverse. This matches the current game, where the family owns the purse. It is the first counterexample the experiment in §8 should try to confirm or refute.

> **claude:** the household point is the most likely reason a pure cohort table fails. If pooling is in the reference model and not in the coarse one, the shock gate in §8 should catch it. If it doesn't, the gate is too weak.
- **Directional connections:** trade, migration and debt ledgers, plus commitments to cross-settlement relationships. A connection reserves compatible obligations at both ends before either end is expanded into people. Kinship is a relationship constraint, not a conserved material transfer.
- **Dated causes:** shock and policy logs recording where, when, for how long and to whom an event applied. A famine's current population loss alone cannot establish which generations lived through it.

These are candidate sufficient statistics, not a proven minimum. If they cannot explain a feasible local history, add the missing structure or narrow the model's scope.

A spatial hierarchy helps accounting, but trade, families, epidemics, political affiliation and knowledge form networks across it. A country is never literally an isolated unit.

**Resolution has two axes, not one.** *Who* is represented: cohorts, household types or named people. And *how finely time is stepped*: daily routines (errands, meals, walks) or seasonal/annual transitions (work, harvest, birth, death, migration). The current game is named people at daily resolution. The v2 workhorse is probably **named households at seasonal resolution**: cheap enough to keep for every retained person and fine enough to carry consequential life events. Daily routine is a *temporal* zoom. It runs only for a focused settlement, and only while the world clock is slow enough for days to be watchable. It never runs while years are passing. This answers most of open question 6: there is one calendar, and the clock's speed chooses which temporal resolution can be shown. Daily routine must then be calibrated so that a season of it yields the same transitions, within tolerance, as the seasonal rule it stands in for.

Different resolutions share causal assumptions and accounting laws. They need not execute identical algorithms: detailed work and coarse production are different approximations of the same model, calibrated against each other. “Same rules” must not mean pretending an average worker behaves like a whole unequal society.

## 4. Crossing a resolution boundary

**Refine:** preserve the parent's totals and established history; allocate its unresolved state into children; generate a jointly feasible local history and current state; validate constraints; only then make that state authoritative. A stable world seed and stable identities make repeated requests reproducible. Independent random seeds alone cannot ensure compatible histories.

**Coarsen:** fold local stocks and distributions back into the parent, retaining identities, important relationships, durable events and obligations. Stop updating irrelevant motion and errands. Returning to a known person advances their life from retained state; it does not invent a replacement.

**Boundary-first materialization:** before filling in a settlement, establish its shared boundary commitments: incoming and outgoing migrants, debts, trade obligations and any cross-settlement kinship already implied by the world. Give each shared connection one canonical identity and record referenced but unresolved endpoints as placeholders. Expanding either endpoint must honor the same connection. Create these commitments when the relationship or flow arises, not only when the camera arrives; do not preallocate a hidden graph of every human relationship.

Local random choices may derive from `(world_seed, node_id, epoch_id)`, but stable person and relationship identities must survive epochs. Separate random choices by purpose so adding a cosmetic detail cannot reroll a marriage. Seeds make choices repeatable; shared constraints and a canonical allocation procedure make choices compatible. Test A-then-B against B-then-A explicitly, including cases where both settlements draw from the same unresolved population. Boundary commitments alone do not prove order independence.

**Proposed rule: every unresolved quantity has exactly one owner.** No pool is shared between nodes. A settlement owns its own unresolved households. A cross-settlement flow (30 migrants from A to B in a given season, a debt, a marriage across them) becomes a **commitment record** with a stable id, owned by the record itself rather than by either endpoint. A record's members are drawn by a pure function of `(world_seed, record_id, index, purpose)`. Whichever side refines first writes the resulting facts, and the other side reads them. This is memoized lazy evaluation, and it is order-independent by construction as long as every coupled draw stays inside one owner. The hard cases are the couplings that cross owners: a migrant must come from A's own households, so A's refinement and the record's draw are coupled. The rule for those is that the **record constrains the owner, never the reverse**. A refines its households with the record's members already fixed as a constraint, whether or not B has been visited. The "both settlements draw from the same unresolved population" case should then not arise; if it does, that is a design bug, not a test to pass.

> **claude:** this narrows open question 2 to one claim the experiment can falsify. Can every cross-node coupling be expressed as a record that constrains its endpoints? Kinship across settlements is the likely exception, because a sibling relation constrains two households' histories symmetrically.

**Exchange:** goods, migrants, taxes, disease and military commitments cross between coarse and detailed areas through explicit timed transfers. Each transfer has one source, one destination and one settlement of its accounting; no duplicated people or resources.

**Time:** all resolutions share world dates. A coarse update may cover a longer interval but must honor intervening interactions before advancing beyond them. Zoom cannot create a second calendar. Visible daily routine is a temporal refinement of a seasonal step (see "two axes" in §3), not a separate clock.

**Failure:** if no feasible refinement exists, report the unresolved constraint and keep the coarse state intact. Never silently rewrite established history to make the new scene work.

## 5. History worth remembering

Keep the causal skeleton continuously: wars and their regional consequences, harvest shocks, migration flows, policies, construction, epidemics, technological change and demographic transitions. Retain enough temporal information that a current snapshot does not have to explain an entire century by invention.

Not every reconstructed person needs a diary. Most need a consistent age, household, occupation, assets, relationships and a few consequential life events. More detailed biographies should be justified by play. A generated explanation is not evidence that the simulator ran that event.

**Observation commitment:** a person whose identity is exposed becomes a retained entity (`pinned_entity`) rather than an anonymous member of an `unresolved_cohort`. Promotion transfers their population membership and allocated assets out of the unresolved remainder; it does not add a person to the world. Casual crowd rendering need not expose a persistent identity. Consequential participation can also pin someone without a camera visit.

Offscreen, retained people advance through inexpensive life transitions—aging, health, work, household formation, birth, death and inheritance—at seasonal or annual boundaries, with intervening shocks and obligations processed at their actual dates. Their transitions and the unresolved population's transitions share one demographic and resource budget; a cohort mortality update must not kill them a second time. Related people need compatible joint transitions, not independently sampled marriages or children. Death ends active life updates but preserves facts that living relatives or records still reference.

The external suggestion of roughly 1–2 KB per retained person is a hypothesis to benchmark, not a memory guarantee: relationship graphs, histories, indexes, runtime objects and save representation all add cost. Visiting many people creates a growing persistence obligation. Measure that growth and compress dormant records without deleting established identity or consequences.

LLMs may render accounts or suggest candidate stories, but deterministic validated machinery owns authoritative state. The simulation and reconstruction must work offline. An LLM cannot repair a population mismatch with prose.

## 6. The player's experience

Start from a question rather than a zoom animation: Why is this country's output falling? Follow the problem to a city losing skilled households, then a family weighing migration, then the person whose apprenticeship was interrupted. Change an institution or intervene locally, advance time, and see who benefits and how the larger figures change.

Observation should not grant prosperity, change random outcomes by rerolling, or erase people. Camera focus and simulation importance are distinct: an offscreen war or followed person's crisis may need more detail than an uneventful visible district.

The leading role to prototype is an **institutional steward or patron**: an enduring office that sets laws, charters, tariffs and relief policies, and acts locally through appointments, commissions and patronage. This connects decades of social change with individual lives without requiring an immortal embodied ruler. It is a working recommendation, not yet a user-approved choice.

Authority, information and resources constrain intervention. A local appointment needs an eligible person and an institution able to appoint them; relief spends a budget and takes time to arrive. The player influences mechanisms rather than granting outcomes. Their jurisdiction need not cover the whole simulated world: observing another country does not imply governing it.

An observer/experimenter mode remains useful and may be enjoyable in its own right; lack of stakes is a design risk, not proof it cannot work. Embodied play would need a lineage or succession of office to span decades. First prove that moving between scales answers useful questions and makes decisions meaningful.

## 7. What we preserve and what changes

Preserve the existing emphasis on explainable human rules, material constraints, policy-driven divergence, data-defined parameters and readable causes. Preserve deterministic simulation without mandatory LLM calls. Preserve the game-master contract: every scale's state is readable as a plain summary, and every way to change it is a named operation with JSON-shaped arguments. A refine or coarsen request is one of those operations, so an external caller can ask for detail exactly as the camera does, under the same accounting.

Reconsider immortal individuals, compressed chronology, settlement-only accounting and explicit per-person simulation as the sole source of truth. A whole-history world probably needs aging, birth, death, inheritance and institutional continuity. Existing city systems are a laboratory and a possible detailed solver, not proof that they can be wrapped in a country object unchanged.

Non-goals for the first version: every historical era, a literal simulation of every human, a complete diary for everyone, and perfect equality between all possible resolution schedules.

## 8. Evidence before scale

Build a small experimental world: **two regions with two settlements each, grain and tools, three age cohorts crossed with three wealth tiers, over ten world years**. Include production, consumption, tool wear, aging, births, deaths and migration. Choose initial ages near cohort boundaries so the run actually exercises life transitions. Compare an always-detailed reference with a coarse run that repeatedly refines and coarsens settlements.

**The reference is not the current game.** The current game has no ageing and runs at daily resolution, and ten world years of it would cost far too much. The reference is a new, small, person-and-household model at seasonal resolution, with households pooling food. It is a test oracle: written plainly, with its rules listed in one data file and checked for credibility on its own (life expectancy, famine mortality and migration rates within ranges from historical demography) before it judges anything. The coarse model must use the **same rule file**, aggregated. Any difference between the two must come from aggregation, not from rules being written twice. Calibrating the daily game to that seasonal model is a separate, later experiment.

Run two coarse variants against the same reference: **(a) age × wealth cells only**, and **(b) household types × wealth**. If (a) passes the behaviour gate, household structure is not needed at this scale and §3 is overbuilt. If only (b) passes, we have the first concrete answer to open question 1.

Use fixed initial conditions and policy/shock schedules across paired runs, then repeat across seeds. Test no-shock controls and a **40% harvest loss** applied to one settlement for one harvest, with identical geographic and temporal scope at both resolutions. Include several camera schedules and a paused A-then-B/B-then-A reconstruction test.

Two initial rejection gates, adapted from the external feedback:

- **Accounting:** zero unexplained change across paused refinement/coarsening, including goods in transit and assets assigned to retained people. Population counts must match exactly. Prefer exact quantity units for stored resources; if floating-point machinery is used, declare a numerical tolerance rather than claiming bit-exact sums. During advancing time, reconcile stocks against explicit production, consumption, wear, births, deaths and transfers—these quantities are not all physically conserved.
- **Behavior:** provisionally reject the coarse model if the mean shock-induced change in cumulative out-migration or deaths differs from the detailed reference by more than **15% of the reference shock effect**, across paired seeds. Measure each outcome per initial resident of the affected settlement over the ten-year window; subtract the corresponding no-shock control first. For a reference effect near zero, use a separately declared absolute tolerance; do not divide by zero or quietly change denominators. Choose the absolute tolerance and sample size before evaluating results, and report uncertainty; an inconclusive sample is not a pass.

The 15% threshold is a proposed experiment budget, not an established accuracy standard. Failing it rejects this coarse model or its retained state, not every possible multiscale simulation. Also measure reconstruction latency, memory per retained person including relationships, and offscreen update cost as visits accumulate; numerical correctness alone does not establish scalability.

Acceptance questions:

- Do totals and established facts survive a paused round trip exactly?
- Do observation order, save/load and repeated visits preserve identities and avoid rerolling?
- Are transfers accounted for once across different update intervals?
- Do coarse and detailed populations produce similar outcome distributions under the same shocks and policies, within declared tolerances?
- Can a followed person's life advance offscreen without breaking family or event constraints?
- Can a local intervention alter an aggregate outcome through explicit accounting?
- Does work scale with active detail and retained causal structure rather than total implied population?
- Can a player trace a national change to local causes without mistaking reconstructed biography for recorded history?

We require exact accounting and factual continuity. We seek statistical agreement for future behavior, not bit-identical trajectories after changing the approximation. If camera placement materially changes outcomes, resolution selection must be driven by simulation error and importance, or the design's promise must be reduced.

## 9. Open questions after external feedback

The user supplied another model's recommendations: grouped demographic/resource state, boundary-first commitments, retained observed people, a four-settlement experiment and institutional stewardship. Sections 3–8 incorporate those proposals with qualifications; they have not been implemented or validated.

1. Which joint distributions and dated constraints suffice for the four-settlement model? What counterexample forces additional state? *Candidate answer:* household types × wealth (§3), tested against age × wealth alone (§8).
2. What canonical allocation procedure preserves shared relationships and scarce resources regardless of refinement order, without generating everyone upfront? *Candidate answer:* a single owner for every unresolved quantity, with commitment records that constrain their endpoints (§4). Still open: symmetric couplings such as kinship across settlements.
3. What is the memory and update budget after observing thousands or millions of people, including their relatives and obligations?
4. What absolute error floor, sample size and performance budgets should be declared before the experiment? Does its detailed reference itself produce credible behavior?
5. Should the player inhabit an enduring institution, a dynasty, or an unconstrained experimenter role? What limits create meaningful local and national decisions?
6. How do visible daily routines relate to years of demographic change without separate or contradictory calendars? *Proposed:* temporal resolution is a second axis chosen by clock speed (§3). Still open: what the player sees while years pass, and whether a season of daily routine can be calibrated to the seasonal rule cheaply enough.
