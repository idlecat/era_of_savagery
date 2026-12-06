# Next steps: what the docs review found and what to do about it

Consolidated 2026-12-05 from two reviews of every doc in `docs/`
([next_step_ds.md](next_step_ds.md), [next_step_z.md](next_step_z.md)), both written
2026-12-04, against the goal — a society whose behaviour emerges from simple rules, fun to
watch and steer ([VISION.md](VISION.md) §1, §4) — with their load-bearing claims checked
against the code and the configs, and corrected where a check failed. Reviewed and corrected
in place the same day: the art experiment is the births gate alone (its risk arm is built
already and measured not the reason), turn_model.md's held steps are 2 and 4 (not 3), and
four citations fixed. Where the two reviews overlapped
they agreed; where they differed (chiefly the order of work, §10) this doc says which way
it goes and why. It sits beside [vision_plan.md](vision_plan.md): the plan's phases stay
the frame, and this doc names the work the review found inside and between them.

Nothing here is decided. Each proposal states its rule in one sentence of real-world logic,
what it should produce without a rule of its own, where it would live, and how it would be
measured — the convention of [weigh.md](weigh.md) and [families.md](families.md). Numbers are
data; nothing bypasses the one rule (fix the price, not the symptom). The decisions that
belong to the designer are §9; they continue vision_plan.md §6's numbering (D1–D4).

**How to read it.** §1 is what the review found. §§2–7 are the work, grouped into tracks:
the readable game (§2), the broken prices (§3), turnover (§4), families acting on families
(§5), the land and the year (§6), the world beyond the wall (§7). §8 is measurement — the
goal's own test. §9 the decisions, §10 the order of work, §11 the docs themselves.

**What is strong, before any finding.** Every claim in the docs is measured, failures are
recorded with their diagnosis (society.md §14's build log is a model of what a design log
should be), decisions carry their reasoning, and "fix the price, not the symptom" is applied
ruthlessly in the record. The battle lab, the replay fingerprints and the balance canary
make the design something one can actually reason about. The model's spine is sound: nine
needs, one price rule for every actor (our households, the Steward, the clans' aggregate
days), and the families/gossip/danger-memory layer is the most "real society" thing in the
game. The findings below are mostly places where a system stops one step short of the
dynamics it promises.

---

## 1. What the review found

### 1.1 Nobody has ever seen a city

The best measured game reaches 328 people at day 200, still climbing about one a day
(society.md §14.38, §14.19 D); the City victory wants 500 for the tier and **1,000 alive
through a winter**. Phase 4's done test — a city by policies and dilemmas alone — is still
open, and it is the goal of the whole project (VISION.md §1). It is the biggest open risk,
and it is carried today as a footnote rather than as the project's north test (§8 M5).

### 1.2 Two known-broken prices are still open

The art/comfort price (society.md §14.22, §14.26, still "waits") and the traded prices
(§14.30: stock-against-want is not supply and demand) break the first pillar. They gate the
household economy's whole promise: keep + civic multiplies every priced job alike, so it
never reorders priced choices (§15.3), and household self-interest therefore produces only
shirking and taste today. The "each family in its own interest" layer is a knob, not an
engine, until it gets its teeth: traded prices (§3), owned property (§5.4) and
family-specific costs (the walk from *their* home — already real).

### 1.3 The society has no turnover, and that has frozen the systems built for it

Death by harm has been made rare by design (weigh.gd, danger.gd: deaths 5.5 → 1.5 a 12-day
game, weigh.md §5), and nothing else ever takes a person. A 120-day town of ~200 sees
**14–17 deaths in all** (§14.32, §14.34, §14.35), most of them in the early band years. The
consequences are measured:

- **succession and the heir question almost never arise** — no heir question in four 60-day
  games ("with no ageing a head seldom dies", families.md §6 step 4); the office succession
  fires only on a vacancy (§14.39);
- **skills top out low** — routine XP stops at the rank band's cap and trials seldom
  complete: "only a handful reach level 5 at all, and almost nobody reaches 8" (families.md
  §6 step 6), so skill fading's premise "doesn't hold yet";
- **oral loss**, the one rule that can lose a method, needs a death to fire;
- whoever is rich at day 60 is rich at day 200: elites freeze, offices never change hands,
  inheritances almost never happen.

### 1.4 Inequality has no teeth at the person scale

The Gini moves mood (−10 × Gini) and order's demand (× (1 + Gini)), and purses buy goods,
homes and ventures — but **no rule lets one family take from another, bind its labour, or
owe it anything**. Inequality never produces a visible act between two named families: no
theft, no debt, no tenancy, no hired work. So the dispute and strike dilemmas fire off
numbers, not from anything anybody did to anybody; envy never brings a family to despair
(§14.32: "envy alone (12 at most) doesn't bring a family to despair (15)"); quarrels are so
rare that no feud ever forms, so feud territory (alliance below −30) is unreachable.

### 1.5 A lot of built content is dormant

The heir question fired zero times in all measured games (families.md §6 step 4), the strike
zero times in 60 days (society.md §14.37), and no match ever crossed a feud (families.md §6
step 7: the `family_marriage` dilemma was never asked). Dormant content is a design smell:
either the conditions are mispriced, or the world lacks what would trigger them (1.3, 1.4),
or the content does not belong. Nothing today reports which dilemmas fire (§2.6).

### 1.6 The invisible hand is the game's story, and it is invisible

VISION.md §4's readable test asks whether a player can "point to a change in a person's work,
explain what prompted it and predict what a Council decision might change" — but **no screen
shows a price** (verified: `hud.gd` displays none), no person's sheet says *why* they took
their work (the weighing in `choose_for` is computed and thrown away), and the binding
constraint appears only inside the Settlements panel (`places_summary()`'s `binds`), not
where a player looks. `soc.summary()` and the metrics already compute everything a Society
panel would show; society.md §15.11 H5 designed that panel and it was never built.
Likewise `E.Family.history` **is written** — splits, foundings, heads, joinings, ends,
inheritances, marriages (`families.gd`) — and the HUD never reads it.

### 1.7 The headline emergence claims are untested where they matter most

The CI emergence run (§14.39) reports: **order past face-to-face size is n/a** — no 30-day
game reaches 150 people, so the model's central mechanism (the village → town step through
institutions) is never measured; **wealth against raids fails** (corr −0.30: richer games
raided less — which is deterrence *working*, measured as failure); **food's share against
methods fails** (corr +0.40 over 30 days, too short a window by the log's own diagnosis).
The loops society.md §11 promises (overshoot, the poverty trap, knowledge fragility, the rich
target) are not measured at all.

### 1.8 The walk gap is the biggest model-vs-game divergence

The model's target is 25–35% of work time walking; the game measures 43–55% (society.md
§14.1–14.2), even with trails and roads. The whole village level binds on the walk (§7), and
the model promises roads, granaries and oxen cut it — but no long run shows the walk actually
falling, and the number is tracked nowhere at town scale.

---

## 2. Track A — the readable game (presentation; no model change)

The highest-leverage fun work, and all of it shows or reports state the game already has
(A6 is a metrics report, not on-screen presentation). It should leave `replay.gd`'s
fingerprints untouched (except where it saves a new field, A1).

- **A1. A "why" on every person.** At decision time, keep the reason (a small dict on the
  person: the top few priced jobs as price × productivity, the taste term, the cost, the
  winner's margin over the runner-up — a dozen keys, saved, not a `_cache`), and show it on
  the person's sheet: *"She gathers berries — food's price is 14, twice anything else she
  could do; her sister is at the same work."* This is what makes the winter playtest's
  question 3 answerable with the game's own reasoning, and what lets a player *predict* what
  a Council decision changes — VISION.md §4's readable test, exactly. The cheapest investment
  in the vision's own success criterion.
- **A2. A Society panel.** H5 designed it (the public purse, the Gini, civic); add coverage
  and price sparklines per need, and the walk's share of work time (1.8). `soc.summary()`
  computes nearly all of it. A stock-board of the invisible hand is thematically the point of
  the game.
- **A3. The binding constraint always on screen.** Give `places_summary()`'s `binds` a
  permanent HUD home, with its number: "what holds us back right now" is the one-line answer
  to "what should I do next".
- **A4. The family story.** A per-family timeline in the Families panel from
  `E.Family.history` plus the chronicle lines that name the house (founded, split, the winter
  it nearly lost, the wedding, the office won); the person sheet's family line links to it.
  Attachment is the stated source of the fun (make_it_fun.md) and families are its best
  vehicle. Nearly free.
- **A5. The year's report.** The calculator's per-season table (`society_calc.gd --seasons`:
  the autumn rush, the winter workshop, 0% field hands in winter) is the year's story;
  surface the game's own measured version as a panel after each year, so the rhythm the
  model produces is something the player sees rather than a metric.
- **A6. A dilemma-firing report in `tools/metrics.gd`.** G1 measures how *often* dilemmas
  come, not *which*. A count of which state and family dilemmas fired in N-day games would
  have caught the strike, the heir question and the feud marriage being dead content (1.5).
  The cheapest guard against the project's main content smell; add it to the emergence run.
- **A7. Social moments made spatial.** A wedding is a chronicle line and a morale bump; make
  it a *gathering*: the pair and their kin at the fire in house colours, a ring of dancers
  (the festival dance exists). A notable funeral the same: the household at the grave. While
  a dilemma is open, the elders and office holders gather at the ring *in the world* (the
  `voices` system already names them). A branch's new home gets its feast. All reuse existing
  verbs; all turn bookkeeping into theatre.
- **A8. Two new playtests** beside the winter playtest in make_it_fun.md: the **society
  playtest** (at ~200 people, can a player explain why one person works where they do, and
  predict what a tribute change does?) and the **family playtest** (follow one house through
  a winter, a split, a wedding — can the player tell its story without reading the
  chronicle?).

---

## 3. Track B — fix the broken prices (the pillar says so)

- **B1. Traded prices as flows** (§14.30's own conclusion). Demand and supply measured as
  flows (made a day, used a day, measured like the rates), a price that clears them, and a
  check that it tracks the planner's marginal value. This is more than the market's fix: it
  unifies the **two-currency problem** (§14.28: "payback against cost in one unit waits for
  traded prices"), the deepest architectural wart in the households layer. Until then a purse
  is a claim on the commons and the price level is pinned at 1. Prerequisite of debt (§5.2),
  employment (§5.3) and the market's growth.
- **B2. The art/comfort price — the households' longest-open bill** (§14.22, §14.26; decision
  D10). Comfort's price reads the goods in store, not the hands at art, so it is the one
  price that does not fall as hands are placed (the tools-glut pattern of §14.20) and the
  left-over hands pile into art. The principled repair — count the carvers, as every other
  need counts its hands — has been measured twice and left out both times (§14.22: skill
  sensitivity to 0.15 and the hoarder's famine to 50%; §14.26, with risk priced: the
  steward's famine 1 → 3 runs in 8 on both seed sets, though it moves almost no hands —
  comfort 8% → 7%). §14.26 names the channel: **births** — food security lets births spend
  the stores the comfort hands would have gathered (900 food against 765; the stores reach a
  lower low). So the experiment to run first is on the births side: read the food-security
  gate (`secure_from`/`secure_to`, §14.6, §14.19, open #12) against the stores **net of the
  mouths the births themselves will add**, so a birth cannot spend a security it is about to
  lower. Counting the carvers is the control. (A second arm the first drafts carried — pricing
the risk of outside work — is no experiment: risk has been a cost of every choice since
households stage 2, and §14.26 measured the carvers with it priced and found "Risk was not
the reason".)

**D10 pilot (2026-12-05):** two matched seeds (47–48), 12 days on The Ford, policies steward/hoarder/feaster, normal challenge. The birth projection reduced mean births from 3.5→1.0 for the Steward and 6.0→1.0 for the hoarder; feaster changed 1.0→0.5. Mean end food changed 47→68, 67→94 and 52→30 respectively. Mean minimum stores (in days of eating) changed 0.00→0.00, 0.56→0.85 and 0.01→0.00. The art-hands control left births at 2.5, 6.5 and 1.0, with minimum stores 0.07, 0.46 and 0.01 days. Famine incidence was unchanged: 50% of Steward runs, 0% for the other policies, in all three modes. This supports the mechanism — the projection prevents births spending stores assumed secure — but two seeds are too few to establish a balance improvement; it did not reduce famine in this pilot. D10 stays open pending a larger run and the designer's choice.

- **Rejected for the game, kept for the calculator: an endogenous horizon forecast.** Both
  reviews first proposed counting in the horizon's supply the hands the allocation *would*
  switch to food — a less alarmist forecast. It is withdrawn: a more optimistic horizon
  raises food security, which *is* the births gate, so by §14.26's measured chain it should
  raise famine, not lower it, while leaving the named defect untouched; and the log is
  emphatic that optimistic forecasts are the lethal failure mode (§14.6.3, §14.9.2). The
  persistence forecast is a deliberate choice with its own measuring stick, and an endogenous
  forecast is a fixed point the game's round cannot solve, though the calculator can: let
  society.md §12's drift report say whether it tracks the year better than persistence does.

---

## 4. Track C — turnover (decision D5)

The honest position on the no-ageing decision (families.md §9) is that its price is mostly
unpaid: it keeps D1 open and the sim tractable, but five built systems — succession, oral
loss, inheritance, rank trials, family sagas — assume a turnover that never arrives (1.3).
Either keep death by harm only and accept that this content stays mostly dead, or take C1.

- **C1. A rising hazard of death — weariness, not age.** Past a few game years of life, a
  grown-up's chance of dying in their sleep rises slowly with the days they have lived. No
  life stages, no visible old age, no coupling to the time-scale decision (D1 stays open).
  - *Should produce:* offices change hands (the succession dilemma fires); a method can die
    with its last keeper, so codification (totems, the Code, writing) finally pays; rank
    bands open up as the old masters die; families end, inherit and are remembered;
    marriages and alliances churn. None of that is a new rule — the rules exist and wait.
  - *Lives in:* `rules.json survival.wear` (a hazard per day past a grace of game years, per
    challenge level, the `work.by_challenge` pattern); the roll in the same once-a-day pass
    as `fade_skills()`; grief, burial and the chronicle line already exist.
  - *Measure:* G1's deaths bands must still hold (the grace leaves a young band untouched);
    oral-loss events and elite capture (§8 M2); divergence between seeds should *rise*.
  - *Cost:* it reintroduces a shadow of mortality-by-time, which families.md §9 settled
    against — hence a decision, not a default. Births are the growth lever; the
    food-security gate must not replace weariness deaths one-for-one (tuning, like §14.19 D).
- **C2. Elders as a role, not an age — the complement, not a rival.** The knowledge keepers
  exist; give the longest-lived members faces and voices at the Council, and let an office
  holder retire to elderhood, which fires office succession on a schedule instead of at a
  funeral. It recovers office succession only: oral loss, inheritance, family endings and the
  elite-wealth freeze stay dark without deaths. Worth having with C1 or without it.

---

## 5. Track D — families acting on families

The missing step between "unequal purses" and "a class structure" (1.4). Each rule makes one
named family act on another, which is also what makes feuds — and the dormant dilemmas that
need them — reachable.

- **D.1 Theft: order's demand made of real acts** (decision D6). *Rule:* someone whose family
  hungers or falls far below the mean may take what it needs from a family that has it, when
  what they would lose — the keepers' reach (order's coverage) and the bonds at stake — is
  worth less than the theft. *Should produce:* order from acts, not a Gini multiplier; a
  grievance between two *named* families (feud fuel); envy with teeth at the bottom; the
  Code, the Courts policy and harsh punishment become levers that change something
  observable; expulsion is a departure (the existing `depart`). *Lives in:* a priced choice
  like any other (`config/rules.json` theft: hunger/Gini thresholds, the caught chance from
  order's coverage, the take); the act is gossip news and a chronicle line; the judgment a
  state dilemma in the shared format (forgive, restitution, punish, expel). *Measure:* theft
  rate against Gini × hunger; deterrence as order's coverage rises; feud formation (zero
  today); the judgment dilemma's cadence at town scale — one pausing dilemma per theft must
  not stack into a pause wall (§8 M6).
- **D.2 Debt: wealth's power over people** (decision D7). *Rule:* a family that cannot pay for
  what it needs — winter food, a tool, a repair — borrows from a family whose purse can, at
  interest or in labour; a default is a grievance, and a labour debt binds the debtor's
  choice toward the lender's work until it is paid. *Should produce:* debt bondage and
  tenancy as emergent classes (with D.4); the rich directing the poor in plain sight; famine
  winters that make grain-lenders richer; a real cast for the strike and the dispute.
  *Lives in:* `families.json` or `society.json households` lending (rates, terms); the
  debtor's term in `choose_for` beside taste; the ledger shape exists (`E.Family.brought`),
  so does the feud machinery (`ties` below zero); answers open H7. *Measure:* share of
  families in debt; debt → feud conversions; births and departures by debt status.
  *Prerequisite:* B1 for the labour debt; a food loan is priced in the purse's goods-value
  units and can come first.
- **D.3 Employment as a priced choice** (answers H6 and H7). §15.4 names hired builders for
  private builds and nothing builds the general concept: a family's project (a plot, a home,
  a venture, patronage work) posts work at a wage, and the idle weigh `wage × keep(1)`
  against their best common work — one more row in `choose_for`, the same `set_to_work`
  verb. The missing half of the households model (today the only work for another family is
  the workshop fee), and it makes keep and civic legible: a player sees who works for whom.
  Prerequisite: B1.
- **D.4 Owned fields — land as real property.** *Rule:* when the Land policy says plots, a
  field carries an owning family (`E.Structure.household`, like homes): its yield is that
  family's, the walk to it is that family's, and when a family ends or splits its fields pass
  on and may be contested. Today the policy is a flat multiplier (fields ×1.15, keep ×1.1).
  The existing `land_dispute` fires only while land is **common** (`rules.json` state
  dilemmas: plough known, `policy: {"land": "common"}`, Gini 0.3) — it is the commons'
  dispute — so plots need a **trigger of their own**: a boundary claim between two named
  families over a named field. *Should produce:* land in the Gini, in inheritance and in
  disputes; a land-poor family becomes a tenant (with D.2); H3's tradeoff ("plots raise food
  at the cost of inequality") visible in who owns which field. *Measure:* land Gini against
  purse Gini over a long game; dispute frequency under plots vs common.
- **D.5 Quarrels with material causes.** No feud has ever formed (families.md step 7). Make a
  quarrel likelier over a contested *thing* — a kill's share, a fee, a debt (D.2), a theft
  (D.1), a field (D.4) — so alliance below zero becomes reachable and `family_marriage` can
  ever fire. Data on life's existing quarrels.
- **D.6 Standing as a live currency.** Standing is computed (`building_look()`, the
  chronicle) and read by **no rule**. Two hooks close the loop: office succession (the
  `vacant` state dilemma) prefers high-standing families among its candidates, and a rich
  family's feast *buys* standing (spend food → mood, standing, alliance ties: the "big man"
  pattern). The family's own headship is a third hook it would need — standing is in neither
  `head_score` nor the heirs' comparison today (skills, an office, a career:
  `families.json`) — and there it changes **who wins** a contest, never whether one is held;
  making the question fire at all is turnover (§4).
- **D.7 Renown as a query, not state** (per H4). Deeds × how far their news has spread,
  computed from gossip when asked. Use it where "the ablest" is a bare skill read today:
  succession candidates, marriage matches, the chronicle's epithets. No new saved state.
- **D.8 Office legitimacy — authority fed by outcomes.** One number per office: **support**,
  moved by what happens on its watch (a famine under a Steward erodes it; a war won raises the
  War Chief's). Support moves mood, which is what fires the unrest dilemma. It does **not**
  fire the succession dilemma — that waits on a vacancy (`succession: {"vacant": "any"}`),
  which only C1 or C2 creates. The missing piece between "order" and "politics": institutions
  hold because they work, and stop holding when they don't.
- **D.9 Bride price and dowry as culture data.** A wedding moves wealth between the two houses,
  direction and size per culture pack (a `families.json marriage` key with a pack override).
  Marriages gain economic weight; poor families cannot afford matches — inequality you can
  watch at a wedding. The base game's default is none (a token gift at most), so the balance
  baseline does not move; only packs transfer real wealth.

---

## 6. Track E — the land and the year

- **E.1 Soil tires; fallow emerges.** *Rule:* a field's yield falls a little each season it is
  worked and comes back while it rests. Fallow is not a rule: the tired field's rate falls,
  its price falls with it, hands move to fresh land by the one rule, and the field rests by
  itself. *Why:* wild patches deplete and recover, but fields never tire (only flood silt and
  ash make them richer; verified: no soil fatigue anywhere in the code), so the map has no
  agrarian rhythm and the plough and irrigation are pure multipliers rather than answers to a
  constraint that binds. *Should produce:* rotation and rest without a rule for them; the
  worked land spreads and the walk's share rises (the village binds on the walk, society.md
  §7); "land in reach again" visible as tired fields at the ring's edge. *Lives in:* one
  fatigue number per field on `E.Structure` (saved, lowercase); `society.json` fatigue and
  rest rates; the yield read multiplies them. *Measure:* share of fields resting through a
  year; yield by field age; whether the plough's finding time moves (necessity, §14.33); the
  walk's share (§8 M2). Tuned small, so the village's ceiling is not silently changed.
- **E.2 The crop cycle and the harvest as a beat** (society.md open #5). Decide it **after
  reading the calculator's per-season table** (`society_calc.gd --seasons`), as the recorded
  recommendation says. If the rhythm reads without it, the cycle (sow in spring, tend in
  summer, harvest in autumn, the labour credited at the harvest) is still worth having for
  its two extras: the harvest labour peak (the historical reason all hands went to the
  fields) and the natural hook for the post-harvest festival. **Design it with E.1**, or the
  two fight over the same fields: under a cycle fatigue accrues at the harvest and a fallow
  year is a season left unsown; without one it accrues per season worked. Whichever lands
  first, the other must read its clock.
- **E.3 Good years and bad years** (decision D9). *Rule:* one roll a year — a multiplier on
  yields and weather chances, correlated from year to year (AR(1)) — read in autumn's signs
  exactly as the winter kinds already are. *Should produce:* stores sized for the bad year,
  not the average (a reason to build beyond `reserve_days`); a natural generator for G1's
  "deaths cluster in badly-played runs"; "the hard years" in the chronicle and the Heritage
  panel. *Measure:* G1's bands under year variance; stores built against the year
  distribution.
- **E.4 Water disputes.** Once irrigation is known and fields stand on a river: the
  upstream/downstream dilemma. Pure data — a condition on irrigation and river fields, one
  dilemma in the shared format. The canonical origin of early law, and one of the cheapest
  history-shaped conflicts available.

---

## 7. Track F — the world beyond the wall

- **F.1 One land, two peoples: the clans' harvests leave the shared wild.** *Rule:* a clan's
  day takes its food from the real nodes and herds within its reach, so two growing societies
  deplete one wild. Today a clan *reads* the wild near its fire (`rivals.gd` counts nodes for
  `food_ref`) but takes nothing. *Should produce:* raids get their deep historical cause
  (hunger from a shared, stripped land, not only the `greed` scalar); trespass is a dispute
  about a real shrinking resource; the wild visibly thins as a region fills — the most
  watchable form of "growth presses on the land". *Lives in:* the clan's day books an
  aggregate take once a day against the nodes and herds in its reach (deterministic, in its
  fixed order); herds coarsely (a region's count), bushes by amount. *Measure:* wild density
  near each village over a long game; raid chance against regional depletion. A clan's reach
  overlaps our forage, so this moves the band game: G1's bands re-checked, baseline rewritten.
- **F.2 Clan wars on the map** (decision D8). battle.md's `hostile()` is ready for clan
  against clan ("the rule is ready for it"), and since phase 3 the clans are aggregate
  societies that already price raids. Let them price war on *each other* the same way
  (sharpest over F.1's shared land): bands march across the map, battles a player can watch,
  trade with both sides or join one, absorbing a beaten clan as a visible narrative. The
  biggest "the world is alive beyond our wall" win. Its priced raid is the same plumbing F.3's
  raid option needs.
- **F.3 Famine needs its dilemmas.** `config/dilemmas.json` has the autumn council but no
  famine-time choices — famine is an alert plus standing policies, in a game where winter is
  the designed boss fight. When C_now falls below its floor, the tribe faces its historical
  answers as state dilemmas in the shared format: **buy from a clan that will sell**, **send
  the strong to forage far** (weigh prices the risk), **tighten the reserve** (births halt),
  and **raid** — which has no core verb (our raids are war contracts, storyteller layer), so
  it needs a priced raid of our own mirroring `rivals.raid_plan()`, or it stays with the
  layer. Fold in vision_plan §7's open item: make the `rest_below` starvation exception a
  price (food at a critical gap outweighs rest), not a flag.
- **F.4 The temple as an estate.** Today a temple is a multiplier on shamans, and spirit is a
  flow with no economic body. Make it also a **holder**: a `venture` that `serves: spirit`,
  storing food like a granary, with a share of the offerings at rites and festivals flowing
  to the keeper's family's purse (the workshop-fee machinery; the marketplace's turnover
  counts it). Out of that one rule falls historically the first durable elite: temple wealth,
  the shrine as a rival centre of redistribution, the poor family that rises through the rites
  rather than the trades, the schism's prophet against a rich sacred house, and a new state
  dilemma — the temple's stores against the commons' in a famine. No new verb.
- **F.5 Our far settlements as aggregate societies, and their trade and tribute.** The plan's
  named road past a thousand people (vision_plan phase 3: "a far settlement of ours
  aggregated"), and the last link of "war made the state": far settlements paying tribute to
  the centre. Three constraints. It is *a* road, not the only one: the release tick is
  28.5 ms at 1,000 people (turn_model.md §1d), near the target, with serial savings named.
  **The capital stays agent-level**, so the City victory's 1,000 stays watchable. And our
  settlements share one common stock and one public purse (one `sim.stock`, one
  `soc.public_purse` — the code, not any doc, says so), so the clans' price-difference trade
  cannot simply run between them: they need **settlement-level stores
  and purses first**, or the trade is ledger fiction. That is the change to size this item
  by. With it, the market grows where the trade is (the largest settlement), not fixed to the
  home village.
- **F.6 River transport — a deliberate absence, for later.** Nobody travels *on* water; rivers
  are obstacles, not roads. A raft or canoe invention would make rivers the arteries they
  were, revalue every map and give trade routes a shape. Costly (movement along polylines,
  landing rules): park it as a later phase, but record the absence in the docs.
- **F.7 Captives — considered, not designed.** Raids steal food, not people; a raid that takes
  a thrall who works for the captor's family, ransomed, escaped or freed, is historically
  central, and the machinery exists (origins `"clan:<id>"`, families of one). It is dark
  content: if ever taken up, switchable, with the player choosing what becomes of captives.
  List it in the docs so the absence is a decision.

---

## 8. Measurement — the goal's own test (VISION.md §4)

- **M1. Test the institutions claim at the size where it lives.** `--emergence` now adds a
  seed-matched six-day village fixture: 160 people on The Ford, a Steward as at the village
  level, and the order rule's institution conditions disabled as in `society_calc.gd
  --no-institutions`. Beds and food storage scale to the cohort so the measured order share
  survives the fixture setup. The two-seed pilot (47–48) measured order work at 0% below 50
  people and 5–6% past 150 (12 daily observations in each range); the fact now holds in the
  pilot. The CI emergence command already invokes this path. This is a check of the game's
  allocation at that scale, not a balance calibration; more seeds are needed for the latter.
- **M2. Measure the loops society.md §11 promises.** Cheap detectors over the daily samples:
  **overshoot** (a population peak then a ≥15% fall with no disaster), **the poverty trap**
  (food and health coverage falling together across a season), **knowledge fragility**
  (oral-loss events, meaningful once C1 supplies deaths), **elite capture** (the share of
  offices held by one family over time — a new structure measure for the divergence report),
  and **the walk's share of work time, by level** (1.8: without it, E.1's promise and the
  roads', granaries' and oxen's are unverifiable). The emergence report now measures the
  15% population fall from a running peak when no later flood or declared disaster is recorded,
  and counts seasons where food and health coverage both decline between the first and last
  daily samples. It also prints walking share by the home settlement's society level. The
  divergence structure now includes the mean largest-household share of occupied offices in
  the second half of each game. These are descriptive measures; oral-loss remains open pending
  D5 and its follow-up design.
- **M3. Raids: measure the pressure, not the outcome.** Count the bands `raid_plan()`
  considered — size and value weighed, the deterred included — against our wealth: attempts
  should rise with wealth while realized raids fall with defence. A sharper, correct stylized
  fact in place of the −0.30 that reads deterrence as failure. The emergence report now counts
  every candidate band and its net value, including plans whose best band is deterred; it also
  reports profitable plans, launches and clan-days with theft or torching, with daily
  within-game correlations against wealth and safety coverage. An eight-day warlike smoke run
  (seed 1) counted one profitable plan across four candidate bands and one launch, with no
  theft or torching; that is too sparse to judge the correlations.
- **M4. The food-share fact needs longer games.** The emergence report now judges the food-share
  correlation only in games whose home settlement advances to a higher society level; games
  that stay at their starting level are n/a. Use 60–90-day runs for enough observations and to
  check whether the conditional fact holds beyond a short pilot.
- **M5. The done test as the headline.** "A city reached in play, storyteller off, by policies
  and dilemmas alone" — a 400-day seeded run. `metrics.gd` now records the first day the home
  settlement reaches Town and City. The first full pilot (The Ford, seed 1, `households`,
  storyteller off) reached Town on day 212 but not City; it ended with 255 living people and
  60 departures. Two further 400-day runs (storyteller off, The Ford) also reached Town but
  not City: `households` seed 2 reached it on day 160 and ended with 349 living people after 60
  departures; `commons` seed 1 reached it on day 166 and ended with 255 people. Both had famine.
  A fourth run, `hoarder` seed 2, reached Town on day 186 and ended with 270 people after 60
  departures and 15 deaths; it had famine, 320 births, and 12 empty-store hours. Its policy
  sealed 88 `seek` contracts (11 interrupted); with storyteller off, `seek` remains allowed
  because only research and war contracts belong to the storyteller. A fifth run, `steward`
  seed 2, reached Town on day 130 and ended with 532 living people, 16 deaths and no departures;
  it had famine, 144 empty-store hours, and 13 settle contracts (12 interrupted). It did not
  reach City. The 532 figure includes all settlements, while City is gated on the home settlement
  reaching 500 people, 480 beds, a temple or grand altar, a stone wall, a trading post and 3,000
  food storage. The metrics report does not show which home-settlement gates remain unmet; add
  that breakdown before the next expensive run. None of the five tested runs reached City, and
  this sample is still too small to establish the full policy/seed range. The growth frame: at ~1
  person a day a city is 300+ days out — fine
  for a campaign *if* the middle game is rich (tracks A, D, F are what make it rich); births are
  the lever, D1 the frame.
- **M6. Measure the middle game's fun, not only the band's.** `--emergence` now reports
  dilemma IDs and dilemma/pause cadence from its 160-person village fixture, naturalness bands
  from a 320-person cohort (reported only when daily samples stay at 300+), and the normal
  runs' time-to-town and City rates. The one-day smoke run (seed 47) measured 0.29 dilemmas/h
  and 1.38 pauses/h at 160; at 320 it measured walk 0.55, empty-handed walk 0.28, switches
  0.02, stuck 0.00, night-up 0.04 and leftover kills 0.00. Those one-day values exercise the
  report path; longer town runs are needed to assess cadence and naturalness.

---

## 9. Decisions for the designer

Each row touches something already settled or open; none should proceed as a default.

| # | Decision | Touches | Proposed |
|---|----------|---------|----------|
| D5 | **Turnover:** a rising hazard of death ("weariness") past a few game years of life (C1) — or keep death by harm only and accept the dormant content | families.md §9 ("Ageing, natural death: none") | Weariness, tuned to ~1 death every few days in a safe town, per challenge level; young bands untouched. Elderhood (C2) either way |
| D6 | **Theft and its judgment** (D.1): a core priced choice with a state dilemma for the answer, or storyteller-only drama | order (§9.1), the Code and Courts policies | Core: the act a priced choice, the judgment a state dilemma |
| D7 | **Lending between families** (D.2), interest or labour, and what a default does | H7 (private work's keep), §15.4 | Core; food loans in winter first, labour debt after B1 |
| D8 | **Clan-vs-clan war on the map** (F.2) | Phase 3's scope; battle.md's `hostile()` | Core, priced like the clans' raids |
| D9 | **Good and bad years** (E.3): serial correlation between years | the seasons (simulation.md §15.1), G1's bands | One roll a year, correlated, read in autumn's signs |
| D10 | **The art-price experiment** (B2): the births' food-security gate read against the stores net of the births' own mouths — or leave the defect open and tune around it | society.md §14.22/§14.26; `secure_from`/`secure_to` (§14.19) | Run the births-gate experiment first; counting the carvers is the control (risk is already priced, already measured not the reason) |

---

## 10. Order of work

The two reviews disagreed on what comes first: one put the readable game first (cheap, no
model change), the other the broken prices (the pillar's own rule). They don't compete for
the same hands, and the readable game is also the instrument that makes every later change
checkable by eye, so both start at once:

1. **First tranche — make the society legible and instrument it (A1–A4, A6).** Sequence
   the work by its data dependencies:
   - Add A6's per-run dilemma-ID counts from `sim.event_fired` and report pooled counts by
     policy under `--emergence`; preserve the existing total/cadence semantics, checking
     their relationship before changing the counter.
   - Add A1's saved `E.Unit.work_reason`, recording the chosen job and its scoring inputs,
     runner-up and margin only after assignment succeeds. Keep scoring and random draw order
     untouched; explain when a soft draw selects a non-top-scoring job. Show the result on the
     person sheet.
   - Build A2's Society panel from `sim.soc.summary()`. Before drawing sparklines, add a
     bounded history source for coverage and prices and expose the measured walk share; the
     current summary only has current values. Use the existing Families/Settlements modal
     patterns and pause restoration.
   - Add A3's binding constraint to the regular HUD refresh. For multiple settlements, show
     the constraint for the settlement the player is viewing/has selected; define a fallback
     for when none is selected.
   - Add A4's family timeline from `E.Family.history`, then link to it from `_family_line()`.
     Add chronicle entries only after defining how a log line is associated with a family;
     current family records have IDs but no chronicle association.

   Verify A1's save/load display, A2's bounded history and walk measure, A3's settlement
   selection, and A4's links with focused checks. Presentation should leave replay fingerprints
   unchanged except for A1's saved field; A6 adds reporting only.
2. **Run the art-price experiment (D10, B2)** with the three `tools/metrics.gd --art-price`
   modes: `baseline`, `birth_projection` and `art_hands_control`. Use the same policies and
   seeds for each mode; report births, end children, ending and minimum stores, and famine.
   `birth_projection` estimates births once from the baseline food-security gate, the current
   grown count and mood, the seasonal birth rate, and bed crowding as projected births use
   room. Each projected birth spends its configured food cost on its birth day; its food demand
   is counted from then on (half a day on the birth day, a full day on later horizon days).
   The forecast is deliberately non-iterative: projected births do not feed back into the
   security value used to estimate later births. `art_hands_control` alone adds current art
   hands' expected output to comfort coverage. These are measurement modes, not default game
   rules; D10's later decision whether to keep either change remains open.
3. **Decide D5**, then C1 (one parameter and a chronicle line) and C2. This decides whether
   succession, oral loss, inheritance, rank trials and the sagas ever fire at all.
4. **The flows fix (B1)** — the prerequisite of every class-forming rule.
5. **M1 and the walk's share (M2)** — cheap, and they protect the model's central claim in CI.
6. **Owned fields (D.4), theft (D.1), soil fatigue (E.1)** — small, data-first rules with big
   emergent payoffs; D.5's material quarrels with them. E.2 decided from the calculator's
   table, designed with E.1.
7. Then by the plan's phases: **F.1 + F.2 + F.3** (phase 3, every actor on one rule);
   **D.2, D.3, D.6–D.9, F.4** (the households model grown up, phases 1/4); **F.5** with its
   settlement-level stores (the city's economy); **E.3, E.4, A5, A7, A8** as they fit;
   **M2–M6** with phase 5. F.6 and F.7 stay recorded absences.

Each step measured as the plan's steps always are: the tests, G1's bands, `replay.gd` where
the game should not change, the baseline rewritten where it should.

---

## 11. The docs themselves

- **simulation.md §8.1** marks "tires soil until the patch is rested" **built**, but no soil
  fatigue exists in the code — only the herds' half ("thins game") is real. Mark the soil
  half designed until E.1 lands.
- **Level sizes disagree:** society.md §6's share table uses the calculator's sizes (camp
  ~50), simulation.md §13.1 the game's reach (camp 35). Both should quote
  `config/society.json levels` as the one source and say which reading each is.
- **families.md** §6 step 1 says "history is kept but nothing writes to it yet" — stale (steps
  2–7 write it). What is undecided is showing it (A4).
- **simulation.md §9 and society.md §4–§8** duplicate the needs/coverage/price material at
  length. Give simulation.md the behavioural summary and cut the derivations to pointers; the
  keep-in-step burden grows as both files do.
- **vision_plan.md:** the art-price and flows fixes are buried in §7 "open work" but are
  phase-defining — give them a step in phase 1/2; make **"a city reached in play, storyteller
  off, by policies alone"** (M5) the stated north test.
- **turn_model.md** steps 2 and 4 still read as the plan although §1f's pilot put those two
  on hold (step 3, abort conditions as data, is not held by its evidence) — mark the held
  ones "on hold pending a kernel that pays" in the step list itself.
- **battle.md:** promote the open findings (a commander does not yet pay in a fight between
  crowds; mirror line-vs-line leans by the order of sides) to lab rows, so they are tracked,
  not remembered.
- **State the deliberate absences** in the docs' open sections, so each is a decision rather
  than an oversight: people are ungendered and no rule reads sex (marriage is between any two
  people; no gendered division of labour); no boom-and-bust at town scale yet (the sim levels
  off); no pastoralism; no travel on water (F.6); no captives (F.7).
- **Camp talk is a small-world assumption** worth a note: "each person talks every second with
  someone else in camp, picked at random" (simulation.md §14.9) makes news and methods
  homogeneous at any size. If knowledge pockets across families should ever matter, weight
  camp talk by hearth proximity; measurable as gossip's time-to-common-talk rising with size.
- **The marketplace's drawn shoppers** are the one thing on screen that isn't real people
  (simulation.md §12.7 — an accepted tradeoff). Consider making the buyer of record real (a
  family sends for a good it needs); the purchase is already booked.
- **Ranks:** layered correctly (deeds and bands core, only the dusk rite storyteller), but the
  measured flatness stands. One calculator check: what the climb looks like if the typical
  food hand tops at level 4–5 rather than the assumed ~6.
