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

A spatial hierarchy helps accounting, but trade, families, epidemics, political affiliation and knowledge form networks across it. A country is never literally an isolated unit.

Different resolutions share causal assumptions and accounting laws. They need not execute identical algorithms: detailed work and coarse production are different approximations of the same model, calibrated against each other. “Same rules” must not mean pretending an average worker behaves like a whole unequal society.

## 4. Crossing a resolution boundary

**Refine:** preserve the parent's totals and established history; allocate its unresolved state into children; generate a jointly feasible local history and current state; validate constraints; only then make that state authoritative. A stable world seed and stable identities make repeated requests reproducible. Independent random seeds alone cannot ensure compatible histories.

**Coarsen:** fold local stocks and distributions back into the parent, retaining identities, important relationships, durable events and obligations. Stop updating irrelevant motion and errands. Returning to a known person advances their life from retained state; it does not invent a replacement.

**Exchange:** goods, migrants, taxes, disease and military commitments cross between coarse and detailed areas through explicit timed transfers. Each transfer has one source, one destination and one settlement of its accounting; no duplicated people or resources.

**Time:** all resolutions share world dates. A coarse update may cover a longer interval but must honor intervening interactions before advancing beyond them. Zoom cannot create a second calendar. How historical years coexist with visible daily routines remains a major design decision.

**Failure:** if no feasible refinement exists, report the unresolved constraint and keep the coarse state intact. Never silently rewrite established history to make the new scene work.

## 5. History worth remembering

Keep the causal skeleton continuously: wars and their regional consequences, harvest shocks, migration flows, policies, construction, epidemics, technological change and demographic transitions. Retain enough temporal information that a current snapshot does not have to explain an entire century by invention.

Not every reconstructed person needs a diary. Most need a consistent age, household, occupation, assets, relationships and a few consequential life events. More detailed biographies should be justified by play. A generated explanation is not evidence that the simulator ran that event.

LLMs may render accounts or suggest candidate stories, but deterministic validated machinery owns authoritative state. The simulation and reconstruction must work offline. An LLM cannot repair a population mismatch with prose.

## 6. The player's experience

Start from a question rather than a zoom animation: Why is this country's output falling? Follow the problem to a city losing skilled households, then a family weighing migration, then the person whose apprenticeship was interrupted. Change an institution or intervene locally, advance time, and see who benefits and how the larger figures change.

Observation should not grant prosperity, change random outcomes by rerolling, or erase people. Camera focus and simulation importance are distinct: an offscreen war or followed person's crisis may need more detail than an uneventful visible district.

The player role is still open: observer and experimenter, enduring will of a society, or a succession of embodied people. These are materially different games. First prove that moving between scales answers useful questions; avoid designing three separate control schemes before that works.

## 7. What we preserve and what changes

Preserve the existing emphasis on explainable human rules, material constraints, policy-driven divergence, data-defined parameters and readable causes. Preserve deterministic simulation without mandatory LLM calls.

Reconsider immortal individuals, compressed chronology, settlement-only accounting and explicit per-person simulation as the sole source of truth. A whole-history world probably needs aging, birth, death, inheritance and institutional continuity. Existing city systems are a laboratory and a possible detailed solver, not proof that they can be wrapped in a country object unchanged.

Non-goals for the first version: every historical era, a literal simulation of every human, a complete diary for everyone, and perfect equality between all possible resolution schedules.

## 8. Evidence before scale

Build a small experimental world: two regions, several settlements, a limited economy, demographics and migration. Compare an always-detailed reference with a coarse run that repeatedly refines and coarsens settlements.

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

## 9. Open questions for the brainstorm

1. What must be continuously retained to make a city's or person's past feasible without paying the cost of simulating them?
2. How much does observing someone commit us to storing and updating forever? What can remain compressed?
3. How do we prevent zoom order from creating different worlds when two generated families share relatives?
4. What is the smallest economically meaningful vertical slice, and what result would falsify the idea?
5. Which player role and timescale make this a compelling game rather than merely an impressive simulation viewer?
