# A model of the tribe as a society: needs, capital and levels

Draft 5, 2026-11-26. A model to get right before any code. Draft 1 (`economy.md`)
modelled the food economy; draft 2 made food one case of a general model; drafts 3 and 4
fixed its units and double counting after two reviews; draft 5 is a two-model brainstorm
(claude and pi, three rounds): R as the food share, a budget that multiplies
to ×3, order's two thresholds, a growth channel, food's two-window allocation weight,
health's climb as care; then a pass against the other docs (walking's hunger, the City
row, culture packs and the budget). §13 lists what is settled and what is open. §14 logs
what building it found; §15 plans households, each family acting in its own interest.

The question: as the tribe learns, fewer hands are needed for food, and the freed hands
make the tribe richer, healthier, safer, better kept. How much richer, at what cost, and
what makes a tribe climb from a band to a town instead of only growing bigger? One set of
parameters, from which the levels emerge.

**This is a gameplay curve, not history.** Pre-industrial societies kept 60-80% or more
of their labour on food even in early towns. The model lets productivity climb faster
(one food worker feeds ~1.5 people in a band, ~4-5 in a town) so progression is visible.

## 1. The shape of the model

```
   LAND (natural)   CAPITAL (buildings, goods)   KNOWLEDGE (methods)   SKILLS   ORDER (social)
          \                    |                        |                /          /
   LABOUR (hands) --> TIME BUDGET (a day: rest, meals, walking, WORK) --> production formula
                                               |
          supply to nine NEEDS: food, shelter, warmth, health, safety, order,
                               knowledge, comfort, spirit
                                               |
                         COVERAGE of each need: C = S / D (no units)
                                               |
          six CHANNELS: mortality, growth, labour, consumption, losses, contentment
                                               |
          END STATE: people (born, dead, come, gone), output per head, standard
                                               |
     feeds back: people are hands and demand; some demand grows faster than people
     (scale); output builds capital; the standard drives births and migration
```

Six ideas carry it:

1. **Labour is the one scarce input**, counted in person-days. Every need is met by
   hands, directly (a healer) or through what hands made and keep up (a hut, a tool).
2. **A day is a time budget.** Work is what is left after rest, meals and walking; the
   walk is the cost of distance, paid in time (h) and in hunger (c), and nowhere else (§2).
3. **Every need has the same shape**, in its own unit: demand, supply, coverage, benefit
   (§4, with the unit table in §4.1).
4. **Every effect goes through six channels**, each counted once (§5).
5. **Some demand grows faster than people** (§6): the cost of scale.
6. **A level is a regime with one binding constraint** that the next level's methods
   relax (§7). Between levels the tribe meets a ceiling, not a timer.

## 2. Labour, time and consumption

- **N, the people.** A unit in the simulation is one person (no ageing), who belongs to
  a family (families.md). **N always counts these units**, children included, and every "per
  head" in the model is per unit. Workers are the units of working age who are not sick,
  badly hurt or away; **d** is computed inside the simulation from those counts, not an
  abstract demographic multiplier.
- **Consumption**: hunger falls 0.33 a second (~30 a 90 s day) and a 3-food meal fills 30,
  or 38 once the tribe has fire, so **a grown-up at rest eats ~2.3 food a day** (~3 before
  fire). **Walking adds hunger** (`survival.walk_hunger`, 0.004 a pace at ~58 paces a
  second): a working grown-up who walks ~60% of their working time eats ~25% more. So the
  working figure is **c ≈ 3 food a day** (to be measured, §12), ×1.25 in winter; a child
  eats 0.6 of the hunger at rest. ~25 food a year (8 days). (The old city plan's "2.3 food
  per person per day" is the at-rest figure.)
- **Dependants**: children, the sick and the badly hurt eat and don't work. **d** =
  adult-equivalent mouths per worker — (grown-ups + 0.6 × children) / workers — ~1.2-1.4
  in a growing tribe (a child's mouth is 0.6, so d sits a little under people-per-worker).
  Health and safety move d. Workers are counted directly (above); d is for eating —
  food's demand, R and the stores (§3.2, §4.1) — never for the worker count.
- **The time budget of a working day** (seconds of a 90 s day):

  `H_awake = 90 - rest` (~70) → `H_work = H_awake - meals - life` (~55) → `h = H_work - walk`

  **h** (time actually at work) is an **output**, not a parameter. **Base rates are per
  second at work**, so they never include walking, and h changes only through the walk
  (or a longer working day: lamps for indoor work). Today the walk is 58-65% of working
  time (measured): h ≈ 20-25 s.
- **The walk** = trips × distance / speed. Distance grows with the settlement's spread
  (radius ∝ √ of its built area, ∝ N^0.35 under §6's density assumption) and with how far
  out the work is: the worked land grows with people, so its radius ∝ √N (the nearest
  land is worked first). Roads (speed), oxen and carrying frames (load, so fewer trips),
  granaries by the fields and workshops at home (distance) shorten it. **Transport is
  not a need**: it is the walk term of every kind of work, and its methods raise h.
- **Every need is reckoned in person-days of work** through its labour cost (§4.1), so a
  town's economy is one budget of hands: the share of them that goes to each need (§8).

## 3. The factors: capital and labour

Five kinds of capital multiply what a second at work yields. Each grows and decays,
which is what makes it a stock worth building and keeping.

| Capital | What it is | Grows by | Decays by |
|---|---|---|---|
| **Natural** | wild food, game, forest, soil, fish, finds, within reach of home | regrowth (bushes, herds) | harvest (diminishing returns), over-harvest (depletion), clearing |
| **Physical** | buildings, goods in use (tools, pots, cloth, weapons) | building, making | age, wear with use, fire, raids |
| **Knowledge** | methods (techs) and techniques (inventions), held by people | practice → insight, teaching, lore | the death of its last keeper, unless codified |
| **Human** | skills (levels, ranks) | practice, a trade done all day, teaching | death, departure |
| **Social** | order, trust, bonds | keepers of order, festivals, shared hardship | crowding, strife, unfairness |

**One production formula for every kind of work** (food, building, making, healing,
guarding, teaching), per second at work:

`rate = base(method) × known × products × skill × techniques × culture × land`

and output per person-day = `rate × h`.

- **base(method)**: knowledge opens a way of working and sets its rate: the steps between
  levels (gathering → fields → the plough → irrigation).
- **known**: 1 for a worker who knows the method (`evo.knows`), **0.5** for one who
  doesn't: they pitch in clumsily while they learn (§13).
- **products**: the coverage of the goods this work uses (tools for fields and building,
  weapons for guarding, medicine for healing), capped by its budget share.
- **skill**: one concave curve for all work, **×1.0 at level 0 to ×1.4 at level 10**.
  Specialists sit near the top: the gain from the division of labour.
- **techniques**: know-how inventions (smoking meat, bone setting), small and permanent.
- **culture**: a tradition's leaning, ×1.0-1.2 on one kind of work.
- **land**: the natural capital drawn on, with diminishing returns (§3.2).

**The productivity budget.** From band to town, food output per worker-day rises ×3
(R 1.5 → 4.5, §7), so **the sources must multiply to 3**, not each be tuned on its own.
The central allocation:

| Source | Band → town | Note |
|---|---|---|
| methods | ×1.6 | fields, the plough, irrigation |
| products | ×1.3 | stone then bronze tools at full coverage |
| skill | ×1.2 | the typical food hand's factor rising ~×1.08 → ~×1.28: a band generalist to a town hand at its trade (specialists sit higher still) |
| techniques | ×1.05 | small, many |
| culture | ×1.0 on average | a tradition is a *leaning* (×1.2 on one kind of work, nothing on the others), not a general gain |
| the walk (h) | ×1.15 | walking from ~35% to ~25% of work time (§6) |
| **product** | **×3.0** | |

Each source is capped at its share; a config whose product drifts from ×3 by more
than ±0.3 is a config error the calculator reports. (Draft 3's ranges multiplied to
×2.7-4.6, ×3.6 in the middle: too loose to tune by.)

**Culture packs draw on the same budget.** A pack's inventions, foods, finds, boons and
tales change work rates through the shared effects (`docs/CULTURES.md`: `gather`,
`yield`, `work`, `build`...), and CULTURES.md asks for 1.2-1.4× per invention. Five such
gathering inventions would multiply to ~×3 on their own, the whole climb. So a pack's
effects are counted in the share they belong to: an invention that is a product (§9) in
the products share, a technique in the techniques share, a boon or a tale in culture.
The calculator reads the pack as well as the base game and reports a pack whose effects
push a share past its cap, as `check_culture.gd` reports a malformed one. Packs keep
their character (a fishing people's hooks are strong) because the cap is on the share,
not on each entry: one strong fish hook fits, five gathering bonuses don't.

**known and land are not sources of the climb.** The budget assumes known = 1 (the
level's food hands know its methods) and the land factor held constant, not depleted.
Both are ways to *lose* the climb — an unknown method works at 0.5, tired land at less —
and the calculator reports them as shortfalls, never as productivity.

### 3.1 Capital is not a need: its upkeep is charged to the need it serves

Tools, pots, huts and walls are not needs of their own. Each capital stock has a
**derived demand**: what keeping it at its target takes,

`upkeep hands = (stock × decay + growth of the target) / make rate`

and those hands are **counted in the need the capital serves**: knappers making farm
tools are food hands, builders of huts are shelter hands, smiths making spears are
safety hands. So every hand belongs to exactly one need, and the share table (§6) adds
up.

**Tools that make tools.** Toolmakers use tools too, so the tool economy is a fixed
point: more tools → faster toolmaking → more tools. It is bounded because the products
factor is capped at its budget share (×1.3 for farm tools at full coverage) and one
maker supplies many users (payback > 1, §8);
the calculator solves it by iteration.

**A building is one of two things, never both**: the **capacity** of a stock need (beds
in huts, the stores of a granary, a fire's warm places) or a **multiplier** in the
production of a flow need (a wall multiplies each guard, a temple each shaman, a
workshop each maker).

### 3.2 Land: why one farm feeds only so many

- **The labour limit**: a worker makes F food a day (rate × h), enough for **F / c
  mouths**. Since each worker comes with d mouths (themself and their share of the
  dependants), one food worker carries **R = F / (c × d)** workers with their families.
  R is the inverse of the food share: **food share of the hands = (1 + m) / R**, where m
  is the margin for spoilage and the winter store (~0.05-0.1). The share table (§6) and
  the R bands (§7) are the same numbers read two ways: R 1.5 → ~70%, 2 → ~53%,
  3 → ~36%, 4.5 → ~24%.
- **The land limit**: a source yields at most **Y** food a day however many work it (a
  bush regrows only so fast, a field holds only so much soil). The land within reach of a
  settlement holds at most **K = ΣY / c** people: its **carrying capacity**.
- **Diminishing returns** on the same patch: the n-th hand adds less than the one
  before, approaching Y. And the nearest land is worked first, so each new field or patch
  is farther out (the walk, §2).
- **Depletion**: over-harvest past regrowth degrades the patch (game thins, soil tires)
  until it is rested (fallow) or left. Bounded: a patch recovers when rested.

**The farm.** How many people live on one field with one farmer has two numbers:
`min(F, Y_field) / c` mouths, or R families' workers. With the design's numbers
(c = 3, d ≈ 1.25) one farmer on one family plot feeds ~2.6 mouths at the camp level
(F ≈ 8; R ≈ 2.1), ~3.9 in a village (F ≈ 12; R ≈ 3.2), ~5.9 in a town (F ≈ 18; R ≈ 4.8),
mouths counted with the farmer's own family among them (§7). More hands on a field get
closer to Y_field, at less each.

Today a field yields food on its own, worked or not (~3 people fed per field with no
hands). In the model that goes: food is work on land, under both limits.

**Foraging has a low K.** Wild food regrows slowly; the band strips what is near, walks
grow, output falls. That is what pushes a growing band to fields, and what makes moving
on or farming a real choice.

## 4. A need

Nine needs, each with the same parts:

1. **Unit**: each need has its own (§4.1). It is either a **flow** (food a day, care-days
   a day) or a **stock** (beds, warm places, defence strength).
2. **Demand D** in that unit, growing with the people it serves, for some needs faster
   than people (§6), and with the level's wants (§10).
3. **Supply S** in the same unit, from workers (a service), goods (that wear) or
   buildings (capacity, or a multiplier on workers: §3.1). A stock need's supply is the
   capacity standing; its labour is building and upkeep.
4. **Labour cost l**, in **person-days per unit of supply**: `l = 1 / (output of one
   person-day)` = `1 / (rate × h)` for a worker's own output (in the need's unit per
   second at work, times seconds at work a day). For a service, a person-day's output is
   the people it serves a day (`span`, patients, pupils, congregation); for a stock, it is
   the units a person-day builds and keeps up. A flow's S is per day, so **hands for a need
   = S × l** is in person-days per day = workers; a stock's hands are its upkeep and growth
   (§3.1) × l. Summed over needs, the hands are the workers of §2 — the 100% of the share
   table (d is mouths for eating, not the worker count). This is the one conversion
   between a need's unit and person-days, and h lives only inside it.
5. **Coverage C = S / D**, a pure number. Above 1 is surplus, with no further gain.
   **A storable need has two coverages**:
   - **C_now** = `(stores + S_today) / D_today`: what is there to eat now. It drives the
     channels (mortality, contentment) and the hardship (famine).
   - **C_horizon** = the **lowest running coverage over the horizon**: for each day ahead,
     (the stores, spoiling, + the expected supply up to that day) / (the demand up to that
     day), at its worst day. A ratio over the whole window would hide a gap in the middle
     (the fields' spring yield counted against the winter before it), and the stores
     spoil while they wait (§14). It is an **anticipation signal
     only**: it drives no channel and no hardship — it enters food's allocation weight as
     the horizon window's term (§8) and sets the food security that births need (§10).
     The **harvest window** is the last season in which the fields and the wild yield
     before one in which they don't (autumn, with the seasons as they are; the hunt,
     fishing and the pens yield through the winter, which is what makes them the
     winter's sources, §8). The horizon rolls **through the next lean season, to its end**
     (the first day after the season that follows the harvest window), clamped to 6 days:
     from summer it sees the coming winter, in winter it reaches only to spring. Because
     C_horizon is the worst day's coverage and credits the harvest to come, summer pulls
     hands to food only when the harvest won't carry the winter; an earlier horizon that
     ended at the harvest left summer hands idle while winter went short (§14).
6. **Benefit B(C) = 1 - (1 - C)²** for C < 1, 1 above: concave, the first healer matters
   most. **Each channel the need feeds takes the shortfall `1 - B(C)` smoothly**: no
   cliff anywhere in the rules.
7. **Hardships** (famine, an epidemic, strife, a raid that breaks in) are discrete
   events, in two tiers:
   - **Friction**: the smooth channel penalty `1 - B(C)` begins as soon as C < 1. A
     minor deficit is felt, never a disaster.
   - **Hardship**: an event becomes possible only below **C_floor ≈ 0.6** (0.5-0.7 per
     need); its rate rises linearly from 0 there to its maximum at C = 0, and the director
     paces it as now. For food, famine needs C_now < C_floor, and its warning (an alert, the
     council) comes when C_horizon falls below a safety buffer.

   The channel penalty and the event rate are the only two ways a shortfall acts.

### 4.1 The unit table

| Need | Kind | Unit | Demand D | Supply S | Labour cost l | Channels |
|---|---|---|---|---|---|---|
| **Food** | flow, storable (C_now, C_horizon) | food / day | c × d × workers × season × cooking (the cookhouse lowers c; a child's mouth is 0.6 of c, folded into d, §2) | Σ food workers × rate × h, bounded by land (Y) | 1 / F, F = rate × h | mortality (starving), growth (births' food security: C_horizon), consumption (cooking), losses (spoilage: pots, granaries), contentment |
| **Shelter** | stock | beds | N × (1 + margin) | Σ `cap` of homes standing | build + upkeep per bed | growth (births need beds), health (crowding raises sickness incidence), contentment |
| **Warmth** | flow, seasonal | warm person-hours / day in the cold | N × hours of cold exposure × cloth (cloth lowers exposure) | warm places of fires and hearths × hours; fuel | wood per warm hour / wood rate | mortality (freezing), labour (the cold slows) |
| **Health** | flow | care-days / day | cases (incidence × N, raised by density, crowding, hunger, cold) × care per case (a level's want, §6) | healers × patients per healer-day × medicine | 1 / patients per healer-day | mortality, labour (sick days, and d) |
| **Safety** | stock against a pressure | defence strength (the same unit as a war band's strength) | max(vigilance, expected threat): the strength of the band likely to come over the horizon (`rivals.gd`'s threat query), and never below a vigilance floor per head | strength standing: guards on hand × arms × skill × walls (a multiplier), decaying (training lapses, walls age) | 1 / strength a person-day trains and keeps up | losses (raids), mortality |
| **Order** | flow | order-work / day (disputes, coordination) | coordination `a_c × N` once a Steward exists (camp and up; the band shares the role) + disputes `a × max(0, N - N₀) × (N / N₀)^k` past the face-to-face limit (§6) | whole keepers × span — an informal keeper's span shrinks past N₁ ≈ 150, an institution's doesn't; the Code multiplies span (§6) | 1 / span | labour (waste), losses (strife), contentment |
| **Knowledge** | flow | teaching-days / day | learners (children, newcomers, new methods × people to learn them) × days to teach, plus keepers wanted per method | teachers × pupils each; codification ends the keepers' part | 1 / pupils per teacher-day | labour (the `known` factor), losses (a method lost) |
| **Comfort** | flow (goods wear) | wanted goods / day | N × the level's wants × wear | makers × rate | 1 / F_maker | contentment |
| **Spirit** | flow | rite-hours / day | N × the level's wants | shamans × congregation × temple | 1 / congregation per rite | contentment (and devotion) |

**Safety: a stock against a pressure.** Its C compares two strengths in the same unit:
the defence standing now (S, a stock that decays without upkeep) against the strength of
the threat expected over the horizon (D, a pressure that rises with our wealth and the
clans' state). So C = S / D is a ratio of strengths, not of rates. Two things keep a safe
town vigilant: D never falls below a **vigilance floor** per head (a watch is kept even in
peace), and S decays, so upkeep goes on at C ≥ 1; and as raiders grow, D rises and C
falls, pulling hands back before the raid comes. **The boundary**: the threat pressure
(how often and how strong raids come, from our wealth and the rivals' state) stays in
`rivals.gd` as a threat query; this model owns how the tribe prepares for and absorbs
it (guards, walls, weapons, coverage, raid losses).

### 4.2 Counting each effect once

The rules that keep the model from double counting:

1. **Each supply serves one need.** The cookhouse is food (it lowers c); pots and
   granaries are food (losses: spoilage, capacity); cloth is warmth (it lowers exposure);
   tools serve the need whose work uses them. **Comfort** holds only goods whose sole
   effect is contentment (ornaments, decor, fine wares), so a cooked meal is not also a
   comfort.
2. **Capital upkeep is charged to the need it serves** (§3.1).
3. **Walking has two costs, each counted once**: the time it takes, in h (§2), and the
   hunger it adds, in c (§2). They are different effects (a working day lost, food eaten),
   so a road that shortens the walk pays twice, once in each. Nothing else charges for
   distance.
4. **A shortfall acts only through its need's listed channels** (§4.1), smoothly by
   1 - B(C), plus its hardship's event rate.
5. **Crowding is a link, not a double cost**: shelter's shortfall raises health's
   *demand* (incidence); it doesn't also hit mortality directly.

## 5. The six channels and the end state

| Channel | What it changes | Fed by |
|---|---|---|
| **Mortality** | deaths a day | food, warmth, health, safety |
| **Growth** | births, families who leave, migrants who come | shelter (births need a bed), food (security: C_horizon), the standard (§10) |
| **Labour** | hands (sick days, d) × how well they work (`work_mul`) | health, warmth, order, knowledge |
| **Consumption** | food and goods used per head | food (cooking, spoilage) |
| **Losses** | capital destroyed: raids, fires, strife, rot, a method forgotten | safety, order, knowledge, food (spoilage) |
| **Contentment** | mood: the standard against what is wanted (§10) | food, shelter, order, comfort, spirit |

The end state is three numbers: **people** (moved by mortality and growth), **output
per head** (the value of a person-day, at trade prices; moved by labour, consumption and
losses), and **the standard** (§10; moved by contentment). The channels make needs
comparable: their values are what the tribe weighs (§8).

**Growth is a channel of its own** (draft 3 had five): beds gate births, food security
and the standard set their pace, and none of those is a death, a loss of work or a mood.
Without it, shelter's effect on the end state had nowhere to go but "contentment", and
the birth response (§10) had no place in the allocation's values.

## 6. Scale: demand that grows faster than people

Each need's demand per head can rise with size:

`D(N) = a × N × (N / N₀)^k`

**a**: the need per head at the reference size N₀; **k**: its scale exponent (0 = in
step with people). Three rows swap N for what the need really scales on — order: people
past the face-to-face limit; health: density; safety: wealth — but the shape
a × X × (X / X₀)^k is the same.

| Need | k | Why |
|---|---|---|
| Food, shelter, warmth, comfort, spirit | 0 | each mouth, bed, warm place the same |
| Health | 0 on N; ~0.5 on **density** | incidence rises with residents per settled area, not with N itself. Density comes from the layout (and rises past the beds as crowding, §4.2), so a town that spreads out pays in the walk instead of in fevers. The calculator assumes settled area ∝ N^0.7 (density ∝ N^0.3) until the layout is measured. Composed: per-head incidence ∝ density^0.5 ∝ N^0.15 — only ~×1.6 from band to town, so health's cost of scale is mild while the beds keep up (crowding, §4.2, is what makes a village feverish) and the walk carries the rest |
| Order | see below | the face-to-face limit |
| Safety | ~0.3 on wealth | a richer tribe draws more raiders and coalitions |
| Knowledge | ~0 on N | grows with methods held and learners, not with size itself |
| (the walk, in h) | ~0.5 | the trip to work lengthens with the worked land's radius (∝ √N: each person needs constant land); trips inside the settlement grow slower, ∝ √(built area) ≈ N^0.35 under the assumption above |

**Order: one threshold on demand, one on supply.** The two thresholds of §13 are
different things and sit on different sides:

- **Demand** begins at the face-to-face limit N₀ ≈ 50 and grows faster than people past
  it: `D_order = a × max(0, N - N₀) × (N / N₀)^k`, k ≈ 0.5. It is continuous at N₀ (no
  jump in disputes when the 51st person is born).
- **Supply** is keepers × span, and **span depends on the kind of keeper**: an
  informal keeper (an elder, the Steward) keeps order among those who know them, so their
  span shrinks past N₁ ≈ 150 (`span_informal × (N₁ / N)` above N₁); an institution (the
  Council Ring, the Tribal Code) has a span that doesn't shrink. So past ~150 a tribe
  without institutions needs ever more keepers for the same order: the village → town
  step is a change of method on the supply side, as every level's step is.

  Keepers are whole hands: the band has none (order is shared), and the first is the
  Steward, whose one hand in ~38 workers is the camp's ~2%. That hand is not outside the
  needs (every hand belongs to one, §3.1): order's demand has a second, small term,
  **coordination**, `a_c × N` from the first Steward on (laying out work and sites,
  advising: the allocation's own running cost), beside the dispute term that starts at
  N₀. At the camp coordination is all of order; past it the dispute term grows past the
  coordination one (where exactly is a fit). The Council
  and the Code must multiply an informal keeper's span about ×1.4 to hold the town near
  9%; without institutions the order share passes 3× the village's by N ≈ 300 and 8× by
  N ≈ 500: the ceiling.

**Why health's share still climbs ×9 when its incidence climbs ×1.6.** Health's hands go
from ~1% to ~9% (the share table below) while per-head incidence rises only ~×1.6 with
density. The rest is not scale but **care becoming possible and wanted**: a band has no
healer's method (its sick rest and recover or die, coverage near 0, its cost paid in
mortality), and **care per case** is a level's want like comfort's (a band expects rest
by the fire, a town a healer's days). So health's demand is
`incidence(density, crowding) × N × care_per_case(level)`, and care per case rises ~×5
band → town. This keeps density mild, as the brainstorm found, and puts health's climb
where it belongs: in what the tribe has learned to do for its sick. The mortality
channel's rate is fitted so the band's near-zero coverage is a slow cost in lives, not a
collapse — its sick mostly rest and recover — and the share table's 1% is the gathering
of simples and tending.

**Methods lower a (or lengthen span, or raise speed), never k.** The Code lets each
keeper serve more; a wall makes each guard worth more; roads make each trip quicker. A
tribe that grows without its level's methods is bigger and worse off.

**The share of hands per need** (design intent, the calculator's first target; every
hand in exactly one need, capital upkeep included). The sizes are the model's `N` from
`config/society.json` `levels` — the populations the calculator solves the year for; the
game's own gates (`reach`: 35 people, 16 beds, ...) are what a settlement must actually
show (simulation.md §13.1). One source, two readings:

| Level (size) | Food | Shelter, warmth | Health | Safety | Order | Knowledge | Comfort, spirit | Time walking (of work time) |
|---|---|---|---|---|---|---|---|---|
| Band (~20) | 72% | 15% | 1% | 5% | 0% | 3% | 4% | ~35% (foraging walks) |
| Camp (~50) | 53% | 16% | 3% | 7% | 2% | 5% | 14% | ~30% |
| Village (~150) | 36% | 13% | 7% | 10% | 5% | 7% | 22% | ~35% (spread, before roads) |
| Town (~500) | 25% | 12% | 9% | 11% | 9% | 7% | 27% | ~25% (roads, granaries) |
| City (~1,000, provisional) | 20% | 11% | 10% | 12% | 10% | 7% | 30% | ~25% (outposts' fields far out, roads) |

(The city's food share is below 1/R because ~10-15% of its food is bought or paid in
tribute, §7.)

The freed food hands become partly overhead (health, safety and order from 6% to 29%) and
partly a rising standard (comfort and spirit from 4% to 27%), while the walk first grows
with the spread and then falls with roads. That split is a design choice the calculator
will test (§12). Today's camp walks 58-65% of its working time: the model's target asks
the walk to fall by half through granaries, fields near home and roads.

## 7. Levels: regimes and their binding constraint

A level is the set of methods in use. In each one constraint binds first; the tribe grows
until it meets it (a **ceiling**: carrying capacity, or a need whose coverage falls toward
its floor), and the next level's methods relax it.

| Level | Binding constraint | The ceiling looks like | Methods that relax it | Food R |
|---|---|---|---|---|
| **Band** | wild food in reach (land, K) | walks grow, gatherers come back light, a lean season hungry | fields, fishing, stone tools | 1.3-1.6 |
| **Camp** | the winter (stored food) and food hands | an autumn rush, empty stores by late winter | pottery, granaries, smoking, the bone needle | 1.8-2.2 |
| **Village** | the walk, as the worked land spreads; health where the beds lag | fields far out, the day spent walking; fevers once crowding sets in | healers and medicine, oxen and the plough, roads, the cookhouse | 2.8-3.5 |
| **Town** | order (past ~150) and safety | waste, strife, raids on a rich town | the Council and the Code, walls, bronze, the warehouse, trade | 4-5 |
| **City** (~1,000) | the land in reach (K) again, now for fields, and the winter at scale | fields far past the wall, a winter that burns ~6,000 food, fires and plague in the crowd | outposts as farmsteads, roads, warehouses, trade and tribute (food bought with surplus), irrigation | ~5 |

The city is the game's goal (VISION.md; the City victory), so the model must
reach it, but its row is provisional: the first cut is tuned to the town, and the city
row is checked once the town's numbers hold. At the city the land limit returns: a
thousand people need more fields than the village's reach holds, so food comes from
outposts and from outside (trade, tribute), and that share is food the tribe's own hands
don't make (R counts only the tribe's food workers; bought food lowers the food share
without raising R).

- **Growth is bounded per level**, not by a timer: under a rising ceiling for a tribe that
  learns, at a ceiling for one that doesn't.
- **Climbing is the game**: which constraint to relax next, and how to carry the cost of
  scale meanwhile.

## 8. Allocation: where the next hand goes

**One rule for everyone, the invisible hand.** A need's weight per hand is its **price**:
what one more hand's work there gains the tribe. It falls smoothly to 0 as the need is
covered, so a good in plenty is worth nothing. **Every person works where their hand is
worth most: the price times their own productivity at it** (their skill, and their trade's
edge at their own trade). There are no special cases for a woodpile or a craft: a master
woodcutter turns to food when wood is piled high (wood is worth nothing, food a lot), and
keeps to the trees while wood pays them at least as well as anything else (comparative
advantage). The Steward places the idle by this rule, quickly and counting each placement
before the next; a person with a trade goes to it by themselves only when it is their best
work; and with no Steward the idle choose their own work by it (more slowly). Wanted
behaviour comes from prices, never from a rule for one case.

The Steward's rule (a weighted gap) stays; the model derives its weights.

- **One more hand on a need** adds s units of supply (its rate × h, in the need's unit).
- **Its gain is the actual rise in benefit**, not the slope:
  `ΔB = B(min(1, C + s/D)) - B(C)`, which is bounded by `1 - B(C)` (a tiny need can't
  pull more than what it lacks) and is **0 once C ≥ 1** (no negative weights, no
  over-investing). Food sums two such terms, one per window (below).
- **Its worth scales with the people it affects and with how much the need matters**:
  `weight = V_need × N_affected × ΔB`, where **V_need = Σ value(channel) × impact(need,
  channel)** over the channels the need feeds (per person; food's V splits by window,
  below). The **impact** is how much of the channel the need moves when wholly uncovered,
  against food's: no food kills everyone (mortality 1), untreated sickness far fewer
  (~0.15). Without it a need that merely *feeds* mortality weighs like food, and since a
  small need's per-hand gain is large, healers pulled hands from a starving band (§14).
- **The channel values** are what the tribe values: lives first, then output,
  contentment... The Council's policies set them (a war footing weighs losses and
  mortality from raids; a feasting tribe weighs contentment).
- The next hand goes to the greatest weight, recomputed after each hand (below). Concave
  B spreads hands across needs, and a shortfall pulls in proportion to how bad it is.
- **Payback**: a trade (a need's worker whose output is a multiplier, such as a
  toolmaker) is worth having when its hands free more hands elsewhere than it takes. The
  design band: **1.5-3×** at the trade's typical skill. Below 1 the trade loses hands;
  far above 3 one maker carries the town.

**Which windows the allocation reads.** Every weight is per day, and every need but food
has one window: today. Food has two (§4), and its weight is the **sum over its windows**,
each window pairing its own demand with its own supply — no window's demand is ever set
against another window's supply:

`ΔB_food = [B(min(1, C_now + s_now/D_today)) - B(C_now)] + [B(min(1, C_horizon + s_horizon/D_horizon)) - B(C_horizon)]`

**s_now** is what one more hand yields today (its rate × h). **s_horizon** is what
assigning it there adds to the horizon's supply — the persistence forecast's own
increment: the source's yield for every yielding day the hand would be held there (the
hunt held through the winter; a field through its harvest window, nothing past it). A
delayed payoff — work today, food months off — exists only under a crop cycle (below).
The four behaviours the design asks for:

- **A healthy winter**: both coverages ≥ 1, ΔB = 0, and the hands flow indoors (the
  winter workshop, §12) even though the flow S_today < D_today *by design* — the stores
  are for that gap, and a planned draw-down is not a shortfall.
- **The autumn rush**: C_now ≈ 1 while C_horizon falls as the winter comes into the
  horizon — the horizon term pulls hands to whatever will fill the stores, hardest where
  B is steepest (short coverage).
- **Famine**: C_now < 1 — the now term pulls every source that yields.
- **Short stores in winter**: only the horizon term is live, and only sources yielding
  today gain — the hunt, the fishing, the pens, never the idle fields.

C_now still drives food's channels and famine; C_horizon the births and the horizon
term's pull. There is no storage term, no "productive days left", and no case that
divides by zero.

**Each window carries its own channels, so food is not counted twice.** Summing two ΔB
terms under one V_food would weigh food double against every other need whenever both
windows are short (a famine in autumn). So V splits by window: the **now** term carries
the channels a shortfall today acts through (mortality from starving, contentment); the
**horizon** term carries what a shortfall ahead acts through (growth: births' food
security, and the winter's mortality, discounted by how far off it is: `δ^(days ahead)`,
δ fitted). `weight_food = N × (V_now × ΔB_now + V_horizon × ΔB_horizon)`, and each
channel's value is used once. The horizon term's mortality is **anticipation, not a
second firing**: the channel itself fires once, later, on C_now, when the shortfall
arrives; the horizon weight only forecasts it, and **days ahead** is the days until the
forecast's stores first run dry — the horizon's end if they never do (a shortfall that
never empties the stores is a ration, not a famine). As the run-out day nears, the
discount lifts and the pull strengthens. Births are a rate, not a death, so growth
enters undiscounted. Consumption and
losses sit in neither V: they act through c, the margin m and the stores, not
through either window's ΔB.

**The expected supply inside C_horizon is a persistence forecast**: the food hands
assigned now, held at their current sources to the horizon, with each source's seasonal
yield applied (fields 0 in winter). The calculator and the game both use it, so neither
needs to know its own future plan; the calculator's periodic year then checks that the
forecast and the year it actually runs agree.

**No delayed payoff in the first cut.** Every food source pays as it is worked (fields
yield per worked second, times the season), so s_horizon is the persistence increment
above — s times the source's yielding days left in the horizon — and nothing more: a
field past its window, in winter, is credited nothing, however short the stores. A
**crop cycle** (sow in spring, tend in summer, harvest in autumn, the labour credited at
the harvest) is what a delayed payoff would be for; it is open (§13), not part of the
first cut.

**Why the credit is the whole increment.** The forecast counts a newly assigned hand
at its source for the whole horizon, so the hand's credit must too: at one day's s the
horizon term would be weaker, by the number of yielding days, than the C_horizon it moves,
and the autumn rush would under-fire against the daily needs. With the whole increment
the two windows' per-hand credits sit on one scale (s × days / D_horizon ≈ s / D_today).
The winter workshop does not depend on it: the coverage gate keeps hands indoors; the
credit only sets how hard the hunt pulls when the horizon is short. Holding a hand at its
source is the forecast's assumption, not the game's: hands are re-placed each stint, and
the calculator's drift report (§12) shows what the assumption costs.

**The next hand goes to the greatest weight, recomputed after each hand.** Not a random
pick in proportion to the weights (today's Steward): a proportional pick never equalizes
the hands' marginal gains, so the game settles at shares the model does not predict, and
the calculator would describe a society the game does not play. Spread comes from B's
concavity and the recompute (each hand lowers its need's ΔB before the next is placed),
not from chance; ties break by the nearest work. The calculator and the game use the
same rule. Herding is bounded by the recompute — a need takes hands only until its ΔB
falls level with the next-greatest weight — so a big single-day intake on one need means
a real crisis (a correct stampede), and the calculator reports the largest intake as a
check that it stays rare at the steady sizes.

**Why not a storage term.** An earlier draft folded anticipation into a daily demand
(`D_today` plus the stores' shortfall spread over the productive days left). It read the
stores' planned winter draw-down as a shortfall, so a tribe with full granaries kept
fishing to its land cap instead of working indoors, and it divided by zero when no
productive days were left. The two windows say the intent directly: no pull when both
are covered, a pull in proportion to the gap of the window that is short.

**Seasons move the allocation through s and D.** With the fields idle in winter, the
hands flow to what yields indoors (tools, cloth, teaching, rites). C_horizon falls as the
harvest window opens and the winter enters the horizon, so the rush begins before the cold.
No seasonal rule of its own.

## 9. Knowledge, inventions and skills, in one place

- **Knowledge = methods.** A tech sets a base rate (§3); per person, `known` (1 or 0.5).
  Teaching is the knowledge need; codification (totems, the Code) ends the risk of loss.
- **Inventions are techniques or products.** A technique is a permanent factor; a product
  (digging stick, fish hook, baskets, carrying frame, bone needle, the tools of the
  `tools` and `bronze` techs) is the know-how to make a good, whose effect comes from its
  coverage and which wears, so its making is upkeep (§3.1). The `kind` the game and the
  culture packs already use (`tool`, `goods`, `medicine`, and foods) says what an
  invention is *about*, not how it acts: a `tool` or `goods` invention is usually a
  product, a `medicine` is a product of the health need (medicine, made from herbs) or a
  technique (bone setting), a food (a way of preparing it) a technique. Each entry is
  marked one or the other; the kinds stay as they are.
- **Skills** follow one curve (×1.0 → ×1.4); a trade done all day climbs it fastest.
  Ranks cap it and open fine work (bronze needs `fine_craft`).

## 10. Wealth and the standard of living

- **Wealth** = the value of the tribe's capital: buildings at cost, goods in use, stores,
  knowledge (each method's value × the share who know it), skills, treasures, at the trade
  prices that exist. What the tribe *has*.
- **Output per head** = the value a person-day yields, over the tribe. What it *makes*;
  the best measure of its level.
- **The standard** = the coverage of the level's **wants**: the basic needs (food,
  shelter, warmth) and comfort and spirit. What life is *like*.

**Wants rise with the level**, so contentment is the standard against expectation: a town
living as a camp lived is unhappy. Rising wants are what keep freed hands busy.

**People respond to the standard, moderately**: births above subsistence, departures below
a floor, migrants when above the neighbours'; births also need beds and food security
(look-ahead food coverage). A moderate response lets the tribe enjoy stretches of
stability and accumulation instead of bouncing off famine and epidemic ceilings. The
growth channel's value is fitted to the same shape: births clear deaths by a little
while the ceiling is far, and sit level with them at it (§13).

**Ownership**: one communal store in the first cut; households keeping part of their
trade's output (a ranked culture: an incentive, and inequality as a cost on order) later:
planned in §15.

**Neighbours read wealth**: trade grows with it, and so do raids (safety's demand).

## 11. Feedback loops the model should produce

Without a rule of their own:

- **Growth**: surplus → standard → births → more hands and mouths → back toward the
  ceiling.
- **The poverty trap**: hunger → sickness → fewer hands (labour, d) → less food. Ways out:
  stores, a healer, help from outside.
- **Overshoot**: a fast-growing tribe meets winter or a fever above its ceiling and loses
  people back to it (kept rare by the moderate birth response).
- **The scale squeeze**: more people → more overhead → less for comfort → standard falls →
  mood and strife, until the next level's methods.
- **Over-harvest**: a band strips its reach → longer walks, depleted patches → farm or move.
- **Knowledge fragility**: few keepers → a death loses a method → its work at the
  unknown fraction, until taught again or codified.
- **The rich target**: wealth → raids → losses and a larger safety need.

## 12. The parameters, and the calculator

| Parameter | What it sets | Proposed |
|---|---|---|
| c, child eating, d | food a day (grown-up; child 0.6 of c); adult-equivalent mouths per worker | 3; 0.6; d ≈ 1.25 (children ~25%) |
| m, the food margin | spoilage and the store's buffer: the R ↔ share conversion (§3.2) | 0.06 to start (0.05-0.1) |
| the shelter margin | beds above N (guests, growth) | ~0.1 |
| the time budget: rest, meals, life; trips, distance, speed | h | from the day's parts; the walk from geometry |
| settled area ∝ N^0.7 (the density assumption) | health's density; the walk's settlement term | N^0.7 to start (open #4) |
| base(method) per kind of work, per level | the steps | from each level's R band |
| productivity budget shares | each source's part of the climb | §3 |
| known (unknown method) | learning | 0.5 |
| skill curve | the specialist's edge | ×1.0 → ×1.4 |
| Y and regrowth per source; depletion and rest | carrying capacity | foraging K ~30-40 per band's reach |
| a, k, N₀ per need | need per head; cost of scale; thresholds | §6 |
| order demand and supply: a_c, spans, N₁, the Code's multiplier | order's two terms (§6) | a_c fitted to the camp's 2%; N₁ = 150; the Code ×~1.4; spans to 5% / 9% |
| l per need, per level | labour cost of a unit (methods lower it) | from the share table |
| B(C), C_floor per need | concavity; where hardships start | `1 - (1 - C)²`; C_floor ≈ 0.6 |
| food horizon, food safety buffer | anticipation; when food is "secure" | to the next harvest window, ≤ 4 days; buffer ~1.2 over the horizon to start (open #2) |
| δ, the horizon's daily discount | how much less a death ahead weighs than one today (§8) | fitted, ~0.7 to start (open #6) |
| vigilance floor per head | safety's minimum demand | to be set |
| the expected threat at each size | safety's demand beyond the vigilance floor | fitted to the share table's safety column; the game reads `rivals.gd`'s threat query |
| channel values | what the tribe values | mortality > labour, losses > contentment; fitted by the calculator; shifted by the Council's policies |
| wants per level (comfort, spirit; health's care per case) | the standard's bar, and health's care (§6) | 1.0 at the band, rising; comfort + spirit fitted to 4% → 27%, care per case to health's 1% → 9% |
| birth response to the standard | more people vs better lives | moderate |
| goods wear | how much upkeep capital takes | a tool lasts a few days |
| payback band | what a multiplying trade must earn | 1.5-3× |

**The calculator comes first**: a small script that takes this table and, for each level
and size (Band 20, Camp 50, Village 150, Town 500, and the provisional City 1,000 —
children ~25% at each, which sets d),
solves a **periodic steady state over
the year**: it runs the 8-day year season by season (each season's yields, hunger and
cold; the allocation of §8 within it; the tool fixed point of §3.1; the stores carried from
one season to the next) and repeats the year until it comes round the same (the stores
at the start of spring equal those of the year before). It prints:

- **year-averaged** shares of hands per need, h, R, K, coverage and the standard: what the
  §6 share table and the R bands are about (R is a year average, §2);
- **per season**: the same, so the rhythm shows (the autumn rush, the winter workshop,
  0% field hands in winter by design, not by error);
- **active-season R**: R in spring and summer alone, to check each food method's rate;
- where the ceiling is: the size at which a need's coverage falls to its floor;
- the largest single-need intake in a day (§8's herding check: with the recompute a big
  intake is a crisis response, not a bug — it should stay rare at the steady sizes);
- the persistence forecast's drift: where its C_horizon and the year actually run
  disagree, season by season (§8).

The share table (§6) is its first test. Growth is the game's channel, not the
calculator's: every solve holds N fixed, and the growth value fitted in §13 is checked
in play. Only once its numbers look right does the game
get measured against it.

## 13. Settled, and still open

What three reviews and a two-model brainstorm settled, by topic (the reasoning is in the
section named; `git log -p -- docs/society.md` has the argument):

**Scope and shape**

- **A gameplay curve**: R climbs 1.5 → 4.5 and the overhead (health, safety, order) takes
  ~29% of a town's hands, so growth feels like building a state (§6).
- **Nine needs**: transport is the walk term of the time budget (§2); water folds into
  health, trade into exchange and prices, law into order.
- **Six channels**: mortality, growth, labour, consumption, losses, contentment (§5).
  Growth (births, leavers, comers) is its own channel; its value is fitted so births
  clear deaths by a little while the ceiling is far and sit level with them at it; a
  culture that values numbers raises it, a leaning like §3's culture factor.
- **One communal store first**; households later (planned in §15).

**Units and counting**

- **N counts units** (each a person, children included); **d is adult-equivalent
  mouths per worker** (a child 0.6 of c); food's demand is c × d × workers (§2, §4.1).
- **l is person-days per unit**, `1 / (rate × h)`, so S × l sums to the workers (§4).
- **R is the inverse of the food share**: share = (1 + m) / R (§3.2).
- **The productivity budget multiplies to ×3 ± 0.3** with a central allocation per
  source; known and land only lose the climb, never make it (§3).
- **Every effect is counted once** (§4.2); capital upkeep is charged to the need it
  serves (§3.1); a building is a capacity or a multiplier, never both.

**Shortfalls**

- **Concave B** and **two tiers**: friction from C < 1, hardship events below
  C_floor ≈ 0.6 (0.5-0.7 per need), linear to their maximum at 0 (§4).
- **Safety** is a stock against a pressure with a vigilance floor; the threat pressure
  stays in `rivals.gd` (§4.1).

**Scale**

- **Order**: demand = coordination (from the first Steward) + disputes past N₀ ≈ 50;
  supply in whole keepers, an informal keeper's span shrinking past N₁ ≈ 150, an
  institution's not (§6).
- **Health** scales on density (mildly, ~×1.6 band → town); its share climbs through care
  per case, a level's want (§6). The village binds on the walk, and on health where the
  beds lag (§7).
- **The walk has two distances**: to the worked land (∝ √N) and inside the settlement
  (∝ N^0.35 under the density assumption) (§2, §6).
- **Land**: diminishing returns per hand on a patch and bounded depletion (§3.2).
- **Skill ×1.0 → ×1.4**; an unknown method at **0.5** (§3).

**Allocation and food**

- **Food has two coverages**: C_now drives the channels and famine; C_horizon (rolling to
  the next harvest window, clamped to 4 days) drives births' food security and the
  horizon term of the allocation (§4).
- **Food's weight is the sum of its two windows**, each pairing its own demand and supply
  and carrying its own channels (now: mortality, contentment; horizon: growth and the
  winter's mortality discounted by δ) (§8).
- **The horizon's supply is a persistence forecast**, and a hand's horizon credit is that
  forecast's own increment; no delayed payoff until a crop cycle exists (§8).
- **The next hand goes to the greatest weight, recomputed after each hand**, in the
  calculator and the game alike (§8).
- **Births respond moderately** to the standard, gated by beds and food security (§10).

**The calculator**

- **A periodic year**, season by season with stores carried over, reporting year-averaged
  and per-season shares, active-season R, ceilings, the largest single-need intake and
  the forecast's drift (§12). Channel values, wants per level, care per case, δ, the
  spans, a_c and the threat at each size are its fitted knobs.

**Other docs**

- The old city plan (`city_proposal.md`, retired to git history on 2026-11-28) built the
  city steps: its food numbers, Steward's picker and births by beds were replaced by this
  model; its walls, its mix of food sources and the 8-day year stand, and the City row of
  §7 is built on them.
- `CULTURES.md` describes the effects packs can use today; under this model their work-rate
  effects count against the productivity budget (§3) and inventions are marked technique
  or product (§9).
- The old simplicity audit's need rule and targets per role (simplify.md, in git history)
  were the first form of §8's allocation and of the needs' capacities; how the model became
  code is logged in §14, and what is left is ordered by [vision_plan.md](vision_plan.md).

**Still open:**

1. **The fitted values**: the channel values and the wants per level that the calculator
   finds. Do they look like a society we recognise (is a life worth a sensible amount of
   output)?
2. **The safety buffer for food**: how many days of eating ahead is "secure" (for the
   warning and for births)?
3. **C_floor per need**: one value (0.6) for all at first, or per need from the start?
4. **The density assumption** (§6): settled area ∝ N^0.7 is a guess; the layout's real
   growth (rings, then the grid) decides how much health costs a town.
5. **A crop cycle** (§8): sow in spring, tend in summer, harvest in autumn, the labour
   credited at the harvest. With the persistence credit, pay-as-worked fields already
   give the autumn rush its strength, so its remaining value is making sowing a decision
   (and the harvest a labour peak). **Recommendation**: leave it out of the first cut and
   decide after the calculator, on whether the year's rhythm reads in play without it.
6. **The horizon's discount δ** (§8): its value (~0.7 a day to start). Days ahead is the
   days until the forecast's stores run dry (the horizon's end if they never do), so δ
   is how much less a death at the run-out day weighs than one today. If V_horizon
   cannot fill the stores in one autumn at a sane δ, the Council's policies are the
   lever, not a steeper δ.
7. **Culture packs and the budget** (§3): checked per pack against the shares, or with
   some headroom for a pack's character (a share may run ×1.1 over its cap)?

## 14. What the calculator found (step 0, 2026-11-26)

`tools/society_calc.gd` solves the periodic year for each level of `config/society.json`
(`-- --seasons --sweep --fit --no-institutions`, ~1 s). Its first runs corrected the model
in four places (now in the sections above) and set the first parameters:

1. **A need's value needs its impact** (§8). With V the plain sum of channel values,
   health weighed like food (both feed mortality) and, being small, won every hand: the
   band put 7% on health and starved. V = value × impact fixed it.
2. **C_horizon is the worst day's coverage, with spoilage** (§4). The window's average
   credited the spring yield against the winter before it, so autumn read covered and
   winter starved (lowest C_now 0.5-0.7 at every level).
3. **The horizon runs through the lean season** (§4). Ending at the harvest left 4-15%
   of the hands idle in summer while the winter went short; δ (0.7-1.0) changed nothing.
4. **Small tribes split their days**: the calculator places hands in quarter days, or a
   band's single healer is 7% of its hands.

The first parameters (`config/society.json`), year averages:

| Level | R (band) | Food share (target) | Lowest C_now | Ceiling | Notes |
|---|---|---|---|---|---|
| Band 20 | 1.37 (1.3-1.6) | 69% (72%) | 0.51 | ~20 | a band without pottery loses 22% of its stores a day and lives on the winter hunt: at its ceiling at 20 |
| Camp 50 | 2.31 (1.8-2.2) | 46% (53%) | 1.00 | ~100 | R a little high: the food base or the camp's factors may come down |
| Village 150 | 2.94 (2.8-3.5) | 36% (36%) | 1.00 | ~300 | order rises from 5% to 12% by 300 without institutions: the step to the town |
| Town 500 | 5.09 (4.0-5.0) | 20% (25%) | 1.00 | above 1,500 | the winter workshop shows (winter: food 13%, 13% free); order 7% (target 9%: the Code's ×1.4 is generous) |
| City 1,000 | 4.34 (4.5-5.5) | 21% (20%) | 1.00 | ~2,000 | the fields' land limit binds, as the City row says |
| Town without the Council and the Code | | | 0.86 | ~625 | order takes up to 26% of the hands, then is abandoned (coverage 0.08): strife |

Also found:

- **Tools pay only from a ×1.25 factor up.** A tool lasts 4 days and a toolmaker makes 2.5
  a day, so tools cost 0.1 of a hand per food hand; at the camp's ×1.1 the payback is 0,
  at the village's ×1.2 it is 1.0, at the town's ×1.3 it is 2.0 (the band 1.5-3). So a
  worn good is worth having only where its factor clears ~1.25: either the stone tools
  stay a flag at the camp (a worn good from the village or the town), or the camp's
  products share is raised. Open #8.
- **Spoilage before pottery is the band's limit**, more than land: at 22% a day no band
  carries stores through a winter, so the winter sources (the hunt, fishing) must feed
  it; the game keeps the first 30 food from spoiling, which the calculator now does too.
- **The budget holds**: band → town multiplies the food worker's day ×2.99 (test_society_model).

**Still open (from the calculator):**

8. **Tools as a worn good**: from which level (open above)?
9. **The band's winter**: accept that a band of 20 is at its ceiling (the push to
   pottery and fields), or give it winter sources enough to sit below it?
10. **The fit**: `--fit` prints the hands per head that land the share table; the
   camp's and the town's comfort+spirit come out above their targets (21% vs 14%, 32% vs
   27%) because their R runs high. Tune R first, then fit.

### 14.1 The game measured (step 1, 2026-11-26)

`tools/metrics.gd` now prints a society report (a grown-up's day, the share of hands per
need by `config/society.json jobs`, food in and out by source from the sim's new food
ledger, `sim.food_summary()`). Two steward games, 12 days, The Ford (~19 people, 15
grown-ups):

| | The game | The model's band |
|---|---|---|
| A grown-up's day (s of 90) | asleep 15, meals 10, idle 4, walking at work 34, at work 28 | at work ~36 |
| The walk, of work time | 55% | 35% |
| Food a hand-day | bushes 24, mushrooms 20, tubers 22, a kill 54, a worked field 15.5, a dock 6.9 | ~6 |
| R | ~6 | 1.3-1.6 |
| Food share of hands | 43% | 72% |
| Where the food goes | eaten 1,383, births 450, spoiled and rotted 224, feasts and gifts 178 | eaten, spoiled |
| c, a person-day | 3.2 | 2.6-2.7 |

What it says:

- **The game is a land of plenty per hand.** One gatherer brings in four times what the
  model's band assumes. The hands are not scarce at the camp; food is spent on growth
  (a birth costs 15 food: a third as much as all the meals) and on filling the granaries
  the Steward now aims for (90fbad3). So the game's food "pinch" is the stores, not labour.
- **Fields lose to the wild.** A worked field makes 15.5 a hand-day against 24 from
  bushes, a dock 6.9; the fields' and docks' own yield (no hands) is ~10% of the food.
  In the model the fields are the step up from the band; in the game they are a step
  down, kept up only by their free yield and the bushes' limit.
- **The walk is longer than the model's**, 55% against 35%, and h is 28 s, not 36.

**Decided (2026-11-26): the game comes down to the model (#1 below).** The calculator,
run at the game's productivity (`--base=0.6`, R ~6 at the band), leaves 47% of a band's
hands idle, 41% of a camp's, 28% of a village's, and the whole climb from band to city
frees only 15% of the hands (food 20% → 5%): there is nothing to free, and a band would
spend its days on crafts (as the game's measured band already does: 23% on crafts and
rites, 25% on wood and stone). At the model's numbers idle stays at 0-6% and food falls
from 69% to 21%. Bringing gathering down to ~1/4 also puts the fields above the wild at
the camp without touching them, and lengthens a stint at the bush, so the walk's share of
work time falls toward the model's. The cost: slower growth and a hungry pre-pottery
band, which step 3 tunes against the calculator and the 150-day games.

**Open #11 (as it was asked):** either the game's gathering comes down to the
model's band (×~1/4: R 1.5, most hands on food, the levels' climb visible in the share of
hands), or the model's band moves up to the game (R ~6 at the band, the climb ×3 from
there: a town at R ~18 with ~6% of its hands on food), so that scarcity lives in the stores
and the walk rather than in hands. Either way the fields must out-yield the wild at the
camp level, or farming is no step.

### 14.2 Step 3, first cut: the game's gathering down to the model (2026-11-26)

`config/society.json work`: food gathering ×0.25 (`gather`), one skill curve for gathering
and fields (`skill_curve`, ×1.0 → ×1.4, instead of +10% and +5% a level); fields and docks
lose their own yield (food only when worked); a worked field 0.07 food a second a hand
(was 0.11).

| | Before (§14.1) | After |
|---|---|---|
| Food a hand-day (12 days, 3 policies) | bushes 24, a kill 54, a field 15.5 | bushes 12-15, a kill 12-24, a field 5.5-9.8 |
| R | ~6 | 3.2-4.1 |
| Food share of hands | 43% | 46-59% |
| The walk, of work time | 55% | 43-49% |
| Food decisions (hoarder vs feaster gap) | "barely matter" | 0.50 |
| 60 days (seeds 1, 2) | 141-176 people (the old city plan's runs) | 78-86 people, no deaths; 28-30 field hands on 11-12 fields by day 60 |

A food hand-day fell ~40%, not to a quarter: the walk to the bushes and back is the same,
so the cut only lengthens the stint at the bush. R is still above the model's band
(1.3-1.6), and the Steward still puts ~21% of the hands on crafts and rites while food is
short (the need rule's lore and crafts): step 4, the allocation by the model, is the next
lever, before cutting rates further. The 12-day bands overshoot (near-miss 100%, as before
this change; famine 50-100%, band 10-25%), and growth halved: both are for step 4 and the
tuning after it. The balance baseline is rewritten.

### 14.3 Step 4: the Steward places hands by the model (2026-11-26)

`scripts/society.gd` (`sim.soc`) is the Steward's allocation: every choice is a need, weighed
V × N × the rise in benefit one more hand gives, the greatest first, each placement counted
before the next; nothing gains = rest (§8). Stocks (wood, stone, herbs, ore, lore) are covered
by the stock and the hands on them against the Steward's targets; crafts, rites and building
by the hands on them (averaged over 30 s) against the level's hands per head; food by its two
windows. Rates per hand-day are measured as the game runs. The old need rule stays for the
tests (`soc.on = false` in `_new_sim()`).

Three things the game taught on the way (now in the code and config):

1. **Food's today window keeps a reserve.** "Today's eating against today's flow" let the
   tribe live hand to mouth (stores at 6-14 while food weighed nothing), but the game's
   meals and births draw on the stores: the window now asks for a day's eating in store
   besides (`work.reserve_days`), and the look-ahead for 20% over (`food_buffer`, open #2).
2. **The forecast is the hands on food now**, not the measured income: the income lags a
   day, so the Steward trusted food that had gone and the stores swung to 0.
3. **Pastimes are free time.** Crafts and rites taken up idly (everyday-life acts, a devout
   person's rites, the idle carving) were real jobs the Steward could not take back, and
   held 19-28% of the hands while the stores ran empty; they are now marked `leisure`, count
   as idle (`sim.is_idle`) and as free time in the society report.

| 12 days, 3 policies | Step 3 (the old rule) | Step 4 |
|---|---|---|
| Food share of hands | 46-59% | 49-64% |
| Crafts and rites (work) | 21-22% | 9-11% |
| Famine (band 10-25%) | steward 50%, hoarder 50%, feaster 100% | 50%, 0%, 50% |
| Hoarder vs feaster gap | 0.50 | 0.55 |
| 60 days (seeds 1, 2) | 78-86 people, no deaths | 100-102 people, 0-1 deaths; 34 field hands on 13 fields |

Still: near-miss 100% (the band is 60-90%), R 3.5-3.7 (the model's band 1.3-1.6), wood piles
to ~2,900 by day 60 (woodcutters by trade keep cutting past the target: careers still read the
old need rule, `need_of()`). The balance baseline is rewritten.

### 14.4 One rule for everyone (2026-11-26)

After step 4, careers still went by the old need rule, so woodcutters cut past the target
(wood ~2,900 by day 60). Rather than a rule for the woodpile, everyone now follows the
model's price (§8, `society.gd best_for`): the Steward places by it, a trade is worked by
itself only while it is its holder's best work (`trade_pays`), and with no Steward the
idle choose their own work by it (`self_work`; one seed lost its Steward to a blizzard on
day 40 and, with nobody placing hands, starved from 60 to 13 people: now it holds at 73).
60 days, seeds 1-3: 73-100 people, 0-7 deaths, wood 536-1,501 at day 60. Open: food
decisions again barely separate the hoarder from the feaster (gap 0.01), and the famine
band overshoots (50%); without a Steward nobody lays out buildings (improvements.planner),
so a tribe that loses its Steward stops growing.

### 14.5 The tribe builds without a Steward; the stores run thin (2026-11-26)

- **The planner, too, follows the principle**: `rules.json improvements.planner` is
  `anyone` (the tribe's best at lore plans when no Steward is appointed, at half the pace:
  `anyone_every_mult` 2). The seed that lost its Steward on day 40 grows to 105 by day 60
  (it stopped at 73). 60 days, seeds 1-3: 95-105 people, 0-7 deaths, wood 536-1,172.
- **The near-miss is real, not the measure.** Near-miss and famine count stores under 15%
  of the granaries' capacity, which since 90fbad3 is large, so they were suspected of
  reading a full camp as a close call. Counted in days of eating instead (the metrics'
  society report now prints both), the stores fall to 0.01 days at their lowest and stay
  under half a day's food 28-71 hours of a 12-day game (10-25% of the time): the hoarder 28,
  the steward 53, the feaster 71. Food decisions matter (the days show it better than the
  old gap's 0.35), but the tribe lives too near the edge.
- **Next, by the principle: food's price.** With the stores half covered, food weighs about
  as much as a waiting building site (~22-26 for a tribe of 13: shelter's impact 0.5 on
  growth and contentment against food's), so builders are taken off the food. The fix is
  the impact values (`society.json impact`, the calculator's fitted knobs, open #1), not a
  rule for the stores.

### 14.6 Food's price, by the principle (2026-11-26)

The thin stores of §14.5 were not building's fault (lowering shelter's impact changed
nothing: 52 hours short against 53). Measured one lever at a time, five fixes, each a price
or a forecast made honest rather than a rule for one case:

1. **Two days of eating in store** (`work.reserve_days` 2; three were no better): the hours
   under half a day's food halved. The calculator uses the same reserve; with it the band
   carries its winter (lowest C_now 1.00, from 0.51) and its food share lands on target (72%).
   (2026-12-09: two days at a band's size, `reserve_n` 20, and × √(20 ÷ people) above it:
   the reserve guards against a day's chance, which many hands average out. At two days a
   town of 460 held its stores full all winter, ~170 foraging in snow with the winter
   stored; scaled, it keeps ~0.4 of a day, ~60 forage, and it enters the next winter with
   3,427 in store against 2,555. The band's games are unchanged; the camp's R is 2.25.)
2. **The next best by price**: when a person's best work can't be done (nothing within a
   safe walk), they take the next best by the same rule (`soc.place()`), not the old rule's
   "the other of food and wood", which had piled wood to ~4,300 again.
3. **The forecast reads the game's own seasons**: each food hand yields what their work
   yields by `events.json` (fields and docks by `yields`, bushes by `berries`, a find by its
   winter flag, half the herds gone in winter), not a guessed 30% in winter that hid the
   winter gap (32 starved on one seed's first spring).
4. **...and today's weather**: a field in blight yields nothing today (`hz.food_mult`), so a
   new food hand goes to the best food to be had today (`best_food_kind`), and the Steward
   sends them there; in winter that is the hunt, fishing and tubers (food had dropped out
   of the choices altogether in winter).
5. **Births and newcomers need food security** (model §10): only while the look-ahead
   coverage, today's food hands held, is at least the buffer (1.2). A seed whose tribe took
   in 15 wanderers in the last days before a blighted winter lost 51.

| | §14.5 | Now |
|---|---|---|
| Hours under half a day's food (12 days: steward, hoarder, feaster) | 53, 28, 71 | 11, 3, 19 |
| Famine (band 10-25%) | 33%, 33%, 67% | 0%, 0%, 33% |
| 60 days, 5 seeds | 95-105 people, 0-7 deaths (3 seeds); one later seed lost 33 to hunger | 46-60 people, 0-1 deaths, wood 371-798 |

**The cost is growth, and it is a design choice.** Food security as a gate halves the
growth (46-60 people at day 60, against ~100). A smooth ramp (births from coverage 1.0 to
1.2) brought growth back in three seeds but let two unlucky bands breed into a hunger trap
and die out (12 and 1 people): since step 3 a band without fields lives near subsistence,
which is the model's band ceiling. Open #12 is **a designer's knob, not a decision**
(`make_it_fun.md` G, Tuning): `work.secure_from`/`secure_to` (a step at 1.2 today; a ramp
from 1.0), `gather.food`, `reserve_days`, overridable per challenge level
(`work.by_challenge`), set against G1's bands and `tools/pacing.gd`'s growth and band
deaths when the tuning pass comes.

### 14.7 Step 5, first cut: tools wear and are made indoors (2026-11-26)

`tools` is a resource (`D.RESOURCES`, the top bar), a good in `config/society.json goods`:
made indoors at home (the job `craft`: hidden, sheltered and warm like a sleeper, `sim.in_hut`;
`u.inside`), one stone and one wood a piece; worn by the hands at food, wood and stone work
(0.25 a day each); a tool for every grown-up makes that work go ×1.3 (`soc.tool_mult`: 1 + 0.3
× B(coverage)), in place of the `tools` tech's flat ×1.3. A **toolmaker** career grows from
the knapping. Its price for the one rule (`good_weight`): what one more maker's day saves,
the rise in the multiplier times the hands at the work it serves, each valued at the best
use of a hand, **over the tools' life** (1 / wear days): a tool is worth the time it gives
back, and nothing while hands are to spare. Found on the way: counted for one day only, a
tool was never worth making; counted over its life it is, from ~15 people up.

Measured: tool coverage 0.5-1.0 and the multiplier ×1.22-1.30 once the tech is known; two
toolmakers by day 30. 12 days (the tech comes on day ~12): hours short 4/11/21, famine 0/0/33%;
60 days: 44-52 people, 0-9 deaths. The tools free food hands, but those go idle rather than
into growth while food security holds births back (open #12, a designer's knob).

### 14.8 Step 6 begins: healing is a healer's work (2026-11-27)

Health as a service (model §4): with the society model on, the sick get well faster only
while a healer tends them (`events.json` recover `healer`), not because someone learned stands
near: the new `heal` job (`society.gd assign_heal/do_heal`) takes a healer to the sick, who
tends up to `work.heal.patients` (4) within the healer's radius for a stint. Health's demand
is the sick over the patients a healer tends; its price follows the one rule, and only those
with the healer's lore are offered it. A **healer** career grows from it. (The old rule, any
learned person near, stays while the model is off, for the older tests; it also walked every
living person for each sick one every tick.)

Found on the way, and fixed by the principle: **the measured food rate learned from winter
that food work is worthless.** A hand's day was measured as it came: nothing in winter, so by
spring the rate was ~0, food weighed nothing, and one seed's 27 people starved beside five
working fields (it died out on day 51). The rate is now a hand's day at a season's yield of 1
(the hand-seconds are weighed by what each hand's work yields now), and the forecast
multiplies it back by each day's yield.

60 days, 6 seeds: 52-62 people, 2-5 deaths, none died out (44-57 before). Health takes ~1% of
the hands in a band, the model's share. 12 days: famine 33-67% (band 10-25%), the feaster's
hours under half a day's food ~50: for the tuning pass (the famine count includes sickness in
a hungry camp, and the reserve and the food-security gate are knobs, §14.6).

### 14.9 Cloth against the cold; three traps in the measuring (2026-11-27)

**Cloth** (`config/society.json goods.cloth`): a butchered kill gives hides with its meat
(`rules.json gathering.hides_per_meat`), sewn indoors into cloth once the tribe knows hide
tailoring; worn by everyone, children too (`for: all`), 0.1 a day each; clothes for all make the
cold bite 0.7 as hard (`soc.cold_mult()`, on top of hide tailoring). Its price: warmth's value
times the rise in benefit a sewer's day gives, halved with no winter in the horizon.

Measuring it found three traps, each one a self-reinforcing loop, none of cloth's making:

1. **Placements piled up without a Steward.** The round's count of hands placed (counted
   before the next) was cleared only by the Steward's round; with no Steward the idle who
   placed themselves added to it for good, the forecast swelled, food looked covered, and
   the tribe starved beside its fields. Three of eight 60-day seeds died out this way (all had
   lost their Steward). The round now runs on the society model's own clock (`soc.tick`).
2. **A rate nobody measures stayed at nothing.** Over a winter with the herds gone the food
   rate fell toward 0; with food worth nothing nobody worked it, and nothing was measured to
   lift it. Now a rate drifts back toward its guess while unmeasured, and never falls below
   `work.rate_floor` (a quarter) of it.
3. (from §14.8) the rate is a hand's day at a season's yield of 1.

60 days, 8 seeds: 39-59 people, 1-9 deaths, none died out. 12 days: hours under half a day's
food 4/5/23 (steward, hoarder, feaster).

### 14.10 Step 7 begins: order (2026-11-27)

Order as the model has it (§6), in the game (`society.gd`, `config/society.json order`): its
demand is coordination from the first Steward on plus disputes past the face-to-face limit
(`society_model.order_demand`, the calculator's own), over a keeper's span (an informal
keeper's shrinks past 150; an institution, the Council Ring or the Tribal Code, multiplies it
×1.4). Its keepers are the Steward and those at the new `keep_order` job by the fire; a
shortfall wastes work (`soc.order_mult()` in `sim.work_mul`: up to `waste` 15% at no
coverage), and keeping order is priced by the one rule. A camp's Steward covers it; two
hundred people with one Steward work at ×0.875 until keepers sit by the fire; the Code halves
what they need past 150. At the 60-day sizes (~50) nothing moves (the same runs, bit for bit).

### 14.11 Knowledge: known methods; teaching already happens at the fire (2026-11-27)

The `known` factor (model §3) is in: the fields need farming known, tools and cloth their
methods (`society.json work.methods`); those who don't know one work at `work.known` (0.5)
while they learn (`soc.known_mult`). Teaching, the knowledge need, is not built as a job, and
by measurement need not be yet: knowledge already spreads between people who spend time
together (`evo.update`, now config: `rules.json knowledge`), every 2 s at a 1-in-5 chance per
knower within 150 paces, so a camp learns a new method within moments at a meal. The 60-day
runs are the same as before. Teaching becomes a need to build only if a designer slows that
spread (a knob: `knowledge.chance`, `every`, `reach`), and then it is a service like healing:
learners over the pupils a teacher takes.

### 14.12 Step 8, first cut: comfort and the standard of living (2026-11-27)

`config/society.json comfort`: comfort's good is the `goods` crafts make; each level wants
some in use per head (0.3 a head in a band to 2 in a city) and they are used up (`wear`, a
tenth of the want a day); crafts are priced by comfort's value times what a crafter's day adds
to that coverage, instead of by hands. The **standard of living** (`soc.standard()`) is the
mean benefit of food today, beds, comfort, spirit (the rites), health and order; with the model
on it sways mood by `comfort.mood` × (standard − `ref` 0.8: neutral where most needs are met) × 2 in place of the painted homes'
term, so comfort counts once. Births, departures and wanderers follow mood already, so they
follow the standard through it, with no rule of their own.

60 days, 8 seeds: 39-61 people, 0-6 deaths. Mood stays at 82-87 on average (80-85 before):
festivals, treasures and inventions hold it near its top, so the standard barely sways it yet,
which is for the tuning pass (`comfort.mood`, `ref`, the wants). The 12-day "famine" now reads
100% for the steward with nobody starved or gone: it is the G1 measure's "a sickness wave while
the stores are under 15% of the granaries", the granary-relative threshold §14.5 found reads a
camp with days of food as a close call.

### 14.13 G1's food measures in days of eating (2026-11-27)

`make_it_fun.md` G1's near-miss and famine's "sickness in a hungry camp" now count the
stores under half a day's eating (`tools/metrics.gd SHORT_DAYS`), not 15% of the granaries:
since the granaries hold a winter, the old threshold read a camp with days of food as a close
call. 4 seeds × 12 days: near-miss steward 100%, hoarder 25%, feaster 100%; famine 0%, 0%,
75%; skill sensitivity 1.62 (it read 0.35-0.76 before). Food decisions matter, and the bands
are now honest tuning targets: the steward lives too near the edge (near-miss above 60-90%),
the feaster pays too often (famine above 10-25%).

### 14.14 Step 9, first cut: safety as standing strength (2026-11-27)

Safety as the model has it (§4.1: a stock against a pressure). The pressure is the biggest
band a clan that may raid us could send now (`rivals.expected_band()`, sized by the raid's own
`band_size()`, which `launch_raid` now uses too; none in the peaceful setting). The stock is
the standing strength of everyone able to fight, by `threat.gd`'s own reckoning (`force`,
weapons and mastery folded in), against the force wanted for that band (`threat.need`).
Training, the new `train` job (sparring at the weapon rack, else by the fire; arms mastery and
combat xp), raises it, and is priced by the one rule only while the tribe falls short.
`threat.gd` still meets a threat that comes (who is sent, how many).

The first try counted only those at the train job as the defence: it kept a whole squad
sparring all day (12-19% of the hands, growth down to 24-46 at day 60). Counting the whole
tribe's standing strength, training takes 1-2% of the hands and only when a clan grows
stronger than the tribe as it is; the 12-day numbers are the same as §14.13's.

### 14.15 Step 10, first cut: the plan builds for the need least covered (2026-11-27)

What to build is now priced like work (`society.gd build_price`, `config/society.json build`):
of what the improvement list wants (its `when` conditions still say when a building is wanted
at all), the planner raises first the building whose need is least covered, the need's value
times 1 - B(coverage): homes by beds against the people, stores by what they hold against
two and a half days of winter eating, fires by the people they warm, fields and docks by food's
price while no field place is free, shrines and temples by spirit, walls, racks and towers by
safety, the Council Ring by order, roads by the walk. The list's order no longer decides.
Where a building goes (zones, lots, `improve.spot()`) is untouched. 60 days, 8 seeds: 31-62
people (21-57 before), 1-4 deaths; beds stay 3-8 ahead of the people. The list's conditions
themselves (the targets per role) are the next cut.

### 14.16 Step 11, first cut: wealth and output as readings and conditions (2026-11-27)

`soc.wealth()`: what the tribe has, its stores and goods at the trade prices (`rules.json
folk.trade.value`, `society.json wealth.prices` for the rest), its buildings at cost, its
treasures, and its knowledge (each known tech's cost times the share who know it).
`soc.output_per_head()`: what comes in a day (the measured income) at the same prices, per
head. With `soc.standard()` they are in `soc.summary()` for a game master and the LLM, in the
metrics' society report, and are `story.holds()` conditions (`standard`, `wealth`, `output`,
typed at the boundary), so a tier, a challenge or a culture pack can ask for them. A 20-day
steward game ends at wealth ~2,700, output 7.6 a head a day, standard 0.96. The tiers do not
ask for them yet: which levels of wealth and output make a town or a city is the designer's
call, with the levels-as-ceilings measure (the calculator's sweep against pacing's long runs).

### 14.17 The cookhouse, pots, potters and weavers (2026-11-27)

- **The cookhouse** (`structures.json cookhouse`, era 2 with pottery; a baked model, a
  hand-drawn fallback, `ART_VERSION` 28): food's consumption channel (model §4.2). Cooks at it
  (the `cook` job, indoors) feed `serves` (20) people each, up to `hands` (3) a cookhouse;
  those fed eat up to a quarter less (`society.json cook.hunger`, `soc.hunger_mult()` in the
  hunger rule). Cooking is priced by food's value times the share of eating it saves, and the
  plan raises a cookhouse by the share of the people no cookhouse feeds (`build_price`).
- **Pots** (`society.json goods.pots`): fired at home from wood once the tribe knows pottery,
  for everyone (half a pot a head), worn slowly; pots for all halve spoilage
  (`soc.spoil_mult()`), in place of pottery's flat halving while the model is on.
- **Careers**: potter (from firing pots), weaver (from sewing cloth), cook (from cooking).

In a 50-day game pots reach full coverage soon after pottery (spoilage ×0.50), and a cookhouse
stands from ~40 people with 1-2 cooks (hunger ×0.75-0.79). 60 days, 8 seeds: 27-54 people,
1-7 deaths. Potters' yards and weavers' halls (workshops that make the craft faster) are the
next of this kind.

### 14.18 Step 10, second cut: how many to build is the price's to say (2026-11-28)

With the model on, the improvement list's conditions that say *how many* to raise
(`society.json build.price_replaces`: fewer, beds_free_below, store_below, food_frac,
village_full, homeless, season) are left out; a building is wanted while its price is above
`build.min_price`; the conditions that say it is *possible* (an era, a tech, a least size) still
hold (`soc.plan_wants`, used by `improve.wanted`). Buildings that help once (`build.one_counts`:
a shrine, the smokehouse, a pen, a rack, the temple...) are worth nothing once one stands or is
laid out; the smokehouse is priced by food's value, more with a winter ahead. Outposts' entries
and roads keep their own rules.

The first try stalled every seed at 11-17 people with no new homes and 14-22 fields: a bed's
price fell under the threshold before the beds ran out (the benefit is flat near full), and the
fields read "no free place" in winter, when no field yields. Fixed by the model's own terms:
shelter's demand includes the room births need (`spare_beds`: 3 beds besides a tenth a head),
and a field is wanted only while every place at the fields is taken, whatever the season.
60 days, 8 seeds: 34-51 people, beds 2-6 ahead, 7-8 fields, 1-5 deaths. 12 days: the steward
is now in G1's bands (near-miss 75%, famine 25%); skill sensitivity 1.65.

### 14.19 The tuning pass: growth (2026-11-28)

Eight seeds × 60 days per setting, then G1's 12-day bands for the candidates:

| Setting | Day 60 (min-max) | Deaths | Died out | Skill sensitivity |
|---|---|---|---|---|
| A: food security a step at 1.2 (before) | 41 (34-51) | 2.8 | 0 | 1.65 |
| B: a ramp 1.0 → 1.2 | 52 (45-66) | 5.2 | 0 | 1.66 |
| C: a step at 1.0 | 56 (32-68) | 5.1 | 0 | |
| **D: the ramp, births twice as fast** (`births.per_lines` 8) | **69 (60-77)** | 5.6 | 0 | 1.08 |
| E: the ramp, food gathering 0.35 | 53 (39-75) | 4.2 | 0 | |
| F: the ramp, births four times as fast | 83 (75-93) | 5.6 | 0 | 0.76 (every policy's near-miss 100%) |
| G: births ×2.7, food 0.3 | 68 (16-87) | 9.6 | 0 | |
| H: the step, births twice as fast | 54 (45-62) | 5.5 | 0 | 1.66 |

The ramp no longer tips bands into the hunger trap (§14.6 found 2 of 5 dying out; the fixes of
§14.9 made it safe). Births are the lever, not food: more food alone adds little once births are
held back. On 4 seeds the steward's near-miss runs 75-100% under every setting (noise between
them), so it doesn't separate them; skill sensitivity does. **D is set for the normal level**:
the most growth while food decisions still matter (1.08) and no band dies out; F's growth costs
the early game for every policy.

120 days with D (4 seeds): 32-34 people at day 30, 60-77 at 60, 94-102 at 90, 117-139 at 120,
8-18 deaths, none died out: steady growth of about one a day. **The city curve is not met**:
The old city plan's ~500 by day 120 was set when food was abundant (R ~6 per gatherer, §14.1).
Under the model's band R, growth to a city needs the level's methods to raise R (fields,
tools, the plough, irrigation: the productivity budget of §3) and the city's land limits; with
`births.per_lines` and the food-security ramp it is the designer's next call (open #12), by
challenge level if wanted (`society.json work.by_challenge`).


### 14.20 Step 0 for households: the toolmakers' glut (2026-11-28)

The 120-day city (seed 2, 139 people) had 60 people making tools with 116 in store. Not the
tools' price itself (0.08 against the cookhouse's 21.9): the cookhouse and order have few
places, so the Steward took the next best, and **a good's price never fell as makers were
placed**: its coverage read the store only, not the makers at work, so it was the one price
that stayed up and took every hand left over. Every other need counts the hands on it.
Fixed by the model's own terms (`society.gd good_weight`, `good_target`): a good's coverage
is the store plus a day of what its makers at work make, and a tool is wanted by those at the
work it serves (`avg_users`, averaged over the rounds), not by every grown-up.

Counting the hands at art (comfort) the same way was tried and left out: alone it took skill
sensitivity to 0.15 and the hoarder's famine to 50% (8 runs each); art is mostly taken up
idly, so its price is not the sink. 12 days, 8 runs: steward 0% famine, 0 hours of empty
stores (6 before); hoarder 13% famine (in band); skill sensitivity 0.52 (0.80). 60 days,
8 seeds: 76 people (69), 69-85, none died out. 120 days, seed 2: 144 people (139), 9 deaths
(16), no one making tools (60) with 60 tools for 65 users and the price rising again.
`tools/inspect_save.gd` reads a save headless (who works at what, each price); `tools/pacing.gd
--save=slot` saves the end of a run to open in the game.

### 14.21 Households, stage 1: each person's own choice (2026-11-28)

`society.gd choose_for` (§15.3, `config/society.json households`): a choice's worth to a
person is its price times their productivity over their best, plus their taste (callings,
traits, friends and kin at the work up to `company_max`, weariness off heavy work), drawn
softly (`temper` 0.08: in a near tie about 70/30). The Steward's placing and the idle's own
choice both use it; whether a trade pays its holder is their best with taste, no draw.
`temper` 0 and `taste_scale` 0 give back the first cut's pick (`test_households_choice`).

Balance-neutral, as planned: 60 days, 8 seeds: 77 people (76), 4.2 deaths (4.5), none died
out; 12 days, 8 runs: the steward in both of G1's bands (near-miss 88%, famine 13%). The
first 8 runs showed the hoarder's famine at 50%; on 8 other seeds, stage 1 off and on gave
13% both, skill sensitivity 0.42 and 0.39: seed noise, 4 runs in 8.

### 14.22 One economy: the old need rule is gone (vision_plan.md 0.2, 2026-11-28)

`soc.on` and its 16 branches are deleted, with the old need rule behind them (`_pick_need`,
`need_of`, careers working while "their resource is needed", the healer's lore radius, the
painted homes' mood, pottery's flat spoilage, tools' flat ×1.3) and the config keys only it
read (`vice.steward` `weight`, `build`, `leisure_below`). Every sim runs the model, the
tests' too; the planner's wants are sorted by price in `improve.wanted()` itself. Ten
checks had pinned old-rule numbers and were rewritten to what the model says (a council fire
when order falls short past face-to-face size, not at 26 people; a trade worked while it
pays its holder best; the first want the one priced highest). The game was already on the
model, so it plays the same: `tools/replay.gd`'s full-state dumps differ only in the
removed `on` field, and the balance baseline doesn't move.

**A known issue the tests found: art takes the left-over hands.** In a test village with no
stone, 7 of 11 were carving: comfort's price (`out["art"]`) reads the goods in store, not the
hands at art now, so it is the one price that doesn't fall as hands are placed (the tools'
glut of §14.20 again). Counting the carvers, as every other need counts its hands, was
measured twice on 8 runs × 2 seed sets: the steward's famine 25% and 38% (13% and 13%
without), the feaster's deaths 2.8 against 1.1 on one set, most of them killed. Art keeps
hands safe at home; freed, they go out where the risk of the walk isn't priced. So the fix
waits for risk as a cost of a choice (§15.3's `cost_u`, households stage 2) and lands with it.

### 14.23 Methods as data (vision_plan.md 0.3, 2026-11-28)

`D.TECHS` is `config/techs.json`. What a method does is data: `effects` in the shared
format, folded by `inv` while the method is known (polished tools +2 attack; hide +2
defence and `clothed`, dressed against the cold; fire-making ×2 the warmth's reach and
+8 to a meal's fill; the Code +1 office; new stats `warmth`, `meal`, `clothed`,
`offices`), and `opens`, the capabilities the rules ask for by name (`sim.can("tools")`:
stone-working, boulders and the ores that need it; `fire`: smoke for the bees, no sky-fire
gift; `fields`; `bronze`: bronze-working at a smelter). No `has_tech("<literal>")` is left
in the rules (the HUD and the renderer still read what is known, for display). Every game
plays the same, bit for bit (`tools/replay.gd` fingerprints identical; a sum written as
`hunger + 30 + 8` instead of `hunger + 38` had to be put back in one piece). Still to do
with it: the society model's parameters by method (`society.json` by level today), and a
culture pack adding methods as it adds inventions.

### 14.24 One level (vision_plan.md 0.4, 2026-11-28)

There were three readings of how far the tribe had come: the society model's level (a
band below 35 people, else the village's tier, mapped), the settlements' tiers
(`rules.json`, the last row a settlement met, so a town could be reached without having
been a village), and the eras (from the techs known, which the tiers also asked for). Now
there is **one ladder**, `society.json levels` in order: band, camp, village, town, city.
Each level carries its model parameters and a `reach` (people, beds, the buildings that are
the methods in use, food storage), a `name` and what `binds` there (§7). A settlement is at
the last level that it and every level below meet (`sim.tier_of(at)`); the model's level is
the village's (`soc.level()`), so they agree by construction. The era is no longer a tier
requirement: the buildings a town or city asks for already need the age's methods.
`places_summary()` gives each settlement's `level` and `binds`, and the Settlements panel
shows what holds it back. A settlement rising past a band is named and celebrated (before,
at the village). Replay: three of the five games differ only in the renamed id (`camp` →
`band`); the town game reaches town a little later, after being a village (it had skipped
it); the winter game names its settlement at the camp. The balance doesn't move: 16 seeds × 60
days end at 71 people on average against 71.5 before (seeds 1-8: 71 against 77, seeds 9-16:
71 against 66, the spread between seeds being the larger), none died out. Still with the eras: some buildings
are still gated by `era` (structures.json), a reading of the methods held; they could ask
for the methods themselves.

### 14.25 The storyteller switch, and the society alone (vision_plan.md 0.5, 2026-11-28)

`sim.set_storyteller(false)` (the New Game setting `storyteller`, `--storyteller=off` for the
game, `metrics.gd` and `pacing.gd`) turns off the storyteller layer together: emergency
mode, the director (pacing and mercy gifts), challenges, rank rites and gates, victory paths
(defeat stays), the scenario's script, and the research and war contracts
(`rules.json storyteller.contract_kinds`). With it on, every game plays as before (the
replay's dumps differ only in the new saved flag).

**The first finding of the society alone: it doesn't survive its neighbours.** 8 seeds × 60
days with it off: no invariant broken, no script error, but 37 people on average at day 60
against 71 with it on, 2 of 8 tribes gone, deaths 16.9 against 3.8. Nobody starves (the
metrics: 12.5 deaths a game against 4.2, all of them killed). The killer is the nemesis
clan: with the director off, `director.allow()` lets every hardship through at its own
chance, and the Red Ochre raid every few days (seed 6: people slain on days 10, 15, 17, 18
and 24, then the food carried off twice). The rivals' raids were tuned with the director
holding them back, so the pacing of raids is the storyteller doing a rule's work. The fix
is not to keep the director on for raids but the price (the invisible hand): a clan raids
when the gain is worth the risk to it (our walls, our warriors, its losses, what is in our
stores), which belongs to vision_plan.md phase 3, the rivals on the aggregate model. Until
then the society-alone mode is a measuring instrument, not a playable game.

### 14.26 Households, stage 2: risk, purses and civic (2026-11-28)

**Risk is a cost of a choice** (§15.3 `cost_u`). The harm done to people is measured as the
game runs, like the rates: `sim.hurt_unit` books it against the work they were at (or had set
aside to flee or fight), as a share of their life, and `society.gd risk` is a running mean of
the share a full-time hand loses at each choice a day; food's is by kind of food work (the
hunt is not the berry bush), and a food hand is charged the risk of the work a new hand would
go to. It costs a person `risk × life` (`households.risk`, leaned by traits: the cautious
more, the belligerent less), taken off a choice's worth; a choice whose risk costs more than
it is worth is not taken. The walk needs no cost of its own: the rates are per hand-day,
walking included. Measured: work at home is not safe either (in a raid the carvers, potters
and toolmakers are hurt too); food work's risk runs 7-15% of its worth; winter berries are the
most dangerous food work in a town (0.28 of a life a hand-day). One risk for all food, at
first, cost the steward a famine run in 8 on both seed sets (berries carried the hunt's
risk, a wrong price); by kind it is neutral (famine 13% and 13%, as before).

**The art fix still waits.** Counting the carvers in comfort's price (§14.22), now with risk
priced, still raised the steward's famine from 1 run in 8 to 3, on both seed sets, though it
moves almost no hands (comfort 8% → 7%, food 59% → 58%): its famines are a sickness wave in a
hungry camp, and with it the births took 900 food against 765, so the stores reached a lower
low. Risk was not the reason; it stays out, and §14.22's issue stays open, now as a question
about births (food security lets births spend the stores the comfort hands would have
gathered).

**Purses, keep and civic** (§15.2-§15.3, `society.json households`). A hand's work is worth
its price times their productivity; each round (`_pay`) they keep `keep` of it in their purse
(`u.purse`) and the rest is tribute to the public purse (`soc.public_purse`). `keep` is by
level (band 0, camp 0.1, village 0.3, town and city 0.6), moved by the Council's **tribute**
policy (light ×1.5, heavy ×0.5; effect stat `keep`). `civic` = 1 / (1 + (N / 100)²), raised by
order's coverage, leaned by traits; a priced choice's worth to a person is
`(keep + (1 − keep) × civic) × price × productivity − risk`, so it never reorders the priced
choices but weighs them against taste, risk and rest (`leisure`, 0 for now: H6). The Steward
places a share `civic` of the idle (each by a fixed hash of their id); the rest choose their
own work. The purse is on the person's sheet; `soc.summary().households` gives keep, civic,
the public purse, the purses and the Gini.

Balance-neutral, as planned: 16 seeds × 60 days end at 71.5 people (71 before), deaths 4.5,
none died out; G1 on 8 runs × 2 seed sets: the steward's famine 25% and 13% (13% and 13%),
in the noise of one run in 8. The 120-day city run (seed 2): 150 people (144), a town that
still farms (42 of 136 in the fields at day 110, none in winter), keep 0.6, civic 0.58, the
Steward placing 79 of 150, purses with a Gini of 0.37 and a public purse twice their sum,
which nothing spends yet (stage 3).

### 14.27 Households, stage 3 (first part): homes bought and owned (2026-11-28)

**A purse is in goods now.** Stage 2 booked a hand's earnings in the planner's price units
(V × N × ΔB), which scale with the tribe and can't buy wood. A hand's day is now worth what it
brings in at the trade prices (`society.gd work_value`: a gatherer's day at its measured rate,
a maker's goods, and any other work the tribe's output per grown-up a day, `wage()`); they
keep `keep` of it. So a purse buys materials at the same prices (`cost_value`).

**Homes are private** (`households.private.types`: hut, large hut, longhouse;
`E.Structure.household`). When the planner raises or enlarges a home, the household that
will live in it (the richest of its settlement without a home of its own, or crowded in a
full one) pays its share `keep` of the materials and owns it; the public purse pays the rest,
and all of a public work (`fund_build`). A household sleeps in the home it owns first, and
its home is kept by day (`u.home_id`; `bed_id` is tonight's bed only, which is why the first
cut found no one at home by day and no household ever built). **A household whose home is
full and whose purse holds `margin` (1.5) times the cost enlarges it by itself**, the richest
first, one every 20 s (`household_builds`), and the chronicle names the family.

What it does: beds the planner didn't plan, so growth follows the families who can pay. 16
seeds × 60 days: 80 people at day 60 on average (72.5 before), deaths 3.6 (4.5), none died
out, but a wider spread (53 to 119). The 120-day city runs: seed 2 reaches 213 people
(150), its families raising longhouses from day 80 (beds 97 → 259) and the tribe a town with
29 homes owned, though its stores are low at the end (109 food for 213 in winter); seed 3
grows as before (119 against 120). G1's 12-day games are a band (keep 0), so they don't move
(the canary agrees). Still to come in stage 3: the tavern with brewing, workshops, and public
works paid from the public purse by their payback (it holds more than all the purses and buys
nothing yet).

### 14.28 Walls by price, from the public purse (2026-11-28)

**A wall covers safety now.** Safety's coverage was the force of the able against the band
expected to raid, and a wall didn't enter it, so a wall could never lower its own price. The
raiders' blows now land softer by the wall's DEF on those inside (`threat.need(band,
sim.wall_def(D.VILLAGE))`), so a wall raises coverage and the price falls. The planner raises
a **palisade** (and makes it a **stone wall** in the third age) by safety's price, round the
village's fire, sized to enclose its homes (`improve.wall_size()`, within the ring's limits);
a second adds nothing (`one_counts`). A **public work waits until the public purse can pay
for it** (`improve.wanted()`); the purse starts with the worth of the tribe's stores (the
commons' claim at the start). Payback against cost in one unit waits for traded prices
(stage 4): the planner's prices are in value units, a purse in goods.

What it changes: little yet. A wall is wanted only while safety is short, and a sprawling
village needs the widest ring (300, ~60 wood), so few are raised in 60 days (storyteller off,
seeds 6 and 1: one laid out at day 40). 16 seeds × 60 days: 79.5 people (80), deaths 3.6, none
died out; G1 as before.

**The society alone survives now.** Measured again with the storyteller off (§14.25): 8 seeds ×
60 days end at 65 people (37 at 0.5), none died out (2 of 8), deaths 8.2 (16.9). Not the
walls (they come too late); the households' changes since 0.5, most likely risk as a cost
(people stop sending hands where the raids hurt them). Still 20% below the storyteller's
games, whose director holds raids back.

**The boom after households build** (§14.27) doesn't end in famine: the 200-day seed 2 levels
off at 246-265 people from day 140 (beds 263-284), 9 deaths in all.

### 14.29 Ventures: workshops and the tavern (2026-11-28)

Buildings a household raises because they pay it (`households.private.ventures`;
structures.json `workshop`, `brew`):

- **Workshops**: a **potters' yard** (pots) and a **weavers' hall** (cloth). Makers of the
  good work there ×1.5, at most 4 at once (`society.gd workshop_for`, `do_craft`), and pay
  the household that owns it a fee of 20% of each piece's worth from their purse.
- **The tavern** brews: while food is fully secure (`food_security()` 1) it turns 8 food a
  day into 2 goods (comfort); its household buys the food from the commons (the public
  purse) and sells the goods.
- **Who raises one** (`_ventures`, every 20 s, one at a time): the first venture with room (a
  workshop per 4 makers at its good, a tavern per 60 people) whose income a day
  (`venture_income`: the fee on the makers at it now, the brewing's margin) pays back its
  cost within 10 days, by the richest household whose purse holds 1.5× the cost. The
  chronicle names the family; the building's hover says whose it is.
- **No new models yet**: a building may be drawn as another (`look`): the tavern as the
  cookhouse, the potters' yard as the granary, the weavers' hall as a longhouse.

Measured: 16 seeds × 60 days end at 75 people (79.5 with walls alone), deaths 3.6, none died
out: purses spent on ventures don't enlarge homes, and taverns brew food away. The 120-day
seed 2: 181 people (213 with homes alone, 150 before households built), a town with 2
taverns, a potters' yard and 9 weavers' halls (weaving is the winter's rush: 36 weavers
make room for 9), 32 homes owned, Gini 0.32. Crafting at a person's kept home (`home_id`)
instead of tonight's bed cost 9 people at day 60 on seeds 1-8 for no reason found; it was
taken out (crafts still go to tonight's bed or the nearest home).

### 14.30 Stage 4, first part: prices that move with trade, and why choice doesn't follow them yet (2026-11-28)

**Traded prices** (`society.json market`, `society.gd _trade_prices`): each round a traded
good's price (food, wood, stone, tools, pots, cloth, comfort's goods) moves by `k` a day
times (wanted − in store) / max(in store, a tenth of the want); then the **price level is
held at 1** (the mean of price over base), so only relative prices move, each within
×0.25-×4 of its base. Without that level, every price climbed to its ceiling (the wants are
full stores) and the purses inflated fourfold (median 696, a public purse of 224,585 at day
120) while meaning nothing. Purses (`work_value`), ventures' income and the tribe's wealth
read these prices; `soc.summary().prices` gives them.

**Choosing work by them was tried and taken out.** A household weighed the share it keeps
at the market's prices (public work at the commons'), the rest at the commons' price times
its civic. 16 seeds × 60 days didn't move (78), but the 120-day town lived hand to mouth: its
stores empty on 26 of 120 days (7 before), growth stalled at 168 (births follow food
security), cloth at its ceiling and food at ×1.4: §15.11's H2 warning, a self-interested town
under-farming. The cause is the measure, not the idea: stock against a full-store want is not
supply against demand. A good used as it is made always shows an empty store, so food,
tools, pots, cloth and stone all read as scarce at once and their relative prices drift.
In theory competitive prices converge to the planner's shadow prices (here the weights,
V × N × ΔB per unit); a market whose prices don't is noise the planner doesn't have. **What
it needs**: demand and supply as flows (what is used and made a day, measured like the
rates), a price that clears them, and a check that it tracks the planner's marginal value.
Until then choice stays with the commons' prices.

Measured with traded prices for purses only: 16 seeds × 60 days 76.5 (75), deaths 4.0, none
died out; the 120-day seed 2: 161 people (181), 7 empty-store days (7), purses median 189,
Gini 0.35. Prices still sit at their limits (cloth ×4, wood and stone ×0.25): the same weak
measure, which only moves who gets rich, not who works where.

### 14.31 Stage 4: goods owned by households (2026-11-28)

**Tools, cloth and pots belong to a person now** (`u.goods`; `config/society.json goods`).
What is made goes to the store (`sim.stock`); each round the store hands out whole pieces to
those who have least (`society.gd _hand_out`: a tool to the grown-ups, those at the work it
serves before others; cloth and pots to everyone), each until they own one person's want. A
household pays its kept share of the price (keep × the market price) from its purse, a
child's its parent, and the commons the rest; **one that can't pay goes without**. In a band
(keep 0) it is sharing, as before. The goods of those no longer living go back to the store.

**Their effects are each owner's**: a tool speeds its owner's gathering and field work
(`tool_mult_for`), cloth shields its wearer from the cold (`cold_mult_for`, in
`hazards.cold_rate_as`), and they wear on their owner (a tool at the work it serves, cloth and
pots on everyone). Pots stay the tribe's: the households' pots keep the common stores, so
spoilage reads the tribe's coverage, owned and in store. The tribe's coverage of a good (owned
and in store against what is wanted) remains the planner's view (`coverage_of`).

**The price had to follow.** Owned, a good is worth what it gains the next who lack it, not
the pooled rise in benefit: at half coverage a pooled tool gives everyone B(0.5) = 0.75 of its
effect, owned ones give half the workers all of it and half none (0.5), and one more piece is
worth a whole tool to the next who lacks one until none does. The pooled price shrank as the
coverage rose, so it under-priced tools and cloth while some still went without:
measured with it, 16 seeds × 60 days ended at 73 people with tribes down to 44 and 47, the
steward's famine 38% and 25%. The price is now the gain to the next recipients after what is
in store and being made (`next_gain`, over `needy()`: those it would serve, least first,
kept for the tick).

Measured: 16 seeds × 60 days 71.5 people (76.5 before owned goods), the weakest 53 and 62,
deaths 3.3 (4.0), none died out; G1 the steward's famine 25% and 25% (25% and 13%). The
120-day seed 2: 192 people (161), 14 deaths, 7 empty-store days; 7 of the town's workers lack
a tool, 38 a pot (one serves two), and almost all lack cloth (the hides come too slowly: the
known issue, cloth's store was as empty before). Growth is a little slower on average because
purses buy goods before homes: the town's median purse fell from 189 to 39. The person's
sheet shows what they own, the top bar the goods held and in store, and
`soc.summary().households.goods` who owns and who lacks each.

### 14.32 Stage 5: what inequality does (2026-11-28)

Once households keep a share, the spread of their purses has consequences
(`society.json consequences`, `society.gd`):

- **Envy**: a grown-up's spirits fall by up to 12 at the bottom, in proportion to how far
  their purse is below the mean (`envy()`, in `life.morale_target`); the tribe's mood falls by
  10 × the Gini (`mood_term`). Nothing in a band.
- **Order**: watching work needs more hands where some have much: order's demand × (1 + Gini).
- **Leaving** needs no rule of its own: a family in despair already asks to leave (the
  `discontent` dilemma), and envy makes the poor that family.
- **Disputes**: with 35 people or more and the Gini at 0.45 or more, the households grumble to
  the Council (dilemma `dispute`, at most every 6 days), naming the richest and the poorest
  family: share out the commons' purse to the poorer half (story action `share_out`), raise
  the tribute (story action `policy`), or hold to custom (the mood falls).
- **Patronage**: every 30 s a rich master (a purse of 10 days' pay, a skill 3 levels above)
  takes the poorest grown-up without a master as apprentice, one pair per 20 people: the master
  pays 3 a day from their purse and teaches their best skill, and the two grow close; the
  chronicle names them.

Measured: 16 seeds × 60 days 78.5 people (71.5 before), deaths 3.9, none died out; the
households grumbled 25 times in 32 games, answered (the autopilot) by sharing out the
commons' purse, which lets the poorer families buy their goods: growth recovered what owned
goods had cost. The 120-day seed 2: 171 people (192), 17 deaths, 5 disputes, a Gini of 0.33.
No family asked to leave, here or before: envy alone (12 at most) doesn't bring a family to
despair (15) while the tribe's mood is high (86-100); it would take hardship as well.

### 14.33 Methods found by necessity, and the ladder past bronze (vision_plan.md phase 2, 2026-11-29)

**Necessity.** Each method names the need it relaxes (`config/techs.json relaxes`: fire and
hide warmth, tools labour, pottery, domestication, farming and the plough food, bronze
safety, totems spirit, the Code, tallies and law order). Practice toward a method teaches
1 + `necessity` (2) × that need's shortfall now (`society.gd shortfalls()`: 1 − B(coverage),
food's coverage its security, warmth's the cloth worn while a winter is ahead), one weight in
`evo.practice()`, not a rule per method: a hungry tribe learns farming three times as fast as
a fed one.

**Past bronze, as data** (`effects`, no new rule): **Tallies** (the Code and pottery: stores
spoil at 85%, order reaches ×1.2), **the Plough** (farming and domestication: fields ×1.33),
**Law** (tallies: order reaches ×1.3; a new effect stat `order_span` divides order's demand).

Measured: 16 seeds × 60 days 82 people (78.5), deaths 4.7, none died out; G1 the steward's
famine 13% and 13% (25% and 25%: back in its band). The 120-day seed 2 found eleven methods
(eight before), the plough, tallies and law among them, and ended at 166 people with 6
deaths (171, 17). It did not find bronze. `soc.summary().shortfalls` says what is short.
Still to come on the ladder: writing, money, irrigation, iron, markets, the state; and
the done test (a long game past the town on methods it found, a tribe that doesn't find
them held at its level's ceiling).

### 14.34 The rest of the ladder, and the done test (vision_plan.md phase 2, 2026-11-29)

**Six more methods, as data** (`config/techs.json`): **Writing** (tallies; it codifies the
tribe's knowledge, insight ×1.2, order reaches ×1.15), **Money** (tallies: the clans' trade
fetches ×1.25, a household's venture makes ×1.2), **Irrigation** (the plough: fields ×1.3,
and a drought spares them: events.json `crops_spare_by`), **Iron** (bronze: felling and
quarrying ×1.25, +3 ATK), **Markets** (money: ventures ×1.3, trade ×1.2), **the State**
(law and writing: order reaches ×1.5, one more Vice-Chieftain). Two new effect stats,
`trade` (folded into a clan's quote and a caravan's rate) and `venture` (a tavern's brew,
a workshop's multiplier and both in `venture_income()`), and one new practice, `trade`:
money and markets are found by the trade the households already do. Every unit of worth a
household pays to the stores or to a workshop's household teaches `methods.trade_practice`
(4) seconds of it (`society.gd note_trade()`), and a trade with a clan 60 (rules.json
`folk.trade.practice`).

**The done test.** `evo.forbid` (a list of methods the tribe cannot find; pacing.gd
`--forbid=`) is the control. Seed 2 over 120 days:

| | day 60 | day 80 | day 100 | day 120 | deaths | methods |
|---|---|---|---|---|---|---|
| all methods | 82 | 154 | 231 | 249 | 14 | 16 (all but bronze and iron) |
| post-bronze forbidden | 75 | 140 | 157 | 173 | 10 | 8 |

The control reaches the town and stalls at its ceiling (157 → 173 over the last twenty
days). The tribe that finds the methods keeps climbing, but it doesn't reach the city's
500 within 120 days either. So the test holds for the town's ceiling; a longer game is
still to come for the city's. 16 seeds × 60 days: 91 people (82), deaths 4.2, none died
out. G1: the steward's famine 13% and 13%; the canary moved nothing. Bronze is still not
found in these games, so iron isn't either (open: copper and tin in reach, or the
smelter's practice).

### 14.35 Scouting priced, and bronze found (2026-11-29)

**Why bronze was never found.** Tin lies 1450 paces out under the fog, and nothing in the
model sent anyone to look: scouting was only a player's order. **Scouting is now a priced
choice** (`society.json explore`, `society.gd explored_coverage()`): its demand is the
level's hands per head for knowledge times the share of the land within the level's
`reach` not yet seen, so a band sends a scout now and then and a tribe that has seen its
land sends none. A scout walks all the way to the spot they set out for (seen from afar is
not searched) and looks as hard as a seeker (`seek_range`, `discovery.activity.explore` 8).
The old auto-scout read every fog cell's river and region every call (24 ms); they are now
kept per cell (`_cache_cell_region`).

**What it shook loose: roads.** Road making needs 60 s of scouting, so the autopilot never
had roads before; with scouts the band learned it by day 19 and laid road after road, its
one or two builders on them while the beds stayed full (people at day 60: 33, against 93
with roads off). Three fixes of the price and one of the level: a builder goes to the site
worth most now (`sim.site_for`, `soc.site_price()`: the planner's `build_price`, not the
oldest site), a road being laid doesn't hold up the next building (`improve.open_sites(true)`),
a road is priced by the walk it saves (labour × the walk's share × 1 − the trail's speed over
the road's × the share of the traffic near the village not yet on road: `roads.unpaved_share()`),
and roads wait for the town (rules.json improvements road `when.level`, a new condition
`level` a game master can use).

Measured: 16 seeds × 60 days 96 and 83 people (91, 91). Seed 2 over 120 days found copper on
day 11, tin on day 78, then bronze and iron: all eighteen methods, 198 people, 16 deaths. The
canary's two 8-day steward games both went hungry (a band of eleven gives one hand to the
scout); left as measured, not tuned (the parameters will move again).

### 14.36 Every clan on the model's day (vision_plan.md phase 3, 2026-11-29)

**One day for the calculator and the clans.** The year's day of `tools/society_calc.gd` (every
hand placed where its weight is greatest, food's two windows, the stores carried over) is now
`society_model.gd day_consts()` and `day_step()`; the calculator calls them (it had been broken
since the methods moved to data: `meal_fill_fire` became `meal_fill` plus the methods' `meal`,
now an option of the day) and lands every level's R in its band again.

**Each clan is an aggregate society** (`rivals.json society`, `rivals.gd _society_day()`): once a
day its hands are placed by that day at its level (the highest whose people it has and whose
buildings' methods it knows), on its own land (the wild and the hunt at `land_k` of the level's
Y: the food on the map within `survey_r` of its fire). It grows by `birth` while its look-ahead
coverage is at least `secure`, loses people by what a day could not feed, and learns the
methods of `config/techs.json` by the tribe's rule: practice times 1 + necessity × the shortfall
of the need a method relaxes, and faster (`contact`) a method a people it has met knows. Its era
is its methods' (`growth.era_days` and `catch_up_chance` are gone), its people are its own
ceiling's (`people.max_pop.per_our_pop` is gone), its levy a share of its grown-ups by temper.

**A raid is a priced choice** (`rivals.raid_plan()`): for each band it could send, the chance it
wins (its power against `catch` of the force of the squad our War Chief would send: a raid is
hit and run), the food it would carry home (`carry` a raider, at most `steal` of our stores)
valued at `greed` plus its own food shortfall, less the raiders it would lose. It raids with
the best band when that is above 0, so hungry clans and rich, ill-guarded villages see raids
and a fed clan facing a strong tribe waits; threat grows with what we have and how we guard
it, never with how many we are (`raids.size.per_our_pop` is gone). A coalition joins a band
likelier to lose than win (`raids.coalition.below`, in place of `min_pop`).
`rivals.summary()` gives each clan's `society`: people, level, stores, land, methods, what is
short, and its last look at a raid.

Measured (8 seeds × 60 days, The Ford): 90 people at day 60 (96), 4.4 deaths (4.9), 23 clan
raids in the 8 games (31). The clans end at 130 to 152 people in all, the largest 28 to 31,
and differ by seed. Two knobs of the new rules were set once, not tuned: `food_ref` to the
food a clan has near its fire (11 to 20 nodes), and `catch`. Not done yet: trade when the
clans' prices differ (their traders still come by a clock), and a far settlement of ours run
on the same day.

### 14.37 Trade by prices; the player as influence (vision_plan.md phases 3 and 4, 2026-11-30)

**Clans trade when prices differ** (`rivals.trade_gain()`): a clan prices a good at its trade
value times 1 + its shortfall of the need the good serves (`traders.serves`), and its trader
sets out only when what it wants over what it sells, at its prices, beats the same at our
market prices by `traders.margin`; the deal meets halfway. A clan's society starts from the
methods it is said to know (`knows`).

**Policies that grow with institutions** (`config/policies.json`, each opened by its method,
each moving parameters only): **Land** (the plough: common fields, or family plots: fields
×1.15, keep ×1.1), **Courts** (law: the elders, judges: order's span ×1.25, or harsh
punishment: ×1.5 and mood −4), **Labour** (the Code: free hands, or a levy: building ×1.3,
mood −3), **Markets** (money: custom, or an open market: trade ×1.2, ventures ×1.15).

**Dilemmas from the state** (`rules.json state_dilemmas`, `sim._state_dilemma()`): conditions on
the society (new condition keys `short`, `gini`, `keep_below`, `civic_below`, `policy`, beside
`level`) raise a **strike** (households keep little and care little for the commons), a **dispute
over the fields** (the plough known, the fields common, the purses apart: one answer is the Land
policy), a **rich family's offer** (the purses far apart in a large tribe); **overpopulation**
now waits for the food to run short as well as for the size.

Measured (8 seeds × 60 days, autopilot taking each dilemma's first option): 91 people at day 60,
8.6 deaths; overpopulation came 8 times, the field dispute 8, the rich family's offer 12, the
households' grumble 19, the strike none (households did not fall that low in 60 days). The
merge of the walls and settlements work (1ab4219) had already moved raids from 23 to 38 and
deaths from 4.4 to 6.1 in the same 8 games; left as measured.

### 14.38 The town's ceiling was a mispriced site (2026-11-30)

The 200-day games stopped near 215 people with or without the late methods, fully short of
food. The cause was §14.35's dearest-site-first: `site_price()` read `build_price()`, which is
the planner's question (should another be laid out?) and returns 0 for a field while any field
is a site and for a one-count building once one exists, the site itself included. Every needed
site was priced 0: in the day-200 town a road (0.005) had 8 builders while two half-started
fields and a granary had none, the planner could lay out nothing more while they waited, the
39 field places stayed full and a hundred more hands gathered the wild. Fixed in the price:
a site is priced by what it adds, not counting itself (`build_price(r, site)`), and a field (a
dock) is worth building while the tribe puts more hands on food than all its fields and docks,
built and being built, have places for (in place of "every place taken at this moment", never
true at dawn).

Measured: 8 seeds × 60 days 103 people (91). Seed 2 over 200 days:

| | day 50 | day 100 | day 150 | day 200 | methods |
|---|---|---|---|---|---|
| all methods | 74 | 228 | 277 | 328 | 18 |
| post-bronze forbidden | 62 | 125 | 197 | 265 | 8 |

The methods now lift the curve (328 against 265), and both still climb at day 200 (about one
person a day); neither is a city yet, and food is still what binds in both (its shortfall 1.0).

### 14.39 Succession and schism; emergence measured (vision_plan.md phases 4 and 5, 2026-11-30)

**Succession.** An office lost to a death or a departure (not a dismissal) is state:
`sim.offices_lost`, read by the condition `vacant`. The state dilemma `succession` offers the
late holder's kin (the blood inherits, ranked +10), the ablest (lore for the Steward, the
hardest hitter for the War Chief; ranked -5) or an empty seat; the story action `appoint`
fills it or puts the loss to rest. **Schism**: a tribe of 60 or more whose spirit is at least
0.3 short splits over a prophet of a spiritual temper: a shrine of their own, one faith, or
the faithful leave (`depart`). **The era dilemmas** keep their trigger (the methods found)
and now name the need most short (`lacks`, society.gd shortfalls).

**The divergence report** (`tools/metrics.gd --emergence`) reduces each game to its
structure (shares of the hands in the second half, Gini, methods, log size, war) and compares
groups of policy × land with seeds within a group. Three new policies differ in structure, not
food: `commons` (heavy tribute, levy, judges, tillers), `households` (light tribute, plots,
open markets, peace, foragers), `warlike` (hunters, war contracts, harsh courts). On a
standard random map over 30 days, steppe and woodland, two seeds each: distance between
groups 0.150, within 0.085, ratio 1.76 (bands: 0.05-0.6, at least 1.25). War and the Gini
set the groups apart most: woodland games are raided (war 0.4-0.7), warlike games eat less of
their hands in food (0.59-0.62 against commons' 0.71-0.72).

**The stylized facts** on the same games: growth presses against the land holds (food short
0.57 on days growth stalls, 0.30 when it grows), inequality grows with keep holds (corr
0.97). Two fail, recorded and not tuned: food's share *rises* with methods in the first 30
days (corr +0.40: the first methods come while the band is still building its homes, so the
share of food climbs as shelter is met; the fact is about the long climb, which these games
are too short to show), and richer games are raided *less* (corr -0.30 over 12 games: the
land decides raids more than wealth here, and woodland games are both poorer and raided more).
Order past face-to-face size is n/a: no game reached 150 in 30 days.

### 14.40 The marketplace (2026-12-04)

**Trade is measured** (`marketplace.gd`, `sim.mkt`, docs/simulation.md §12.7). Every good that
changes hands for money is trade: the stores' hand-out paid for by a household
(`soc.pay_for()`, now shared with the stalls), a piece sold over a stall, a workshop's fee, a
tavern's drink. Its worth a day, smoothed over three days, is the turnover; the condition
`trade_above` reads it. **A market is a building of the plan**, priced like the others by how
short its need is: comfort's value times how far the turnover has outgrown what the markets
carry (structures.json `market.carries`: 20, 60, 200 a day). It is laid out on the plaza once
there is trade, and grows in place (stalls → square → grand market, the same footprint).
**Makers sell over its stalls:** a maker with no workshop takes a free stall by day, works
×1.15-1.25 faster than at home (no hawking from door to door), and each piece goes there and
then to the household that wants it most and can pay. The buyer pays the maker's family, not
the commons; a tenth is the market's dues. So a market moves money from the commons to the
makers, the first private trade between households.

Two findings while building it. The planner lays out only what is in the build menu
(`D.VILLAGE_BUILDS`): the market was never laid out until it was added there. Priced at the
flat `other` (0.5) it was laid out but never grew: a busy town always wanted something
dearer. Its own price fixed that.

Measured, seed 2 over 120 days on The Ford: turnover is about 5-10 a day in a village of
40-90 (spiky: a round of tools handed out at once), 20-50 in a town of 150-200. The stalls rise
at day 63 (55 people), the square at day 107 (140; held a while for a Builder, the rank every
upgrade needs), the grand market at day 110 (190), with about 150 pieces sold over the stalls
in all. No invariant broke. Still open: few makers stay at the stalls (often none in the town,
whose makers have workshops), so most of the trade remains the stores' hand-out. The stalls'
gain is small beside a workshop's. A market whose prices clear flows (§14.30) would give the
stalls a stronger reason.

## 15. Households: each family in its own interest (plan, 2026-11-28)

**Why.** In the first cut one rule decides every hand: the tribe's price times the person's
productivity (§8), and in practice the Steward reads it for everyone. At 100+ people the
village looks like one mind moving pieces: no one shirks, haggles, gets rich or leaves for
a better life, and no one builds anything the Steward didn't plan. §10 left ownership for
later ("households keeping part of their trade's output"); this section plans it. It is a
plan to iterate on, not settled; the open questions are in §15.11.

**The idea in one line:** the tribe's prices stay the signal, but **each person reads them
through their own interest**: what they keep of what they make, what they like doing, what
it costs them. The first cut is the limit of this model where everything is shared and
everyone cares for the whole, so nothing that works today has to be thrown away.

### 15.1 What stays, what changes

- **Stays:** the nine needs, coverage, benefit, the six channels, and the price
  `V × N × ΔB` (§4, §5, §8), still computed once a round (`soc.round_start`). Prices remain
  the one signal everyone reads; no rule is added for one case (the invisible hand, §8).
- **Changes:** *who* weighs the price and *what share of it is theirs*. The Steward goes from
  placing every idle hand to running the commons: public works paid from tribute (§15.5).
- **A household is a family** (`E.Family`, families.md, built 2026-12-02): it owns the
  purse, the goods and the homes and keeps a ledger of what each member brought; each
  member still chooses their own work by §15.3. A family of one is the old one-person
  household. The rules that read a household (Gini, envy, homes, ventures) count families
  (`fam.households()`), and per head where it matters (`gini_per_head()`,
  `purse_per_head()`). A marriage allies two families but merges nothing: each keeps its
  own purse (families.md §4.8).

### 15.2 Income: the share kept

Work is valued at the price of what it supplies: a hand's day on need j is worth
`p_j × s_u(j)`, the price times their own supply. Of that:

- the worker **keeps** `keep`: it goes to their family's purse (`f.purse`, `soc.purse_of(u)`; it was `u.wealth` before families, in the same value units
  as §10's wealth). Until goods are owned (stage 4) **a purse is a claim on the commons**,
  a ledger of credit, not goods: whatever a household's private project draws from the
  common stores (wood, stone, the food and tools of the hands it hires) is charged to its
  purse at the going price, so the same output is never spent twice;
- the **commons** gets `1 − keep` as tribute: the common stores (the goods themselves stay
  in `sim.stock`, as now) and a public purse for public works.

`keep` is set **by level** (`society.json households.keep`): a band shares all (0), a
village keeps a little (~0.3), a town most (~0.6). The Council's policies move it (a
tribute policy: heavy, light, tithe in food...), so it is a lever with a cost either way.

In a band the reward for work is **esteem**, not wealth: work for the commons raises
morale and bonds with those who gain by it (`u.morale`, `u.bonds`, already there). Esteem
is the band's currency; wealth replaces it slowly as the share kept rises.

### 15.3 The choice: each person's own payoff

A person choosing work (when idle, as now) weighs each job j:

```
U_u(j) = p_j × s_u(j) × (keep + (1 − keep) × civic_u)   what the work earns them, and what they care that it earns everyone
       + taste_u(j)                                        what they like: calling, traits, friends and kin working there
       − cost_u(j)                                         the walk, the risk (weigh.gd), fatigue for heavy work
```

- **civic_u**, how much they care for the commons' gain, is the scale lever. It is high in
  a band, where everyone sees everyone's work, and falls as the tribe outgrows that:
  `civic = civic_band / (1 + (N / n0)^k)`, raised by order's coverage (watched work:
  `order_coverage()`), and leaned by traits (devout up, lazy down; a culture pack may add
  generous or greedy). `n0` is a Dunbar-like size, tunable (~60-150).
- **taste_u(j)**: the calling points they have at the trade (`u.calling`), their traits
  (gluttonous to food, devout to rites, belligerent to the hunt and arms, cautious to
  building and stores, lazy to light work), friends and kin at the same work (`u.bonds`,
  `parent_id`), the parent's trade. Small next to the price, so it shapes ties, not famines.
- **cost_u(j)**: the walk in time times labour's price, the risk from `weigh.appraise`, and
  fatigue for heavy work (`u.fatigue`).
- **A soft choice**, not the maximum: `P(j) ∝ exp((U_u(j) / U_u* − 1) / T)`, where U_u* is
  the person's best U; T tunable (`temper`). People mostly take their best work, not
  always, so the village stays lively. **U is normalised by the best** because prices scale
  with N (`V × N × ΔB`): a fixed T on raw U would give a band random choices and a city
  none (25× larger U at 500 than at 20). The draw uses the sim's seeded RNG, so a seed
  still plays the same game (`test_determinism`).

**What keep and civic do, and don't.** The factor `keep + (1 − keep) × civic` is the same
for every priced job a person weighs, so **it never changes which priced job ranks first**:
that is still price × own productivity, as in the first cut. What it changes is the earning
term's weight *against everything that isn't paid by the commons' price*: taste, cost, and
the unpriced choices: **leisure** (rest, crafts and rites taken up idly: `job.leisure`,
weighed at a `leisure` value of its own) and **private work** (one's own project, kept
whole). A low factor lets leisure, the easy job and one's own projects win: that is the
shirking of §15.6, and the reason order (raising civic) or a higher keep wins work back. It
ranks jobs differently only where keep differs by job: common fields against household
plots (§15.11 H3), the commons' crews against private hire.

**The first cut is the limit:** with `keep = 0`, `civic = 1`, no taste or cost and T → 0,
U is today's `best_for`: price × productivity. So the households model can go in one knob
at a time, measured against today's balance at each step.

**The Steward fades with size.** The share of the idle the Steward places is `civic`
(all in a band, few in a town). The rest choose for themselves by U. The Steward keeps
the public works crews (§15.5) and advice.

### 15.4 Spending: what a purse buys

A purse is worth something only if it buys things a household wants. In order of the work:

1. **A better home**: a household with enough in its purse upgrades its home (hut → large
   hut, a longhouse for kin). Room for births and comfort for the kin.
2. **Private buildings that pay**: a tavern (brewing turns surplus grain into comfort:
   patrons pay the owner), a workshop (its trade's productivity, the potters' yard and
   weavers' hall of step 5), a market stall. A household builds one when the purse covers
   its cost with a margin and it pays back over its life (`society_model.payback`): its
   income against its cost. It is built by hands it hires, paid from the purse at the
   going price, so builders see a wage like any other price.
3. **Goods** (stage 4 of §15.10): tools, cloth, pots owned by the household, not the
   common stock.
4. **Feasts and gifts**: esteem and bonds; a rich family may fund a festival.

**Public goods are the Council's.** Walls, roads, granaries, the council ring, temples:
everyone gains and no one household gains enough to pay, so they are built from tribute by
price (step 10's rule, §14.15, §14.18) and payback against their cost. This is how walls
and roads come: the safety price rises as rival bands grow, the walk's price as the town
spreads, and once their payback clears the cost the Council raises them. Taverns, markets
and workshops come from households, because they pay their owners.

### 15.5 Prices: from the planner's to the market's

- **First cut: the planner's prices for all.** `V × N × ΔB` already falls as a need is
  covered, so it acts as a demand curve. Households only respond to it. The tools glut
  (60 of 139 making tools at day 120, §14.19's city run) is a wrong price to fix first, not
  something households should hide: with a right price, toolmakers would leave as it falls.
- **Later, private goods priced by trade.** Once households own goods (stage 4), a private
  good's price moves each round with what households want against what is offered:
  `p ← p × (1 + k × (demand − supply) / supply)`, clamped. Public needs (safety, order, the
  walk, the stores) keep the planner's price, paid from tribute.

### 15.6 What it should produce (§11's loops, and new ones)

Without a rule of their own:

- **Shirking at scale**: as civic falls and keep is low, a big tribe's people take more
  leisure and the easiest work. Order (keepers, the council ring) or a higher keep wins
  the work back. Order's demand rises with size for a reason (§6).
- **Specialisation**: what pays its holder best is kept up; a craft no one buys is dropped.
- **Inequality**: skilled and lucky households grow rich. Envy is a cost: the poor's
  contentment falls by the spread of purses (a Gini term in `mood_term`), and order's
  demand rises with it.
- **Leaving**: a household whose standard falls below a neighbour's leaves (already in the
  growth channel); a rich family taxed hard may found an outpost.
- **Disputes**: high tribute with low civic raises a Council dilemma (a strike, a refusal),
  in the shared dilemma format (`config/dilemmas.json`).
- **Patronage**: a rich craftsman pays a pupil (the `train` service, with a purse).

### 15.7 The parameters (`society.json households`, all tunable)

| Key | What it sets | To start |
|---|---|---|
| `keep` per level | the share of their work's value a household keeps | band 0, village 0.3, town 0.6 |
| `civic_band`, `n0`, `k` | care for the commons, and the size where it halves | 1.0, ~100, 2 |
| `civic_order` | how much order's coverage raises civic | 0.5 |
| `traits` | each trait's lean on civic and on taste per need | small, ±0.1-0.3 |
| `taste` | weight of calling, kin and friends | ~10% of a typical price |
| `temper` (T) | how often people pick less than their best, on U normalised by their best | fitted so ~70-80% take their best, at every size |
| `leisure` | the worth of an idle hour against normalised pay | fitted: little shirking in a band, some in a town without order |
| `steward_share` | the Steward's share of placing, as civic | = civic |
| `envy` | contentment lost per unit of Gini | fitted |
| `build_margin` | purse over cost before a household builds | 1.5 |
| `price_k`, `price_clamp` | how fast a traded price moves, and its limits | 0.1, ×0.25-×4 |

They are tunables in the sense of `make_it_fun.md`: chosen by the measures, per challenge
level if wanted (`work.by_challenge`).

### 15.8 Cost and determinism

- **Performance:** prices once a round, as now. A person decides only when idle, over the
  jobs open to them (about a dozen), so each decision is small and the whole is O(people).
  No rule loops over everyone for each person (purses for the Gini are summed once a round).
  `test_perf` guards it.
- **Determinism:** the soft choice draws from the sim's seeded RNG; `test_determinism`.
- **Saving:** a family's purse (`f.purse`) and the public purse are lowercase and saved; the config is
  UPPERCASE or `Config` data.

### 15.9 For a game master

- `soc.summary()` gains the households: total and public purse, the Gini, the richest
  households, keep, civic, the share the Steward places, traded prices.
- Story actions and conditions: `give_wealth` (to a person or the commons), `tribute`
  (set by policy), conditions on `gini` and `public_wealth`.
- Policies: tribute heavy or light, common land or household plots, price limits.

### 15.10 Order of work

*Since 2026-11-28 the order of the whole project is [vision_plan.md](vision_plan.md)'s:
its phase 0 (one economy, methods as data, one level, the storyteller switch) comes before
stage 2; stages 2-5 below are its phase 1.*

Each stage is measured as now: the tests, G1's bands (`tools/metrics.gd`), 8 seeds × 60
days with no band dying out, the 120-day city run (`tools/pacing.gd --save`, opened in the
game), and the baseline rewritten.

0. **Fix the tools price** (prerequisite, *done 2026-11-28, §14.20*): 60 of 139 making tools at day 120 means the
   price over a tool's life is wrong at size, and household pricing would amplify it. To
   check first: whether tool coverage is tools in use against the tool-using hands
   (toolmakers counted if they use tools), whether ΔB reaches 0 strictly at coverage 1,
   and whether one maker's ΔC is the steady stock they keep up (make rate × wear days),
   not their output added onto a full stock. Done when the 120-day seed has ~5-10% of
   hands on tools.
1. **The personal choice**: taste, cost and the soft choice (T on normalised U), with keep 0
   and civic 1. *Built 2026-11-28 (§14.21); the walk and the risk as costs wait for stage 2.*
   Should leave the balance about where it is, while the village looks less uniform.
2. **Purses and civic**: keep by level, civic falling with N and rising with order, the
   Steward's share fading, a tribute policy. Check that a self-interested town still farms
   (food's price must rise fast enough when stores fall). *Built 2026-11-28 (§14.26), with risk as a cost; a town of
   150 still farms. Leisure stays 0 (H6).*
   Stage 3's first part, homes bought and owned by households, *built 2026-11-28 (§14.27)*.
3. **Spending**: home upgrades, then the tavern with brewing, then workshops; public works
   by price and payback from the public purse (walls, roads).
4. **Owned goods and traded prices**: tools, cloth and pots owned by households, prices that
   move with trade, a market where they meet. *Traded prices built for purses 2026-11-28 (§14.30); choice by
   them needs supply and demand as flows first. Owned goods built 2026-11-28 (§14.31).*
5. **The consequences**: envy and the Gini, leaving, disputes as dilemmas, patronage. *Built
   2026-11-28 (§14.32).*

### 15.11 Settled after a review (2026-11-28), and still open

A review of §15 answered the first questions:

- **H1. A purse in value is enough until stage 4**, kept as a claim on the commons (§15.2),
  provided it buys something visible at once: home upgrades, feasts and gifts, hired
  builders. Owned goods wait until the utility rule is proven, which also saves an
  inventory refactor.
- **H2. Food still pays while keep is the same for every job**: keep and civic scale every
  priced job alike (§15.3), so food wins whenever its price does, and its price rises as
  stores fall. Still to check in the calculator before stage 2: at keep 0.6 and civic 0.2,
  food's price outbids comfort before C_horizon drops below 1.1, with leisure in the choice.
- **H3. Common fields by default**, through the village. **Household plots or common land
  is a Council policy** from the town: plots raise keep on farming (more food) at the cost
  of inequality, envy and land disputes; common land taxes the harvest with less spread.
- **H4. No new number for esteem**: morale and bonds carry a band. If standing matters to
  politics later, it is computed when asked (bonds, skill, lineage), not kept as state.
- **H5. What the player sees**: the purse on the person's sheet; the public purse, the
  Gini and civic on a Society panel; private builds (a tavern, a longhouse, a workshop) and
  rich families' feasts in the chronicle, by name.

Still open:

- **H6. Leisure's worth**: what an idle hour is worth against normalised pay, fitted so a
  band hardly shirks and an unwatched town does (§15.7 `leisure`).
- **H7. Private work's keep**: is one's own project kept whole (keep 1), or taxed like any
  income? Taxing it is the Council's lever on the rich.
