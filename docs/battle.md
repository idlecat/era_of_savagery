# Battle: dynamic, watchable, tunable

Status: phases 1-6 built (`scripts/battle.gd`, `config/battle.json`, `tools/battle_lab.gd`); §12-§17 record
what the build changed from this design and what the lab measured. §11 records what each review
changed. Builds on `warfare.gd` (the operation before contact:
muster, scout, feint, strike), `hunt.gd` (band tactics against beasts), `threat.gd` (who is
worth what), `arms.gd` (weapons) and `crisis.gd` (the Chieftain's orders). This doc is about
what happens **after contact**: the fight itself.

## 1. How fights looked before the battle system

Read from the code (`sim.update_predator`, the `attack` job in `sim.update_unit`, `damage_pred`):

- **A blob of duels.** Every raider takes the nearest of ours within 280, walks to 20 units and
  strikes every 1.25 s. Each of ours with an `attack` job walks to their target and strikes on
  their weapon's cooldown. Nobody knows there is a battle: no sides, no front, no shape. On
  screen it is a knot of figures with red `-7` popups.
- **Attrition decides everything.** A raider leaves below 20% health, one of ours below 22%
  (`rules.json defense.flee_below`). A band leaves together only at `break_at` losses
  (warfare.json). Nothing turns a fight but subtraction, so the outcome is known from the
  first seconds: the bigger `threat.power()` wins, slowly.
- **Nobody in it is anybody.** A chief, a champion and a boy with a club fight alike, and
  their deaths count alike. There are no moments, only a body count.
- **There is no tide.** A fight never turns. Nobody breaks and rallies, no flank collapses, no
  fresh hands arrive at the right moment, and no last stand holds.
- **The plan ends at contact.** The doctrine (rush, raid, war) shapes the approach well, but
  after the first blow every era fights the same brawl.
- **Hunt is ahead of war.** Against a tiger the people already muster, charge together, ring
  it and let the hurt fall back (`hunt.gd`). Against men they don't.

## 2. What we want (the bar)

A player who watches a raid from start to end should be able to say afterwards:

1. **Where the fight was and what shape it had.** "They came at the granary, our line met them
   at the stream, and their left gave way first."
2. **When it turned and why.** "We were losing until Ash killed their war leader, then they
   broke."
3. **Who mattered.** A name to remember: the one who held, the one who ran, the one who
   dragged a friend out.
4. **That their choices counted.** The wall, the War Chief, the weapons, the reserve, an order
   given in the crisis: each visibly changed the fight.

And the same fight should not happen twice: equal forces should give a close fight that can go
either way, a much stronger side should still win, and the era should change how it looks.

**The causal chain.** Drama must come out of the simulation, not be laid on top of it. Every
mechanic below hangs on one chain, and each link causes the next:

> **position → formation → cohesion → effectiveness → casualties → morale → decisions → outcome**

A flank gives way because its group was short of frontage, lost cohesion, was outnumbered
locally and tired, and the reserve came late. It does not give way because a number crossed a
line for no visible reason. A reserve turns a fight because it fills a gap and restores a group's
cohesion; its morale bonus only follows from that. Where a mechanic below cannot say which link
it belongs to, it does not belong.

**Every state and every number is defined.** Every state has an entry condition, an exit
condition and a consequence. Every accumulated value has an update rule and a reset rule, and is
recomputed from counters where it can be rather than decremented tick by tick. Every decision
reads only state the simulation can observe. §3.9 is where these are written down, and a rule
that is not there is not built.

**One rule for every fighter** (CLAUDE.md, `fundamental-rules`): our people, clan warriors and
wolf packs follow the same rules, with numbers from data and a small set of verbs in code.

**The scale we design for.** A raid here is 3 to 15 warriors against the handful our War Chief
sends (warfare.json `defence.fighters`: 8), with clubs, spears, axes, slings and bows, on foot.
There are no horses and no armies of hundreds. Every structure below collapses to almost
nothing for a small fight (a side of up to `group_max` fighters is one group), so a 4-against-3
skirmish costs no more and reads no differently than today, and the structure only shows when
the fight is big enough to have parts.

## 3. The model: battle → side → group → fighter

```
Battle   {id, at (moving centre), at0 (fixed start centre), t0, sides: [Side], log: [moment],
          lead_changes, intensity, ground (§3.7)}
Side     {coalition (a clan's band or a coalition of them; "ours"), commander_id, doctrine,
          groups: [ids], reserve: [group ids], breaks (B), fallen (F), n0, anchor}
          (resolve is computed from B, F and n0: §3.9; it is not stored)
Group    {id, side, members: [ids], leader_id, formation, front: {at, n}, cohesion, morale,
          tactic, state (formed | withdrawing | broken | gone), rallies, losses: [{t, cause, amount}],
          broke_why, parent (for a rear guard)}
fighter  kept in the battle (not on the entity): {group, state: in | back | routed | out,
          stamina, slot, stagger_guard}
```

- **Battle**: when fighters of two hostile sides come within `engage_r` of each other, a
  battle forms (`battle.gd`, `sim.battle`: plain dicts in a list, like `war.bands`, so they
  are saved). It ends when only one side, or only allies, has fighters within `leave_r`.
- **Side**: everyone fighting for one coalition. `sides` is a **list**, not a fixed pair:
  most battles have two, and a third (a clan arriving to fight both, a wolf pack drawn to the
  noise) is just one more entry. Each side has its commander (§3.6) and doctrine.
- **Group**: the unit of formation, cohesion and local morale, at most `group_max` (8). A band
  of 6 is **one group**, the old "side" exactly. A War Chief's 8 and a reserve of 3 are two
  groups. A 15-man coalition raid is two or three groups, each a left, centre or right.
  **Groups are persistent**: a fighter belongs to one group until one of the membership events
  of §3.9 moves them, and **where fighters stand never moves them between groups**. Two fighters
  crossing paths stay in their own groups, and each walks back to their own slot. A group's
  morale, cohesion, leader, rallies and formation belong to the group and are never recomputed
  from who happens to stand near whom. Each group has a leader: the side's commander for the group
  they are in, otherwise its member with the best **command score** (§3.6; ties by combat score,
  then by id). The combat score (`threat.score`) is for picking targets and the front rank, never
  for leading.
- **Fighter**: one of four states, kept in the battle (transitions in §3.9):
  - `in`: in their group, at their slot.
  - `back`: stepped out of reach a while, hurt (`fall_back_below`) or wavering (nerve, §3.2).
    They are still in the group, count as neither fallen nor routed, and **nothing triggers on
    `back`**. They are **not safe**: any enemy may strike or shoot them, and they recover only
    when no enemy is near (§3.9).
  - `routed`: running, and only ever because **their group broke**. No one fighter routs alone.
  - `out`: no longer in this battle (fallen, gone home, or the battle ended for them).

  Outside a battle the old personal rules still hold (`defense.flee_below`, a raider's 20%
  retreat). Inside one, `back` replaces them, so the two never fire for the same person.

**Who fights whom.** A side is keyed by its coalition: `ours`, a clan's band (clans marching
together in one band, a coalition, are **one** side), `beasts:<pack id>` for a wolf pack or a
tiger. One question, `battle.hostile(a, b)`, says whether two coalitions fight:

- ours vs a clan: hostile while the clan is raiding us or we it (a band, guards, a war contract),
  and not otherwise. A clan's hunter, trader or envoy is not a fighter and never joins.
- clan vs clan: hostile only if `rivals` has them at war with each other. Today none are, so a
  clan never fights another clan's band; the rule is ready for it.
- beasts vs anyone: hostile. A wolf pack drawn to a raid attacks whoever is nearest, raiders too.

A fighter **joins** a battle when they come within `engage_r` of a fighter in it whose coalition
is hostile to theirs. They join their own coalition's side, which is created if it is new. A
fighter strikes only members of sides hostile to theirs. A side with no hostile side in the
battle (a neutral that wandered in) is not a side: it is never created. With three sides, each
side's foes are the sides hostile to it, the tide bar shows all of them, and the battle ends when
there is **no pair of fighters, from any two sides that are hostile to each other, within
`leave_r` of one another**. Every pair of sides in the battle is checked, not only the pairs
that came together. Once nobody in the battle has landed a blow for `stall_secs`, the pair must
be within `engage_r` instead (nobody picks a foe beyond it): sides left standing apart out of
reach have stopped fighting.

`hostile(a, b)` is a function of the unordered pair: `hostile(a, b) == hostile(b, a)` always
(`test_battle_hostile` checks it over every kind of side). So no rule ever has to ask both ways,
and a merge can bring two sides into one battle that never fight each other: ours against
clan 1 merged with ours against clan 2 gives one battle of three sides. Clans 1 and 2 stand in
it side by side and never strike each other, while each fights us.

**Merging.** Two battles merge only when they **share a side** (the same coalition in both,
which is nearly always `ours`) **and their fights touch**: a fighter of one battle is within
`merge_r` (120) of a fighter of the other battle who is hostile to them. Being near each other is
not enough. Our gatherers fighting wolves by the forest and our line fighting raiders at the
granary are two battles, however close the forest is, until a wolf or a raider actually comes at
someone from the other fight. Sides are then joined by coalition,
and a side found only in one battle comes along as it is. Two battles with no side in common
(two clans fighting each other next to a fight of ours with wolves) stay apart even when they
overlap, and a fighter belongs to the first battle that took them. When sides join, **their
groups are kept as they are**, each with its own leader, cohesion and morale, so two allied
bands never lose their command. The side's commander is the better of
the two by command (§3.6), and the other becomes a group leader. `n0` and `fallen` are summed,
`t0`/`at0` are the older battle's, and the logs are joined in time order. Since morale lives in
groups (§3.2), nothing is averaged: a group at 0.9 and a group at 0.2 stay what they are.

**Splitting** (phase 3). A battle whose groups have formed two clusters, with no hostile pair
of fighters across the clusters within `merge_r`, for `split_secs` (10), splits in two. Each part
keeps its own groups unchanged. The part with the older battle's commander keeps the id, and the
other takes the next id. A side in both parts takes its counters (B, F, n0) into both, because
resolve is **battle-local** (§3.2): each part starts from the history so far, then each goes
on by what happens in its own fight, and neither reads the other again. Both parts keep the battle's `t0`
(they are one fight that began then). Each takes as its `at0` the centre of its own groups at the
moment of the split, so pursuit is measured from where **that** fight stands. Each keeps the log
up to the split and writes its own after it.

**Counting.** `n0` is everyone who has **ever** fought for the side, late joiners included,
so `fallen / n0` stays a share of those who fought.

**A narrow interface.** Only `battle.gd` changes battle state, inside `battle.update()` (§3.9).
The rest of the game reaches it in two ways only:
- **Inputs**, which are queued and applied in step 3 of the tick like any other event: blows and
  falls (recorded by the sim's fight code), joins, a commander's orders, and the named operations
  from outside (the player's orders, a game master's `battle_order`, `battle_morale`,
  `challenge`), which are typed, clamped and whitelisted at the boundary like every story action.
  An outside morale change is an event with cause `gm` and goes through the same cap.
- **Outputs**, which are read-only: `summary()`, the signals and the log. The HUD, the world view,
  the music, the chronicle and the LLM storyteller consume these and nothing else. None of them
  holds a reference into battle state, so none can change it. The story describes what happened;
  it never decides it.

**Cost.** Fronts and slots are updated every `group_secs` (0.5); commanders decide every
`think_secs` (§3.6); blows are resolved per tick as now. Only fighters in a battle pay, and they
find each other through `units_near` and the group lists. Outside a battle, the old rules run
unchanged.

### 3.1 Cohesion: the group as a fighting thing

**Cohesion** (0..1, per group) is how well a group holds its shape and covers its own: the
neighbour's shield, the man behind stepping up, a front with no gaps. It is **not a second
health bar**: it is worked out from what the group's position and state are, and eased toward
that (`cohesion_ease`) so it moves visibly rather than jumping.

Its **target** is 1 minus the sum of what is wrong now (the pressures `P_i`, numbers in
`battle.json cohesion`), bounded by the formation's ceiling. Cohesion moves toward it at a
fixed rate a second, never past it:

```
target   = clamp(1 − Σ P_i, 0, cohesion_max × ground_mult)   # ground_mult: woods (§3.7), else 1
rate     = cohesion.ease × (cohesion.led_ease if a leader is within cohesion.led_r else 1)
cohesion = move_toward(cohesion, target, rate × dt)
```

It is therefore always in [0, `cohesion_max`], it is continuous, and it is independent of the
tick rate. Each `P_i` is itself clamped to [0, 1].

**Which terms exist in which phase.** A term that needs something not built yet is **not in the
code and not in `battle.json`** until its phase. It is not left in at a zero weight, so phase 1
cannot reach into slots or stamina by accident:

| Term | Needs | From phase |
|---|---|---|
| `moving`, `turning` | the group's centre and front (phase 1) | 1 |
| `sides` | blow directions (phase 1) | 1 |
| `penetrated` | the group's front point and facing (phase 1) | 1 |
| `thinned` | membership and `in`/`back` (phase 1) | 1 |
| `gap` | slots (phase 2) | 2 |
| `tired` | stamina (phase 2) | 2 |
| `ground_mult` (woods) | the ground (phase 3) | 3 |

The same holds for the blow's factors (§3.4): `press_f`, `flank_f` and `pierce` arrive in
phase 2, `charge_f` in phase 4. Before then they are not 1 by convention; they are absent.

The pressures:

| What breaks a group up | Default | How it is measured |
|---|---|---|
| gaps in the front | `gap` × the share of front slots empty | slots with nobody `in` within `file_w` |
| moving fast | `moving` × speed share | the group's centre speed over its slowest member's walk |
| turning | `turning` × the front's turn in the last second / 90° | the eased facing `n` |
| pressed from more than one side | `sides` × (directions − 1) | blows from directions more than 90° apart in `press_secs` |
| enemies inside the front | `penetrated` × enemies behind the front line | enemies with `(e.pos − front.at).normalized() · n < 0` within the group |
| tired | `tired` × the share below `slow_below` stamina | |
| fighters `back` or lost since formed | `thinned` × (1 − in / formed size) | |

And what puts it back, all through the target or the ease rate:

- standing still (no `moving` or `turning` term) for `settle_secs`;
- a leader (the group's, or the commander) within `cohesion.led_r`: the ease ×`cohesion.led_ease`.
  This is **a different thing from the morale aura** (§3.2), with its own keys. A leader keeps
  the ranks dressed (cohesion) and keeps hearts up (morale), and either can be tuned alone. When
  both the commander and the group leader are near, the group takes the **larger** of the two,
  never both, for cohesion and for morale alike;
- **reinforcements filling the gaps**: a joiner takes an empty slot, which removes the `gap`
  term at once. This is how a reserve restores a line.

The formation (§3.3) sets `cohesion_max`: a loose swarm can never be as solid as a line.

What cohesion **does** (each through one factor; this is the "effectiveness" link):

- **Defence**: each member's DEF + `cohesion × formation.def`.
- **Flank resistance**: a flanking blow's bonus is `flank × (1 − cohesion × formation.flank_resist)`.
  A tight ring shrugs off encirclement, and a ragged line folds.
- **Holding ground**: a group whose cohesion is below `hold_min` cannot hold its tactic
  (`hold`, `brace`). It gives ground: its slots slide back `give_ground` a second.
- **Charging**: only a group at `charge_min` cohesion or above can charge as one (§3.4). Below
  it, those who charge do so alone, without the stagger.
- **Morale**: a group's morale losses are ×`(1 + loose_morale × (1 − cohesion))`. A ragged group
  panics faster, which is the link to the next section.

### 3.2 Morale: three levels

| Level | Where | What it decides |
|---|---|---|
| **nerve** | each fighter (derived, not stored) | whether this one stands or steps `back` |
| **group morale** | each group (0..1) | whether this group holds, or breaks and routs |
| **side resolve** | each side (0..1) | whether the side fights on, withdraws in order, or gives up |

**Group morale** moves on what happens **to and near the group**:

| Event | Default | Note |
|---|---|---|
| a member falls | −0.06 | |
| its group leader falls | −0.15 (a shock) | when that leader is the side's commander, the group takes −0.30 (`commander_fall`) **instead of**, not on top of, the −0.15; every other group of the side takes −0.10. One death is one shock to a group |
| a champion of the enemy kills a member | −0.08 extra | |
| a flanking blow on a member | −0.02 | (already reduced by cohesion, §3.1) |
| locally outnumbered 2:1 (enemies vs members within `local_r`) for `outnumber_secs` | −0.01 a second | |
| **a neighbouring group** (same side, within `neighbour_r`) **breaks** | −0.10, and its flank is now open (the `sides` term in cohesion) | the cascade travels along the line, through **exposure**, not by decree |
| reinforcement takes empty slots | +0.05 a slot filled, at most +0.2 | follows from the restored cohesion, it is not a gift |
| a leader alive within `aura_r` (group leader or commander: the larger, never both) | +0.01 a second, up to `aura_cap` | |
| defending the hearth / behind a wall | losses ×`hearth_morale` (0.7) / ×`wall_morale` (0.6) | morale only; walls already give DEF |
| culture `martial`, the war dance, a totem or banner | start +0.1 | `inv.add("morale")` |
| night, for whichever side did not plan it | start −0.1 | |

A group's morale falls at most `max_drop_s` (0.15) a second, and the excess is paid out over the
next seconds. Only the **shocks** (a leader falling, a lost duel) bypass the cap.

**Nerve** per fighter: the group's morale, plus temperament (`belligerent` +0.1, `timid` −0.1),
minus `hurt_nerve` × the share of health lost. Below `waver_below` (0.3) they go `back` a few
steps: a group fraying before it breaks.

**A group breaks** below `break_at` (0.25). Its members rout: run to the anchor (§3.5), and
whoever is pursuing them gets the **free blow** (×`free_blow` on a turned back). The other groups
of the side do **not** break with it. They lose morale (the neighbour row above) and their flank
opens, and whether they then give way depends on their own cohesion, numbers and leader. So a
left flank can collapse while the centre holds and wheels to cover it, or it can drag the centre
down, according to what the centre is made of.

**Side resolve** is the will of a side's force **in this battle** to stay in the fight at all:
it is battle-local. A coalition fighting in two battles at once (after a split, or two raids)
has a resolve in each, from each battle's own counters, and one fight's losses do not weaken the
other. It is **never decremented**;
it is computed from the side's counters whenever it is asked:

```
resolve = clamp(resolve.start − resolve.per_break × B − resolve.loss × F / n0, 0, 1)
B  = breaks so far, every one counted: a group that rallies and breaks again adds another
     (the commander's own group's break counts 1 + resolve.commander_extra)
F  = the side's fallen so far;  n0 = everyone who has ever fought for it (§3)
```

Because it is a function of counts and not of time, it cannot depend on how often it is
computed, and it can be read back from a save exactly. Rallying costs nothing by itself; what
costs is breaking again, which is how endless rallies end. When resolve falls below `give_up` (0.2), the side's
commander orders a general withdrawal (§3.5: `leave`) of everyone still formed. **Without a
commander** there is nobody to order it, and nothing new takes its place: each group keeps
following the ordinary rules: it breaks below `break_at`, rallies by §3.5, and is `gone` after
`rally_max` rallies. The side simply has no coordinated withdrawal and no reserve committed, so a
leaderless force bleeds out group by group instead of leaving in order. Resolve is still
computed (it is shown and read by `summary()`), but no rule acts on it until a commander is
back. Resolve is where "they broke twice at the wall and
went home" comes from, and it is why a battle cannot go on through endless rallies.

The tide bar (§4) shows each side's **standing morale**: the mean of its formed groups' morale,
weighted by members `in`. It is a read-out only, and no rule acts on it.

### 3.3 Formations: shapes with properties

A **formation** is a shape a group takes, and a set of properties that make it worth taking.
They are data (`battle.json formations`), chosen by the group's tactic (§3.6) among those its
doctrine allows (warfare.json doctrines gain `formations`):

| Formation | Shape | Properties (defaults) | Strong at | Weak at |
|---|---|---|---|---|
| `swarm` | loose crowd, no slots | `cohesion_max` 0.4, `speed` 1.0, `def` 0, `flank_resist` 0 | fast, never tied to a slot | no mutual protection; folds when flanked |
| `line` | one or two ranks facing a front | `cohesion_max` 0.9, `speed` 0.8, `def` 2, `flank_resist` 0.5 | holding a frontage, rotating the hurt | its ends; slow to turn |
| `hedge` | a line of spears, braced | `cohesion_max` 1.0, `speed` 0.4, `def` 3, `flank_resist` 0.3, needs `spear_share` ≥ 0.5 | a charge (the set spear, §3.4) | close press (§3.4); turning; anything at its side |
| `ring` | a circle facing out | `cohesion_max` 0.8, `speed` 0.3, `def` 2, `flank_resist` 1.0 (it has no flank) | being surrounded; covering the downed, a child, a lone stand | concentrated attack on one point: its frontage is thin everywhere |
| `screen` | missiles spread wide, a step behind or ahead of a line | `cohesion_max` 0.5, `speed` 1.0, `def` 0 | missiles before the clash | anyone who reaches it: it gives ground at once |

A **shield wall** waits for shields: when a shield is an item (weapons.json, an invention),
`wall` joins this table with high `def` against missiles. It is listed so the table has room for
it, not built now.

Lines are laid out from the group's front (point `at` and facing `n`):

- **Front rank**: the hardiest by `threat.score`, `file_w` apart. **Second rank** `rank_gap`
  behind: spears (reach 32) strike past the front's clubs (reach 24) from there. A `screen`
  stands `missile_gap` behind (or ahead before contact) along the same front.
- The front is **eased** toward where it should be (`front_ease`), never snapped. Slots are given
  out again only when membership changes, a slot drifts more than `reslot_d`, or the facing turns
  more than `reslot_deg`.
- **Rotation**: a front-ranker below `fall_back_below` goes `back` and a second-ranker steps up,
  but only one who is **ready** (stamina at least `line.step_up_stamina`, 0.5, and `in`). If
  nobody is ready, the hurt one stays in the front, so rotation never makes fresh men out of
  nothing. The change is not instant: the two walk past each other (`line.swap_secs`, about 1 s),
  and for that second the place is open (§3.4). So a rotation under heavy pressure can cost a
  man, which is why the commander rotates in a lull (the tactic `rotate`). The one stepping back
  recovers stamina only at `rest_regen` and only with no enemy within reach + `rest_gap`
  (§3.9): pressed, they don't recover.
- **Frontage** is the group's width, set by its members and formation, and capped by the
  **ground** (§3.7). That is what makes a ford a ford.

### 3.4 Blows: weapons, armour and the press

A blow stays **one formula**, the one every fight already uses (`rules.json combat`:
`armor_mult(d) = armor / (armor + d)` with `armor` = 10, a roll in `spread`). What changes is
that the **context** of the blow feeds it through named factors, each from data. The exact
contract:

```
D_body   = what the target wears and is: u.def × (1 + 0.15 × combat lv) + inv.add("def")
           + bronze (+3); for a beast or clan warrior, p.def           (today's unit_def, minus the next line)
D_place  = where it stands: wall_def + crisis rally + the centurion aura + cohesion × formation.def
D        = max(0, D_body − pierce) + D_place                            # never below 0
harm     = A × roll × armor_mult(D) × press_f × charge_f × flank_f
A        = the attacker's attack as today (sim.unit_atk / p.atk)
press_f  = the weapon's press factor when the attacker is in a crush, else 1 (the predicate below)
charge_f = charge.mult on a charge's first blow, else 1 (set spear: §3.4 below)
flank_f  = 1 + flank × (1 − cohesion × formation.flank_resist) on a flanking blow, else 1
```

- **Pierce takes off body armour only, never `D_place`.** A spear thrust bites through hide;
  it does not undo the shield wall beside you, the wall in front of you, or the line's
  cohesion. And `D` cannot go below 0, so pierce can never turn armour into a bonus.
- **Press** multiplies harm; it does not change reach. Reach decides whether a blow can be
  struck at all; press decides how well it lands in a crush.
- **Tiredness** is not in the harm: it acts on blow **time** (stamina, below), so a tired
  fighter strikes less often, not more softly. It is counted once, in one place.
- **Stagger** acts on blow time too (`cd`, the rules below), never on harm.
- With every factor at 1 and no formation, this is exactly today's blow. That is checked by
  `test_battle_blow_contract`, so phase 1 changes no fight that is not in a battle.

- **Weapon properties** (weapons.json gains keys; numbers are proposals):

  | Weapon | `pierce` | `stagger` | `press` (close-quarters factor) | `brace` | Note |
  |---|---|---|---|---|---|
  | club | 0 | 0.5 s on any blow that lands, armour or not | 1.0 | no | blunt: it rocks you through hide |
  | spear | 1 | 0 | 0.7 when an enemy is within `press_r` (12) | yes | reach and the hedge; clumsy in a crush |
  | axe | 2 | 0.2 s | 1.0 | no | bites through hide |
  | sling | 0 | 0.2 s | — | — | weak against armour (`def`) |
  | bow | 1 | 0 | — | — | |

  **Stagger** is the "damage is not injury" point at our scale: a club that does little through
  bronze still costs the target its next blow. It needs no new health model. The rules:
  - A weapon's `stagger` applies on **every blow that lands** with it (harm above 0), whatever
    the armour. The charge (`charge.stagger_secs`) and the set spear stagger only on their own
    trigger (§3.4 below). Crits and flanking add no stagger.
  - A stagger **sets** the target's blow timer to at least the stagger
    (`cd = max(cd, secs)`). It never adds: staggers do not stack. A longer one landing during a
    shorter one replaces it, and a shorter one does nothing.
  - After a stagger ends, the target cannot be staggered again for `stagger.guard` (1.0 s). So
    two clubs taking turns on one target slow it, but cannot stop it striking back.
- **The press**: a long weapon needs room to draw back and thrust, and any body in the way
  takes that room, friend or enemy. The predicate is exactly: the attacker is **in a crush** when
  at least `press_n` (2) other fighters, of any side except the target, stand within `press_r`
  (12) of them. A dressed line (`file_w` 22 apart) is never a crush by itself; enemies pushed in
  among it, or a pile-up, is. A hedge broken into is a hedge in trouble, and a spear in a
  scrum is worth less than a club.
- **Engagement capacity** replaces the hard gang-up cap. Round each target lie `k` **places**,
  equal arcs (`k = floor(2π × place_r / file_w)`, with `place_r` the target's radius plus a
  typical reach: about 6). A place is **closed** when one of the target's friends stands
  within `file_w` of the target **in that arc**: by direction, so friends behind a fighter close the
  places behind them and leave their front open. An attacker claims the open place nearest the
  direction they come from, and only an attacker holding a place may strike (missiles need no
  place). At most `max_on_one` (3) places are ever open at once.
  - A fighter in a line has one or two open places (their front). One cut off has all of
    them, up to the cap. That is why a line protects and why being cut off kills.
  - The protection is only as good as the friends: when the neighbours fall or step back,
    their arcs open. A surrounded group's outer members end up with places open on every side.
  - Fighters with no place take the nearest target with an open place within `retarget_r`, or
    stand in the second rank behind the thinnest part of their own front, and step in when a
    place opens. They never run past their own front alone.
- **Flanking** is measured with a normalised direction (the earlier draft's formula mixed a
  distance with a cosine):

  ```
  var dir := (attacker.pos - target.pos).normalized()
  var flanking := dir.dot(target_group.front.n) < -cos(deg_to_rad(flank_deg))   # 60°: from behind 120°+
  ```

  It reads the group's facing, so it needs none per fighter and works for clan warriors, which
  have none.
- **The charge**: a fighter who covers the last `charge_r` (90) without stopping at
  `charge_speed` (0.8) of their walk or faster, **in a group at or above `charge_min` cohesion**,
  lands the first blow ×`charge.mult` (1.5) and staggers the target `stagger_secs` (0.6).
- **The set spear**: a defender wielding a weapon with `brace`, who has moved less than
  `set_still` (6) in the last `set_secs` (1.0), in a `line` or `hedge`, with the charger in front:
  `(charger.pos − spear.pos).normalized().dot(group.front.n) > cos(60°)`. Against it the charge is
  turned round: no bonus or stagger for the charger, the spear strikes first and out of turn at
  ×`set_mult` (1.4), and the charger is staggered.
- **Stamina**: `per_blow` (0.08) a blow; back at `regen` (0.05) a second while engaged and at
  `rest_regen` (0.25) out of reach (`rest_gap`). Below `slow_below` (0.3) blows come ×`slow_cd`
  (1.4) slower, and never slower than that.
- **Missiles**: the screen shoots at enemies between the weapon's `keep` and `range`, never at
  one within `clear_r` of a friend (no shots into a scrum), loses `cover` to trees, and gives
  ground from anyone who reaches it.

**Injuries.** We keep health as the one measure of harm, with what already follows from it (below
30% a person walks slower, `sim.unit_speed`), plus stamina (exhausted), stagger (rocked), nerve
(`back`) and the routed state. The wounded who go *down* and can be dragged out are §3.8, behind
a switch. A fuller injury table (light, serious, maimed) is not taken up: at a dozen fighters a
side the player cannot see it, and it would double every blow's work (§11).

### 3.5 Breaking, withdrawing, rallying

Three different ways to leave a fight:

- **Rout** (a group broke): its members run to the side's **anchor**: the commander if alive
  and routed with them, else our nearest fire or stores, or the band's staging point. Pursuers
  within reach get the free blow. Friends who see it lose morale (§3.2).
- **Withdrawal** (ordered by the commander, §3.6): the group keeps its formation and facing and
  backs off toward the anchor at `withdraw.speed` (0.5 of its walk). It takes blows as usual from
  anyone in reach, with **no** free blow, and it loses cohesion for moving (§3.1) like any group
  that moves. Missiles, a faster pursuer, a ford on the way back or an enemy across the road all
  still cost it. A withdrawal reduces losses; it does not remove them.
- **The rear guard** is a group of its own: when a group of at least 4 withdraws,
  `max(2, round(withdraw.rear_share × members))` of its hardiest split off as a new group (formation `line`, tactic `hold`,
  facing the enemy), so it has its own cohesion and morale and the rules need nothing special
  for it. It holds for `withdraw.rear_secs` (6), then withdraws itself toward the same anchor,
  and it **returns** to its parent group when within `rally.rally_r` of it. A return is not a
  merge: the parent keeps its own morale and cohesion, and the rear guard's members simply take
  places in it (filling gaps, §3.1), so a battered rear guard cannot drag a healthy parent down.
  A rear guard returns only to a `formed` or `withdrawing` parent. If the parent is `broken`, the
  rear guard goes on to the anchor and stands there as a group of its own until the parent has
  rallied, then returns; if the parent is `gone`, the rear guard stays a group of its own. While
  it holds, it is exempt from the `min_group` merge. If the parent
  reaches the anchor first, the rear guard's hold ends at once. If the parent breaks, the rear
  guard is a neighbour that broke (§3.2): it may hold, withdraw or break by its own state. If
  the rear guard breaks, the parent takes the same neighbour loss and its flank toward the
  enemy is open.

**Two kinds of withdrawal**, told apart by the group's `objective`, set with the order:

- `reposition` (the tactic `withdraw`, the player's **Fall back to the wall / the fire**): the
  group backs off to a place to fight from. At the anchor it becomes `formed` again (tactic
  `hold`) and fights on there. That is the point of falling back to the wall.
- `leave` (the general withdrawal when resolve is below `give_up`, or a band leaving with its
  spoils; the player's **Let them go** is not this: it only stops our pursuit): the group is going home. At the
  anchor it does **not** re-form. It keeps going (a clan's band toward its village, ours to
  shelter by the fire) and **disengages**: it leaves the battle (`gone`, members `out`) once no
  hostile fighter has been within `leave_r` of any of its members for `disengage_secs` (6),
  counted from when the order reached it. If it is caught before that, it fights where it
  stands as a withdrawing group: it takes blows, it can break, and the disengage count starts
  again when it is clear. It never turns back into the fight by itself.

A fighter who left a battle by disengaging is **guarded** against being pulled back in:
for `rejoin_guard` (30 s), coming within `engage_r` of a hostile fighter does not make them join
a battle. Only being struck does (they defend themselves, and join as a new fighter). So an enemy
walking past a band on its way home does not restart the fight; one that attacks it does.

A group's states and the only ways between them:

```
formed ──(withdraw, objective reposition or leave)──> withdrawing
withdrawing[reposition] ──(at the anchor)──> formed
withdrawing[leave] ──(clear of every hostile for disengage_secs)──> gone
formed ──(morale < break_at)──> broken
withdrawing ──(morale < break_at, or cohesion < hold_min while pressed)──> broken
broken ──(rallied, §below)──> formed          broken ──(rally_max, anchor overrun, off the field)──> gone
```

A broken group never goes straight into a withdrawal: it must rally to `formed` first, and only
then can it be ordered back in good order.
- **The band leaving with its spoils** (warfare.gd `loot_home`) is a withdrawal with objective
  `leave`.

**Rallying**, per group:

- A broken group takes **no further morale losses** while it runs.
- It recovers while no enemy has been within `safe_r` (160) of the **anchor** for `safe_secs` (4),
  at `rally_regen` (0.04) a second, twice as fast at a fire or with the commander. A straggler
  chased elsewhere does not hold the others back.
- At its rally threshold it re-forms. Each routed member rejoins once within `rally_r` (80) of
  the anchor with no enemy within `safe_r` of **them**.
- The threshold **rises with every rally**: `rally_at` (0.4) + `rally_step` (0.15) × `rallies`,
  and after `rally_max` (2) rallies the group does not re-form at all. It goes home, or with
  ours, to the fire and stays out of the fight. A rallied group re-forms at its threshold's
  morale with its stamina as it is: back in the line, but tired.
- A group whose anchor is overrun never rallies. Rallying costs the side nothing by itself, but a
  rallied group that breaks again counts as a new break (§3.2).

### 3.6 Command: who decides, and how well

Every side has a **commander**: our War Chief, the band's war leader (rivals spawns one, named,
`leader: true`, with a banner), the biggest wolf, the tiger itself.

**Succession.** When the commander falls, the shock hits (§3.2), and after `succession_secs` (4,
×2 without a War Chief office or a clan's leader), the best surviving group leader (command
score, below) takes command. Until then the side has no commander: groups keep their last tactic
and nobody commits the reserve. A fallen commander costs the fight **coordination for a while**,
not the fight outright.

**Command quality.** The **command score** is separate from the combat score (`threat.score`,
which picks targets and the front rank). For our people it is the combat rank (ranks.gd), the
`warchief` career, the office of War Chief, and battles fought and won (a new `u.battles` count),
weighted in `command.score`; for a clan warrior it is `leader: true` first, then the clan's era;
for beasts it is size. A strong fighter who has never led is a strong fighter, not a leader.
It picks group leaders and successors, and for the commander it sets:

| What | Better command means |
|---|---|
| `think_secs` | decides more often (4 s for the best, 10 s for the worst) |
| `order_delay` | a decision reaches a group sooner (0.5 to 3 s; ×2 for a group beyond `command_r` of the commander). A group within `voice_r` (100) of the commander hears it at once: no delay |
| which tactics it may use | some tactics need `command` ≥ their `min_command` (data) |

**No commander, no tactics**: a side without one (our tribe without a War Chief, a band whose
leader fell, until succession) fights as each group can: `swarm` or whatever it stood in, going
for the nearest. Today's brawl is what a leaderless fight looks like, which is why the office
matters.

**Tactics: a short list of rules, read in order** (data: `battle.json tactics`, each with its
conditions and what it does; doctrines pick and order them; the commander gives each group the
first rule whose conditions hold, every `think_secs`). The conditions are named predicates on the
battle, typed like story conditions:

```jsonc
"tactics": [
 {"do": "withdraw",  "if": {"resolve_below": 0.2}},
 {"do": "reinforce", "if": {"group_cohesion_below": 0.4, "reserve_ready": true}},
 {"do": "cover_flank", "if": {"neighbour_broken": true}},
 {"do": "rotate",    "if": {"front_tired_above": 0.5}},
 {"do": "commit_reserve", "if": {"enemy_committed": true, "reserve_ready": true}, "min_command": 3},
 {"do": "flank",     "if": {"frontage_lead_above": 1.4}, "min_command": 4},
 {"do": "charge",    "if": {"enemy_cohesion_below": 0.4, "group_cohesion_above": 0.6}},
 {"do": "brace",     "if": {"enemy_charging": true, "spear_share_above": 0.5}},
 {"do": "pursue",    "if": {"enemy_broken": true, "within_pursue": true}},
 {"do": "hold"}
]
```

The verbs, each a small piece of code: `hold` (stay in formation), `advance`, `charge`,
`brace` (form a hedge), `flank` (the group's end wraps round the enemy group's), `cover_flank`
(swing the facing toward an open flank), `rotate`, `reinforce` (move a reserve group into the
gaps of a weak one), `commit_reserve`, `withdraw`, `pursue`, `ring` (form a ring, when
surrounded or covering the downed). Both sides use the same verbs and the same reader; doctrines
and command decide which they reach.

**Refusing a fight.** Before contact the commander weighs it: `threat`'s odds against the enemy
in sight, adjusted by the ground (§3.7). A band already does this (warfare.gd `turn_back_below`).
Our War Chief does it too: below `refuse_below`, the line is not drawn up in the field. The
people fall back behind the wall or to the fire (the hearth and wall factors then apply) and
let the band come to them, or let it take what it takes from the outskirts. That is a decision
the player can see in the chronicle ("War Chief Ash would not meet them in the open").

### 3.7 Ground: where to fight

The ground limits **how many can fight**, and that matters more than any bonus:

- **Usable frontage** at a point: the width of passable land across the line between the sides,
  measured on the way (`D.is_water`, walls, steep or burning ground). At a ford, it is the ford's
  width (`ford_width`). In a gate, the gate's. Groups lay out no wider than that. With engagement
  capacity (§3.4), this is the whole of the chokepoint: three defenders in a ford meet three
  attackers at a time, however many are behind them, and the defenders rotate their tired.
  `ford_def` is dropped: the narrowness is the advantage, and the water only slows (`ford_slow`,
  movement through the water ×0.6, and cohesion's `moving` term rises with it).
- **Woods**: movement ×`wood_slow`, formation `cohesion_max` ×`wood_cohesion` (no line holds
  among trees), missiles lose `cover` of their hits, and sight is short (is_visible already). A
  band waiting in woods is where the era-3 ambush hides.
- **Dark**: sight short. A side fighting in the dark it didn't plan for starts at −0.1 morale.
- **Walls and gates**: block movement as today. The gate's frontage is the gate.

**Choosing the ground.** When the War Chief draws up the line (warfare.gd `_post`), they score
a few candidate places on the band's way: the default spot, the nearest ford the band must cross,
the gate if walled. Each candidate `p` is scored, the weights in `ground.score`:

```
S(p) = w_front × frontage_advantage(p)   # how many of theirs can face how many of ours there: min(1, ours / their usable frontage) − min(1, ours / theirs in the open)
     + w_def   × defence(p)              # 1 − the product of the hearth and wall morale factors that apply at p
     − w_walk  × walk(p)                 # t_ours / t_band, in [0, 1): see below
     − w_bypass × bypass(p)              # how much of what we guard the band can reach without passing p, from 0 to 1
```

`walk(p)` is defined so that it never divides by zero. First, a place is **ruled out** (not
scored) when `t_ours ≥ t_band − ground.arrive_margin` (5 s): we would not be drawn up before they
arrive. That includes a place both sides reach together, or the band is already at. Every place
left has `t_band > t_ours + arrive_margin ≥ arrive_margin > 0`, so `walk = t_ours / t_band` is
well defined and in [0, 1). If every candidate is ruled out, the line is drawn up where it stands
(the old `_post`). The weights are all ≥ 0 (the config is checked and a negative weight is
read as 0); the signs are in the formula, so a cost can never turn into a reward.

Every term is in [0, 1], so no term runs away. Farther is never
better for its own sake: distance only costs, through `walk` (a long walk) and `bypass` (a place
far forward is easier to go round). The default spot scores 0 on every term, and anything that
beats it is taken. That is how
"they met them at the ford" happens without being scripted. A band choosing where to strike
(warfare.gd `_aim`) reads the same score from the other side.

### 3.8 People who matter

- **War leaders and group leaders** (§3.6): banners, the aura, the charge called out loud
  (`u.say`), the shock when they fall, succession.
- **Champions and challenges.** From `duel.when` (era 2), before the lines close, a side's best
  may step out and call a challenge (`duel.chance`, more for the `belligerent`). If answered, the
  lines stand and watch while the two fight. The winner's side gains `duel.win` morale in every
  group and the loser's loses it (a shock). It ends early, and the lines close at once, after
  `duel.max_secs` (20), when anyone strikes a duellist or a watcher, when a battle order is given,
  or when another side joins.
- **The wounded and the rescue** (`wounds.on`, off until phase 6, §8): below `down_below` a
  fighter is *down*; they bleed out in `bleed_secs` unless dragged to the fire (kin and bonds
  first, the `aid` verb). The enemy may finish them (`finish_chance`). A group in `ring` round
  its downed is the picture this should make.
- **Last stand**: a fighter with no friend within `alone_r` who cannot run (cornered by wall or
  water, or covering a child or the downed) fights at ×`last_stand` and never wavers.

### 3.9 The contract: states, values, order

Everything in §3 that holds state, written down once, in the form the implementation follows.

**A fighter's states.**

| From → to | When | What follows |
|---|---|---|
| (none) → `in` | they join (§3: within `engage_r` of a hostile fighter in the battle; while `rejoin_guard` runs, only by being struck) | they take a group (membership below) and a slot |
| `in` → `back` | nerve < `morale.waver_below`, or health < `line.fall_back_below` | they leave their slot and walk `back_dist` behind the front; their arc opens (§3.4) |
| `back` → `in` | **all** of: nerve ≥ `waver_below` + `back_gap` (0.1), health ≥ `fall_back_below` + `back_gap`, stamina ≥ `line.step_up_stamina`, and a free slot in their group | they walk to the slot (the place is open until they reach it) |
| `in` or `back` → `routed` | their group breaks | they run to the anchor; the free blow applies to them |
| `routed` → `in` | their group rallies, and they reach `rally_r` of the anchor with no enemy within `safe_r` of them | they take a slot in the same group |
| any → `out` | they fall; or their group is `gone`; or the battle ends | they leave the battle; `fallen` counts the dead only |

- Health does not come back in battle (healing is the healer's, after). So someone who went
  `back` hurt usually stays `back` for the rest of the battle: out of the fight but still
  standing with their group, which is what a wounded man in a line does. If a War Chief's
  rally or the reserve lifts nerve, only the **wavering** come back in.
- A `back` fighter is a target like any other: an enemy with an open place may strike them and
  missiles may hit them. They strike back only when struck **and** cornered (no ground to step
  back to). They recover stamina only while no enemy is within reach + `rest_gap`, so `back` is
  never a safe way out of the fight.
- `back` and `routed` are never entered from the outside rules (`defense.flee_below`, a
  raider's 20%): inside a battle those don't run (§3).

**A group's states.** (As in §3.5, with the reasons for breaking kept.)

| From → to | When | What follows |
|---|---|---|
| (new) → `formed` | a join with no group to take, a split, or the battle forming | morale `morale.start` (+ start modifiers), cohesion its formation's target |
| `formed` → `withdrawing` | tactic `withdraw` reaches it | §3.5 |
| `withdrawing` → `formed` | objective `reposition`, and it reaches the anchor | tactic `hold` |
| `withdrawing` → `gone` | objective `leave`, and no hostile fighter within `leave_r` of any member for `disengage_secs` | members `out`, guarded by `rejoin_guard` |
| `formed`/`withdrawing` → `broken` | morale < `break_at`; or, withdrawing, cohesion < `hold_min` while pressed | B += 1 for the side; members `routed`; `broke_why` recorded (below) |
| `broken` → `formed` | rallied (§3.5) | `rallies` += 1; morale = its threshold; cohesion from 0 toward its target |
| `broken` → `gone` | `rally_max` reached, anchor overrun, or every member `out` | members go home / to the fire: `out` |

Each group keeps a short list of its recent morale losses, `{t, cause, amount}`, with entries
older than `why_secs` (10) dropped as new ones come. The amount is what was **paid**, after the
per-second cap. A loss held over by the cap is paid out later under its own cause, first in,
first out, so the list always adds up to what the morale actually fell. The list is saved.
`broke_why` is the cause with the largest total in the list when the group breaks, ties by the
order of the fixed list below. The causes are a fixed list: `losses`, `leader_fall`, `commander_fall`, `flanked`, `outnumbered`,
`neighbour_broke`, `ragged` (the `loose_morale` part), `duel`. It is saved, it is in
`summary()` and the aftermath ("their left broke, outnumbered"), and the lab counts it.

**Group membership.** Only these move a fighter from one group to another, and each says
what happens to the groups' values:

| Event | Membership | Values |
|---|---|---|
| **join** | a new fighter takes the nearest `formed` group of their side within `join_r` (150) with room; otherwise a new group | the group keeps its morale and cohesion; the newcomer fills a place (the `gap` term) |
| **split**: over `group_max`, or a rear guard, or a reserve detached by a tactic | the split-off part is chosen by rule (along the front: the members at the far end by their slot's place on the front; a rear guard: the hardiest; a reserve: those named) | the new group takes the parent's morale, cohesion and `rallies` **exactly** (a piece of a group at 0.6 is at 0.6); the parent keeps its own |
| **merge**: a commander's `reinforce` folds a small group into another, or a group falls below `min_group` (2) and a formed group of its side is within `join_r` (a holding rear guard is exempt) | the smaller joins the larger | morale and cohesion: the mean of both, weighted by members `in`; `rallies`: the larger of the two |
| **return**: a rear guard reaches its formed or withdrawing parent (§3.5) | the rear guard's members join the parent | the parent's values are kept unchanged; the members fill places |
| a group **breaks** | none: the broken group keeps its members | §above |

- A broken group never merges with a formed one, and a routed fighter only ever rejoins **their
  own** group. A broken group therefore cannot turn into a healthy one by being folded in.
- A group's leader is kept until they are `out`; then the next by command score takes it, and
  the group takes no shock unless it was the commander (§3.2's table).

**Accumulated values: update and reset.**

| Value | Update | Reset |
|---|---|---|
| group morale | events (§3.2), capped at `max_drop_s` × dt a tick except shocks; gains a second × dt | set at forming, rally and merge as above |
| cohesion | `move_toward` its target (§3.1) | set at forming; from 0 toward its target after a rally |
| resolve | **computed** from B, F, n0 (§3.2), never stored | never: it is the side's whole history in this battle |
| B, F, n0 | +1 per break / per death / per new fighter | never within a battle; split copies them, merge adds them |
| stamina | − `per_blow` a blow; + regen × dt (`regen` engaged, `rest_regen` out of reach) | not reset in battle; after the battle it is the person's ordinary rest |
| rallies | +1 per rally | never; merge takes the larger |
| `u.battles` | +1 at the end of each battle fought | never (it is the person's experience) |

Every per-second rate is multiplied by `dt`, and every event is a count. Nothing is "per tick".
That is necessary for the fights not to depend on the tick, but not enough. Timers fire on the
first tick at or past their time, so a blow's cooldown is rounded up to a tick. Movement steps by
`dt` through `step_move`, and the events of one tick are applied together. The same seed at
another tick also draws its random numbers in another order, so it plays **another** fight. The
claim is therefore statistical, and the lab checks it as two separate properties (§7.2):
**determinism** (same seed, same tick, same start: the same events, exactly) and **tick
robustness** (many seeds at 0.025, 0.05 and 0.1 s: the same distributions within noise). The
game itself always runs at 0.05 s, so the second is insurance against a rule that hides a
per-tick constant, not a feature.

**The order of a tick.** The sim already moves and strikes people in a fixed order (`units` in
order, then `predators`). The battle adds one step after them (`battle.update(dt)`, after
`update_predator` and before `war.update`) and never acts inside them:

1. **Movement and blows** run in `update_unit` / `update_predator` as today, toward the slots and
   targets the battle gave out last time. A blow that lands, a fall, a stagger and a charge are
   **recorded** into the battle's event queue as they happen, in that order.
2. **Joins**: new fighters within `engage_r` join (in `units` order, then `predators`).
3. **Events applied**, in the order they were recorded: falls (F, leaders, shocks), morale
   losses and gains, with the per-second cap.
4. **Membership**: splits, merges, leaders replaced.
5. **Cohesion** for every group, then **nerve** and the fighters' `in`/`back` transitions.
6. **Group states**: breaks (with `broke_why`), arrivals at the anchor, rallies, `gone`.
7. **Commanders**: those whose `think_secs` has come decide; orders whose `order_delay` has run
   out reach their groups. A leader who fell this tick has already been replaced in step 4, so
   the shock lands before any decision is made.
8. **Battles**: merges and splits of battles, ends.
9. **Signals**: `battle_moment`, `battle_started`, `battle_ended`, in the order of the events.

Every list is walked **in id order** (battles, sides, groups, members), every tie is broken by id,
and ids come from counters on `sim.battle` (`next_battle`, `next_group`) that are saved. Random
draws (a blow's roll, a crit, a challenge) come from the sim's one random stream, in the order
above, as every other rule does, so `test_determinism` covers battles. Like the rest of the game,
a battle continued after a load is not the same draw as the one that would have run on.

**Targets and hostility.** Every verb that picks someone to fight (a fighter's target, a
tactic's "the enemy", a charge, a pursuit, a missile, a duel) picks only among sides
`battle.hostile()` to its own. "The enemy" of a group in a tactic condition is the hostile group
it has exchanged most blows with in the last `press_secs`, ties by id, or the nearest hostile
group when it has fought none. No verb has a target list of its own.

## 4. Making it fun to watch (presentation)

Reads the battle; changes nothing in the sim.

- **The tide bar**: each side's standing morale and numbers (`12 ⚔ 9`), clan-coloured, in the
  crisis banner or floating over the fight. A thin line beneath it shows each **group** as a
  segment, so you can see the left flank going red while the centre holds.
- **The shape, drawn**: each group's front as a faint line (bright when cohesion is high, broken
  into dashes as it falls), dust at contact, banners over the commander and group leaders. A
  ring reads as a ring and a hedge as a bristle of spears.
- **The battle's chapters**, recorded, not scripted: the log tags each stretch as approach,
  skirmish (missiles only), clash, pressure (a flank, a reserve, a rotation), breaking point,
  pursuit, regrouping. A raid may be approach-skirmish-gone, and a war may clash twice. The
  aftermath report tells it in those chapters.
- **Moments called out**: charge, challenge, duel won, leader falls, command passes, a group
  breaks, a flank turned, the reserve fills the line, a rally, a withdrawal in good order, a
  rescue, a last stand. Each gets a popup at its place, a speech mark (`u.say`) and a chronicle
  line. Key ones get a short **hit-stop** (main.gd's time scale only, so the sim stays
  deterministic). There is at most one every `moment_gap` (8 s), only on screen (off screen: a
  HUD prompt that jumps the camera there), never above `moment_max_speed` (2×) or in the fast
  night, and one hit-stop covers every battle within the gap.
- **Sound**: a battle layer whose drums follow `intensity`, a horn at a charge and at a break,
  clashes in bursts at the fronts.
- **Bodies and traces** stay until buried, and the ground keeps a scar for a few days.
- **Aftermath**: where, how long, the chapters, each side's fallen, who turned it, the commanders
  and what they decided ("Ash would not meet them in the open; they broke twice at the wall").
  It feeds memories, feats, the LLM saga and the rivals' deeds.

## 5. Knobs

### 5.1 `config/battle.json` (every number above lives here)

```jsonc
{
 "engage_r": 220, "leave_r": 420, "merge_r": 120, "split_secs": 10, "group_max": 8, "min_group": 2,
 "join_r": 150, "group_secs": 0.5, "disengage_secs": 6, "rejoin_guard": 30, "why_secs": 10, "back_dist": 30, "back_gap": 0.1,
 "cohesion": {"ease": 0.5, "led_r": 140, "gap": 0.5, "moving": 0.3, "turning": 0.3, "sides": 0.25, "press_secs": 3,
  "penetrated": 0.1, "tired": 0.3, "thinned": 0.4, "settle_secs": 3, "led_ease": 1.5,
  "hold_min": 0.3, "give_ground": 8, "charge_min": 0.5, "loose_morale": 0.8},
 "morale": {"start": 0.7, "break_at": 0.25, "max_drop_s": 0.15, "shocks": ["leader_fall", "commander_fall", "duel"],
  "fall": 0.06, "leader_fall": 0.15, "commander_fall": 0.30, "commander_fall_other": 0.10,
  "champion_kill": 0.08, "flanked": 0.02, "local_r": 80, "outnumber": 0.01, "outnumber_secs": 3,
  "neighbour_break": 0.10, "neighbour_r": 160, "fill": 0.05, "fill_cap": 0.2,
  "aura": 0.01, "aura_r": 140, "aura_cap": 0.2, "hearth_morale": 0.7, "hearth_r": 300, "wall_morale": 0.6,
  "unplanned_dark": 0.1, "waver_below": 0.3, "hurt_nerve": 0.3, "free_blow": 1.5},
 "resolve": {"start": 1.0, "per_break": 0.25, "commander_extra": 0.5, "loss": 0.6, "give_up": 0.2},
 "rally": {"safe_r": 160, "safe_secs": 4, "regen": 0.04, "rally_at": 0.4, "rally_step": 0.15, "rally_max": 2, "rally_r": 80},
 "withdraw": {"speed": 0.5, "rear_share": 0.25, "rear_secs": 6},
 "formations": {"swarm": {...}, "line": {...}, "hedge": {...}, "ring": {...}, "screen": {...}},
 "line": {"file_w": 22, "rank_gap": 20, "missile_gap": 40, "clear_r": 20, "max_on_one": 3, "retarget_r": 60,
  "flank_deg": 60, "flank": 0.15, "press_n": 2, "fall_back_below": 0.35, "step_up_stamina": 0.5, "swap_secs": 1.0, "place_r": 34, "front_ease": 0.5, "reslot_d": 40, "reslot_deg": 25, "press_r": 12},
 "stagger": {"guard": 1.0},
 "charge": {"charge_r": 90, "charge_speed": 0.8, "mult": 1.5, "stagger_secs": 0.6,
  "set_still": 6, "set_secs": 1.0, "set_mult": 1.4},
 "stamina": {"per_blow": 0.08, "regen": 0.05, "rest_regen": 0.25, "rest_gap": 30, "slow_below": 0.3, "slow_cd": 1.4},
 "command": {"score": {"rank": 1, "career": 2, "office": 2, "battles": 0.2}, "think_secs": [4, 10], "order_delay": [0.5, 3], "command_r": 300, "voice_r": 100, "succession_secs": 4, "refuse_below": 0.35},
 "tactics": [ ... ],
 "ground": {"score": {"w_front": 1, "w_def": 0.5, "w_walk": 0.7, "w_bypass": 1}, "arrive_margin": 5, "ford_width": 60, "ford_slow": 0.6, "wood_slow": 0.8, "wood_cohesion": 0.6, "cover": 0.3},
 "pursuit": {"pursue_r": 450},
 "duel": {"when": {"era": 2}, "chance": 0.35, "win": 0.2, "watch_r": 160, "max_secs": 20},
 "wounds": {"on": false, "down_below": 0.12, "bleed_secs": 40, "drag_speed": 0.6, "finish_chance": 0.3},
 "last_stand": {"alone_r": 90, "atk": 1.4},
 "show": {"moment_slow": 0.15, "moment_secs": 1.2, "moment_gap": 8, "moment_max_speed": 2, "tide_bar": true, "dust": true},
 "texts": {"...": "moments, chapters, chronicle lines, barks, all translated"}
}
```

warfare.json doctrines gain `formations` (allowed), `tactics` (which rules, in what order),
`duel`, `ambush`. weapons.json gains `pierce`, `stagger`, `press`, `brace`.

### 5.2 Three dials over the knobs

Each dial is a factor `k` in [0.5, 2] (1 = the config as written), and **raising a dial always
means more of its name**. The dial for morale is called **grit**, not nerve, because nerve is
already each fighter's own value (§3.2). Keys are written `block.key` as in §5.1, and every key
named here exists there under that name. The direction of every key is fixed here:

| Dial | ×k | ×1/k | Untouched | Low end | High end |
|---|---|---|---|---|---|
| **lethality** | blow damage, `morale.free_blow`, `wounds.finish_chance` (clamped to 1) | — | `wounds.on` (a preset's choice) | few deaths, fights are about breaking | bloody |
| **grit** | `rally.regen`, `resolve.start` (clamped to 1) | `morale.break_at`, `rally.rally_at`, `rally.rally_step`, every morale **loss** in `morale`, `morale.waver_below`, `morale.max_drop_s`, `cohesion.loose_morale` | the shocks (`morale.shocks`), morale gains, every other `cohesion` key | brittle: early breaks, many swings | stubborn: grinds, last stands |
| **pace** | `stamina.regen`, `stamina.rest_regen`, `line.front_ease`, `cohesion.ease` | blow cd, `charge.stagger_secs`, every weapon's `stagger`, `stagger.guard`, `charge.set_secs`, `duel.max_secs`, `rally.safe_secs`, `command.think_secs`, `command.order_delay`, `command.succession_secs`, `withdraw.rear_secs` | every distance, `stamina.per_blow` | slow, readable | fast, chaotic |

`cohesion.loose_morale` sits under grit and not under cohesion on purpose: it is how much a
ragged group's **morale** suffers (§3.1, the last bullet), a morale loss like the others. What
cohesion itself is (the `cohesion` terms) is the ground truth of the fight and no dial bends it.
Pace scales time and never space. Grit spares the shocks, so a leader's fall turns a fight at
every setting. `test_battle_dials` checks each direction in the battle lab. The presets
`skirmish`, `heroic` and `brutal` are a New Game option and a `story.run()` action.

### 5.3 For a game master (MCP-ready)

- `battle.summary()`: battles, sides, commanders, groups (formation, tactic, cohesion, morale,
  members), resolve, the chapters and the last moments.
- Story actions (typed in `story.ACTION_TYPES`): `battle_order {side, group?, order}`,
  `battle_morale {side, group?, add}`, `battle_dials {lethality, grit, pace}`,
  `challenge {side}`.
- Signals: `battle_started`, `battle_moment {kind, battle, who}`, `battle_ended {report}`.

### 5.4 For the player: battle orders

During the crisis, the player may override our commander's next decision with one of these:
**Hold the line**, **Charge!**, **Fall back to the wall / the fire** (a withdrawal), **Strike their
leader**, **Send the reserve**, **Let them go**. Each is a tactic verb from §3.6 given to the
side, or to the group the player clicks. The commander's delay still applies, so a poor War
Chief's orders arrive late, but it is never silent:

- the order shows at once over its group as a pending mark with a ring that empties toward
  its arrival ("Fall back - relayed, 2 s"), and the button in the crisis panel says the same;
- a runner's or horn's mark goes from the commander to the group (a horn if the tribe knows one),
  so the delay is something you see travelling;
- a group within `voice_r` of the commander gets it at once, so the group the War Chief stands
  in always answers immediately. A player who wants fast answers keeps the War Chief near where
  they will be needed. That is a decision, not a lag. With the storyteller off there are no player orders, and the
commander's own rules decide. Those are the same rules, so the core is playable and the office
has a mind of its own.

## 6. One rule for every fighter

- A **wolf pack** is a side of one group in `swarm` (a loose ring round the prey), with the
  biggest wolf its commander. Kill it and the pack's morale takes the shock, and the pack breaks.
  Today wolves flee on a timer.
- A **tiger** is a side of one; it is its own commander, and its foes form a `ring` round it
  (hunt.gd's ring today). hunt.json's muster, ring and fall-back become doctrine data.
- **Our war contracts** (assaulting a clan village, `rivals.defend()` guards) use the same model
  with the clan defending its hearth.

What is only human stays with `line`-capable sides: banners, challenges, braced spears, rallies
at a fire, tactics beyond `hold`/`pursue`/`withdraw`, player orders. Morale, cohesion, breaking,
command shocks and pursuit belong to all. The aim is to delete `defense.flee_below`, the predator
`hp < 20%` retreat, warfare.json `break_at` and the wolves' `raid_t`.

## 7. Measuring it

### 7.1 Invariants, targets and diagnostics

These are three different kinds of number, and they are treated differently:

- **Invariants** must hold in every battle, whatever the matchup: a single breach is a bug and
  fails the test suite (`test_battle_*`, the lab's phase rows). They are: no blow on an ally (no
  side ever strikes one not `hostile()` to it); no group rallies more than `rally_max` times;
  every battle ends; a fighter is in exactly one group of exactly one battle, and changes group
  only by the membership table; resolve equals its formula from the counters; the same seed and
  tick give the same events; a blow outside any formation is today's blow.
- **Balance targets** are what the game as a whole should come to, over the mixed raids that
  real games play (`tools/metrics.gd`, like the balance canary: out of band is a **warning**,
  never a failure). A single matchup in the lab may rightly lie far outside them: a ford fight
  where every break is `outnumbered` is the ford working, not a bug to fix.
- **Diagnostics** are reported and watched, with no band to fix them to. They show what the fight
  feels like and where to look when a target drifts.

| Metric | Kind | Band | Reads |
|---|---|---|---|
| battle length (s, game time) | target | 20–90 | too short: no story; too long: a grind |
| lead changes in a close battle | diagnostic | ≥ 1 in 40% | the tide turns sometimes |
| ended by a break or withdrawal (not annihilation) | target | 70–95% | morale, not attrition, decides |
| moments per battle | diagnostic | 2–6 | enough to retell, not noise |
| our dead per raid (era 2+, with a War Chief) | target | 0.5–2.5 | costly, not ruinous |
| upset rate (weaker side by `power()` wins) | target | 10–25% | swingy, not random |
| participation (share of fighters who struck at least once) | diagnostic | ≥ 70% | nobody stands about |
| rallies per battle | diagnostic | about 1.5 or fewer on average (the cap itself is an invariant) | battles end |
| a group broke while another of its side held | diagnostic | in 20–50% of battles with 2+ groups a side | flanks collapse on their own |
| why groups broke (`broke_why`) | diagnostic | no single cause above 60% | breaks come from several causes, so position and command matter, not only losses |
| casualties in the front rank vs the second | diagnostic | front > second | the line takes the blows |

### 7.2 The battle lab (`tools/battle_lab.gd`)

Fights two set-up sides on a small built map, with ground pieces it can place (a ford, a gate,
a wood), N seeded times, and prints the distribution of outcomes, not one result. It is built in
**phase 1** and grows with each phase. The matchups, sized to this game, are its tests
(`test_battle_lab`, each an expected **direction** over many seeds, not an exact number).
Each matchup is asserted only from the phase that builds what it tests, so no test is written
against rules not built yet:

| Phase | Matchup | Expect |
|---|---|---|
| 1 | 6 vs 6, same men | each side wins 35–65% of fights, and most end in a break, not a wipe-out |
| 1 | 8 vs 5 | the 8 win at least 80%, but not 100% |
| 1 | 6 with a commander vs 6 without (aura and succession only) | the commanded side wins more |
| 1 | a commander killed at 20 s, with and without a successor | succession recovers part of the loss |
| 1 | 6 defending by their fire vs 6 in the open | the hearth side wins more |
| 1 | 6 ordered to withdraw vs 6 routed, the same pursuers | the withdrawal loses fewer, and more than none |
| 1 | a 2-group side, one group set on by twice its number | that group breaks first; the other holds in some fights and is dragged down in others |
| 1 | any battle | no group rallies more than `rally_max` times, and every battle ends |
| 1 | a blow outside any formation, every factor at 1 | exactly today's harm (`test_battle_blow_contract`) |
| 1 | two fighters of different groups cross paths | each stays in their group; morale and cohesion stay continuous (no jump at any tick) |
| 1 | a group split over `group_max`, then merged back | the values follow the membership table exactly; nothing resets |
| 1 | a fighter driven `in` → `back` → `in` | they come back only on every condition of §3.9; pressed, they do not recover stamina |
| 1 | **tick robustness**: 200 seeds each at a tick of 0.025, 0.05 and 0.1 s | the distributions of winner, length, dead and `broke_why` agree within noise (a statistical test, not a replay: each tick plays different fights) |
| 1 | our fight with wolves and our fight with raiders 200 apart, nobody crossing | two battles, not merged; merged once a wolf goes for one of the line |
| 1 | **determinism**: the same seed, tick and start twice | the same battle, event for event (`test_determinism`) |
| 1 | a band ordered to `leave`, an enemy walking past it after it disengaged | it leaves the battle after `disengage_secs` clear; the passer-by does not pull it back; an attack does |
| 2 | 6 in `line` vs 6 in `swarm` (same men) | the line keeps cohesion longer and wins more |
| 2 | 4 slings vs 4 clubs in bronze, and vs 4 in hide | slings do little against bronze, more against hide |
| 2 | 6 fresh vs 6 at 0.3 stamina | the fresh side wins clearly more |
| 2 | a group flanked vs the same group met head-on | the flanked group breaks sooner |
| 3 | 4 at a ford vs 8 attacking | the defenders win more often than the same 4 vs 8 in the open |
| 3 | 8 with a commander vs 8 without (tactics now) | the commanded side rotates and uses its reserve, and wins more than in phase 1 |
| 3 | 6 + a reserve of 3 vs 9 | committing the reserve when the enemy is committed beats committing it at once |
| 3 | clan A fights clan B; wolves come at A; clan C, allied with A, comes at B | nobody strikes an ally; the wolves fight whoever is nearest; when B leaves, A and C fight the wolves on; the battle ends when the wolves go |
| 3 | one battle whose two fights drift apart | it splits after `split_secs`, each part with its own groups and the side's counters |
| 2 | rotation with nobody ready vs with fresh men behind | no rotation without a ready man; a rotation under pressure sometimes costs a man |
| 4 | 6 spears vs 6 clubs, the clubs charging | the spears win more when braced, less when caught moving |
| 4 | 6 withdrawing with a rear guard vs 6 pursuing | fewer dead than without the rear guard |

## 8. Open decisions

1. **Wounded instead of dead (§3.8)?** Build behind `wounds.on`, off and out of every preset
   until phase 6.
2. **How much the player commands.** The six orders, to the side or one clicked group, through
   the commander's delay; never one person at a time.
3. **Core or storyteller?** The model (groups, cohesion, morale, command, tactics, ground) is
   core: one rule for all, and the War Chief decides with the storyteller off. Player orders,
   hit-stop and a game master forcing a duel are storyteller.

## 9. Phases

Each phase is playable, tested (`test_battle_*`, the battle lab's matchups so far), and moves the
replay fingerprints and the balance baseline on purpose.

1. **The model**, built as a **vertical slice first**: one battle of two sides, each of up to
   two groups, with persistent membership, the phase-1 cohesion terms, group morale, breaking and
   rallying, and the lab's first rows, proved over many seeds before anything else of phase 1
   is built. (Line formation is phase 2's first piece: it needs slots, which bring gaps and
   rotation with them, and the slice is meant to show that morale and cohesion turn a fight
   before shape is added.) Then the rest of phase 1: battle, sides (a list) with `hostile()`, persistent groups with the membership
   table (join, split over size, merge below `min_group`), the fighter and group state tables
   with `broke_why`, the tick order and id-ordered walks of §3.9, merging only fights that touch,
   the blow contract (with every factor at 1); cohesion from the terms that need no slots (`moving`, `turning`, `sides`,
   `penetrated`, `thinned`; `gap` and `tired` come with slots and stamina in phase 2), and its
   effect on DEF and morale; group
   morale with the cap and shocks; side resolve; breaking, withdrawal (with its costs; the rear guard waits for phase 4) and
   rallies with rising thresholds; commanders and succession (no tactics yet: `hold`, `pursue`,
   `withdraw`); merging; the log; `battle.summary()`, signals; a minimal tide bar and moment
   popups (enough to watch what is being tuned); **the battle lab**. Replace `break_at` and the
   raiders' `hp < 20%`.
2. **Formation combat.** Formations and their properties; lines, ranks, frontage, rotation;
   engagement capacity; weapon properties (pierce, stagger, press, brace); flanking (normalised);
   stamina. The lab's weapon, formation and fatigue matchups.
3. **Command and ground.** Battle splitting; three-sided targeting tested. Command quality, tactic rules and the verbs, the reserve, cover-flank,
   refusing a fight; usable frontage, fords, woods, the dark; choosing the ground. The lab's
   ford, reserve, commander and flank matchups.
4. **Battle dynamics.** The charge and the set spear; the rear guard; missiles and the screen; pursuit and the
   era-3 ambush; duels; last stands; three-sided battles.
5. **Show.** The drawn fronts, banners, dust, chapters, hit-stop, the battle music, the aftermath
   report; player orders and the dials.
6. **Wounded and rescue**, behind its switch; then fold the wolf pack and the tiger hunt in and
   delete the special cases of §6.

## 10. Not in this design

- A fuller injury model (light, serious, maimed) and a six-stage blow (opportunity, execution,
  defence, penetration, injury, consequence). The one formula with context factors covers what
  a player can see at this scale; revisit if wounds (phase 6) show a need.
- Swords, cavalry, armies of a hundred. Nothing here prevents them (a weapon is data, a group is a
  group), but nothing is designed or tuned for them.
- A random stream of the battle's own (seeded per battle, saved) so that a battle could be
  replayed exactly across a save. The game keeps one stream and does not save it anywhere, so
  this would make battles the only replayable thing in the game; not worth a second source of
  randomness now.
- Fighters thinking for themselves each tick. Decisions are made per group every `think_secs`
  by the commander; fighters only move to their slot, step back, and strike.

## 11. Review log

**First review** (taken): a cap on morale lost a second, except shocks; hearth and wall scale
morale only; the rally gap; a smooth front with slot hysteresis; what the fighters left over do;
archers' distance rules; exact charge, set spear and stamina rules; duel time-outs; pursuit from
a fixed `at0`; hit-stop limits; formation kinds for beasts; wounds off until phase 6.

**Second review** (taken): per-fighter rallying round an anchor; `back` is never a rout; `n0` and
merging defined; the direction of each dial fixed.

**Third review** (mostly taken; this revision):
- *Taken*: the causal chain as the test every mechanic must pass (§2). Group cohesion and group
  morale under side resolve, so one flank can collapse without the whole side (§3.1–3.2).
  Formations as shapes with properties, not an era's look (§3.3). Weapon properties and an
  engagement capacity from free space instead of a hard cap (§3.4). The flank and set-spear
  formulas were wrong (a distance compared with a cosine); now normalised (§3.4). Sides as a
  list, merging that keeps each group's command (§3). Rallies that get harder and cost resolve,
  so a battle ends (§3.5). Withdrawal that costs, with a rear guard reducing the cost (§3.5).
  Command quality, succession and tactic rules for both sides (§3.6). Ground that limits frontage
  rather than adding a bonus, and a War Chief who chooses ground or refuses to fight (§3.7). The
  battle's chapters, recorded rather than scripted (§4). The lab in phase 1, with matchups (§7).
- *Adapted*: the battle → army → formation → fighter hierarchy, folded to battle → side → group
  → fighter and collapsing to one group for a small side, since a raid here is a dozen men.
  Group leaders exist, but no chain of command below the commander. Matchups resized from
  hundreds to the 4–9 a side this game has.
- *Not taken* (§10): the injury table and the six-stage blow resolution; swords and cavalry. Also
  presentation last: phase 1 keeps a minimal tide bar and popups, because a battle that cannot
  be watched cannot be tuned for being watched.

**Fourth review** (taken; this revision): who fights whom (`battle.hostile()`, coalitions as
sides, neutrals never join, three-sided battles end when no two hostile sides remain) and merging
only battles that share a side (§3). The morale dial renamed **grit** so it is not confused with a
fighter's nerve, every dial key written by its full `block.key` as in §5.1, and why
`cohesion.loose_morale` is under grit (§5.2). Stagger defined: on every blow that lands with the
weapon, never stacking, with a guard after it (§3.4). The rear guard as a group of its own, and
the group's states with the only ways between them: a broken group rallies before it can
withdraw (§3.5). Player orders shown as relayed, with no delay within the commander's voice
(§3.6, §5.4). The lab's matchups each tied to the phase that builds what they test, and phase 1's
cohesion limited to the terms that need no slots (§7.2, §9).

**Fifth review** (taken; this revision): the principle that every state, value and decision is
defined (§2), written out as the contract of §3.9: the fighter's states with the exit from
`back` and what `back` exposes them to; the group's states with `broke_why`; persistent groups
and the membership table (join, split, merge, with what each does to morale, cohesion and
rallies); the update and reset of every accumulated value; the order of a tick, id-ordered walks
and saved id counters; hostility used by every verb. Side resolve computed from cumulative
counters, never decremented (§3.2). Cohesion bounded and eased with `move_toward`, its leader
effect separate from the morale aura, and no stacking of the two leaders (§3.1, §3.2). The blow
contract: body armour and the place's defence apart, pierce only against the body, `D` never
below 0, press on harm, tiredness on time only (§3.4). Engagement places by direction (§3.4).
Rotation only to a ready man, with the place open while they change (§3.3). A command score apart
from the combat score (§3.6). The ground score as a weighted sum in which distance only costs
(§3.7). Battles merge only when the fights touch, and split when they drift apart (§3). The lab:
tick-rate independence, group continuity, `back` round trips, separate fights not merging, the
three-clans-and-wolves case, the blow contract, and break causes (§7). *Not taken*: a random
stream per battle (§10).

**Sixth review** (taken): the battle's end checks every pair of hostile sides, and `hostile()`
is symmetric by definition and tested, so a merge can hold two sides that never fight each other
(§3). A split battle keeps `t0`, takes its own `at0` and keeps the log up to the split (§3). The
rear guard is at least 2 out of a group of at least 4, is exempt from the `min_group` merge while
it holds, and **returns** to its parent without averaging, only to a formed or withdrawing
parent, waiting at the anchor when the parent is broken (§3.5, §3.9). The ground score's `walk`
rules out places we would not reach `arrive_margin` ahead of the band, so it never divides by
zero, and the weights are non-negative (§3.7). `broke_why` is computed from a saved list of the
losses actually paid, held-over losses keeping their cause (§3.9).

**Seventh review** (taken): withdrawal has two objectives, `reposition` (re-form at the anchor and
fight on) and `leave` (disengage: out of the battle after `disengage_secs` clear of every hostile,
guarded by `rejoin_guard` against being pulled back in by anyone but an attacker) (§3.5, §3.9).
Resolve is battle-local, and a split gives each part the history so far (§3, §3.2). A
commander's death is one shock to the group they led, replacing the leader shock (§3.2). Without
a commander, no new rule: groups break and rally by the ordinary ones, with no coordinated
withdrawal or reserve (§3.2). Determinism and tick robustness are two tests, the second
statistical, with why `dt`-scaled rates are necessary but not enough (§3.9, §7.2). Terms and
factors that need a later phase are absent, not zero, with a table of which is in which phase
(§3.1). The press predicate: at least `press_n` other bodies within `press_r` (§3.4). Invariants,
balance targets and diagnostics told apart (§7.1). A narrow interface: only `battle.gd` changes
battle state, outside callers go through typed inputs, and presentation, chronicle and the
storyteller only read (§3). Phase 1 starts with a vertical slice (§9); line formation stays the
first piece of phase 2, because it brings slots.

## 12. Build notes: phase 1

What was built: the battle of sides and persistent groups; joins, the membership rules (join,
fold-in below `min_group`), battle merging when fights touch; cohesion from the phase-1 terms;
group morale with its cap, shocks, causes list and `broke_why`; nerve, `back`, `routed`;
breaking, rallying with rising thresholds, `gone`; resolve computed from the counters, the `leave`
withdrawal with disengaging and `rejoin_guard`; commanders (the War Chief, a band's `leader`, set
by `rivals.launch_raid()`), group leaders by command score, succession; the log, the moments in the
chronicle, the signals, `summary()`; the lab and its bench; `test_battle_rules`,
`test_battle_model`. Not built yet in phase 1: the tide bar on screen, splitting a group over
`group_max` once formed, culture start bonuses, the dark.

**What the lab made us change**, each because a matchup showed the design wrong at this game's
lethality (a fight of six a side is over in seconds, faster than morale moved):

| Change | Why (what the lab showed) |
|---|---|
| `max_on_one` (2) brought forward from phase 2, as a plain cap | without it everyone piled on one foe, and a side one or two up annihilated the other in 9 s with no losses |
| a pursuit limit (`pursuit.pursue_r`, 300) brought forward from phase 4, and the routed run at `rout_speed` with their wounds not slowing them | a broken side was run down to the last man: routs ended in wipe-outs, never escapes |
| a death costs `fall_share` / the group's size, not a flat 0.06 | a band of five was dead before it broke |
| `fall_back_below` 0.2, not 0.35; a new loss `spent` (fewer than half still fighting) | at 0.3 nearly everyone ended stepped back and fights stalled for a minute with nobody fighting |
| a group leader's death is a shock only after they have led `lead_secs` (8) | a leaderless band broke on its first death, because whoever happened to lead it fell first |
| the winner is the side whose resolve is higher by `win_margin`, not who is on their feet last | a side that lost one man to the other's four "lost" because its people had stepped back at the end |
| a clan's anchor is `anchor_dist` (400) on its way home, not its village | routed warriors ran all the way home and the rallied group stood empty |
| a fighter who steps back holds the spot they stepped to | a lone fighter stepped back from their own centre for ever |
| our people take the nearest foe with room twice a second (`retarget_gain`), as warriors pick their prey every tick | sticky targets against greedy ones made the "even" fight one-sided |
| a warrior that steps into reach strikes in the same tick (sim.gd) | it could move or strike in a tick, never both, and so lost a blow for every step it closed |

**What the lab measures now** (`tools/battle_lab.gd`, 40 seeds, dt 0.05):

| Matchup | Won / lost / neither | Length | Dead ours / theirs | Notes |
|---|---|---|---|---|
| even 6 v 6 | 70 / 15 / 15 % | 40 s | 1.8 / 2.5 | most fights turn on breaks (`losses`, `spent`), not wipe-outs |
| led 6 v 6, both commanded | 75 / 15 / 10 % | 41 s | 1.8 / 2.9 | the commander's fall breaks a side in a quarter of the breaks |
| strong 8 v 5 | 100 / 0 / 0 % | 38 s | 0.2 / 4.1 | |
| weak 5 v 8 | 0 / 100 / 0 % | 25 s | 4.1 / 1.2 | we break and run; most still die (below) |
| split 10 v 10 in two groups each, theirs on one | 60 / 14 / 26 % | 40 s | 2.3 / 4.4 | one group broke while the other held in **every** fight |

No invariant was breached in any of them.

**Open findings**, for phase 2:

- *The "even" fight is not even* (70/15). Deaths are equal; their side breaks more (1.7 breaks a
  fight to our 1.1). Our people approach a foe round its flanks (hunt.gd's ring) while warriors
  walk straight at their prey, so warriors are struck from more sides, and cohesion counts that.
  It is the two sides' different fighting code, not the battle rules; phase 2's slots lay both
  sides out by the same code.
- *Tick robustness fails, and it is the old fight code*: with the battle off entirely, our dead
  in the same fights are 3.2 at dt 0.025 and 1.65 at dt 0.1. The game runs at 0.05 always; the
  shared melee loop (move, then strike when in reach, timers per tick) needs a look before this
  test can pass.
- *Outnumbered, we still lose most of our people* (4.1 of 5): wounded people walk slower, and
  routs start only after two or three deaths. Phase 2's places round a foe and rotation should
  keep the hurt out of the press.


## 13. Build notes: phase 2

What was built: inside a battle every melee fighter, ours and theirs, is moved and strikes by one
piece of code (`battle.gd _fight`), so the two sides no longer fight by different rules. Groups
take a formation (`formation_rules`: from the second age with a commander, a line; else a swarm;
`force` for a test, the lab or a game master); a line advances its front to contact, gives ground
when ragged and pressed, and gives its fighters slots (the hardiest and the rested in front,
spears behind), re-given when membership, the front or fatigue calls for it (rotation). Places
round a foe by direction (closed by a friend of the foe on that side, `max_on_one` at most; a
spear strikes past a friend). The blow contract (`harm()`: body and place defence apart, pierce
on the body only, press in a crush, flanking against the struck group's facing, the free blow).
Weapons' `pierce`, `stagger`, `press`, `brace` (weapons.json); clan warriors carry the weapon of
their clan's age (`clan_weapons`) and strike every `blow_secs`. Stamina and its floor; the gap and
tired cohesion terms. Clans at war with each other (`battle.wars`, used by the lab's mirror
fights). `test_battle_melee`.

**What the lab made us change:**

| Change | Why |
|---|---|
| blows are struck together: after everyone has moved, every fighter with a foe in reach and a blow ready strikes, all harms worked out first, then dealt (`_resolve_strikes`) | whoever acted later in a tick won: with the order of two identical bands swapped, the winner swapped (77 % to the later side) |
| wounds cost a group morale (`morale.wounds`), not only deaths | a band was cut up and died before it broke: morale moved only when men fell, all at once at the end |
| a battle ends after `over_secs` with no two fighters still fighting near each other; winners with nobody to strike go back to hold the field (`hold_r`) | winners stood beside the losers' rally point for ever: nobody could rally and nobody could end it |
| once no blow has landed for `stall_secs`, only sides within `engage_r` keep a battle going | a wolf pack rallied ~300 paces off (beyond `engage_r`, inside `leave_r`): its leader kept to a centre held by a wolf stepped back, our two stood with nobody to strike, and the battle held all four for minutes while people walked past |
| a group's first facing is no turn | one band arrived 180° "turned" and ragged from its first second |
| each fighter's own `fighter.grit` (±0.1 on their nerve, rolled at joining) | every seed was the same fight: a tiny edge, amplified by the chain morale → nerve → stepping back → spent → break, decided it 100 % of the time |
| a fighter in reach stands and strikes rather than walking to its exact place | a spear kept stepping to its full reach and a club could never close: they circled for ever |

**The lab now** (40 seeds, dt 0.05). *Mirror fights* are two clans' bands alike through the same
code, so they measure the battle rules alone:

| Mirror matchup | A won / B won / neither | Reads |
|---|---|---|
| even 6 v 6 | 47 / 45 / 8 % | a coin, as it should be |
| line v line | 37 / 33 / 30 % | |
| A line v B swarm | 70 / 20 / 10 % | the line wins, whichever side has it |
| A swarm v B line | 2 / 75 / 23 % | |
| B tired (stamina 0.3 at first blow) | 90 / 5 / 5 % | fatigue counts |
| 8 v 5 | 100 / 0 / 0 % | |
| 8 v a line of 6, head-on | 97 / 0 / 3 % | |
| 8 v a line of 6, half from the side | 75 / 10 / 15 % | a split attack is beaten in detail: the side group arrives alone. This does **not** test the design's "flanked breaks sooner"; that needs the attackers to arrive together (phase 3's tactics) |

*Our people against raiders* (the game's own fighters; ours carry crits, traits, healing):
even 80 / 12 %; outnumbered 5 v 8, 0 / 97 % with 4 of 5 of ours dead; ours in a swarm against
their line 50 / 40 %; two groups a side 77 / 7 %.

Tick robustness (mirror even): dt 0.025 and 0.05 agree within noise (40/42 and 47/45); at 0.1 the
order of movement shows again (25/67), since a step is twice as long. The game runs at 0.05.

**Open findings**, for phase 3:

- *Outnumbered, a broken group rallies and walks back into a fight it cannot win*, and dies (3
  breaks a fight, 4 of 5 dead). Whether to go back in is a commander's decision: phase 3's tactics
  (and `refuse_below`).
- *Mismatched fights still end in wipe-outs* (8 v 5: 4.8 of 5 dead in mirror fights): the losers
  break, but the pursuit within `pursue_r` catches the hurt. Phase 4's pursuit and rear guard.
- *Few deaths between lines* (0.1-0.6 a fight): the badly hurt step behind the second rank and
  are not reached. That is how a line is meant to work; the wounded (phase 6) will give them a
  fate.

## 14. Build notes: phase 3

What was built: commanders that think (every `think_secs`, shorter for a better one, and at
once when a group breaks or a reserve arrives) and give each group the first tactic rule
(`battle.json tactics`) whose conditions hold; orders that arrive `order_delay` later (none within
`voice_r`). The verbs: `fight`, `commit` (a reserve thrown in), `hold` (stand at a post),
`stand_off` (a rallied group held at the anchor, out of a fight it is losing), `flank` (round to
the foe's side). Reserves (`add_reserve`; our War Chief's reserve at the stores joins a battle
nearby). The War Chief's line holds its muster post inside a battle (it no longer runs out at the
band). A game master's `battle.order()`. Commanders lead from the second rank of a line and keep to
the middle of a crowd. The ground: no place round a foe stands in deep water; a line lays its
slots only on walkable ground; **bodies take room** (no place where another fighter stands or has
taken one, `body_r`) and **a line is a wall of bodies** (no place reached through the foe's own
side: `_screened`), which is what makes a ford a chokepoint and a line something to be gone
round. Woods cap cohesion; the dark costs the side that did not choose it. The War Chief will not
meet a band worth much more in the open (`refuse_below`: the line holds at home) and holds the
mouth of a ford on the band's way when the line can be there first (`warfare.gd _ford_post`).
Battles that drift into two fights split. `test_battle_command` (three sides with no blow on an
ally, splitting, orders, screening, water).

**What the lab made us change:**

| Change | Why |
|---|---|
| the War Chief's line holds its post in the battle (`hold`, post = its muster place) | the line charged out of the ford at the band the moment it came near, and the ford counted for nothing |
| the line stands in the ford's mouth, not on the bank beyond (`ground.mouth`) | on the bank, the band came out of the ford onto land and spread round the line |
| bodies take room, and a line screens the places behind it | people walk through each other: the band went through the gaps of the line and struck from behind; and two attackers crowded each man of ours |
| a commander thinks at once on news (a break, a reserve), every 2-6 s otherwise | at 4-10 s a decision came after the fight it was for was over |
| the odds count only groups in the fight | a reserve counted as already fighting, so it was never thrown in |
| a commander leads from the second rank / the middle | commanders died in the front rank and their fall cost more than their leading gave |

**The lab now** (40 seeds, dt 0.05):

| Matchup | Won / lost / neither | Dead ours / theirs | Reads |
|---|---|---|---|
| 4 holding a ford's mouth v 8 | 35 / 57 / 8 % | 0.8 / 1.05 | the ford works: the band waits its turn in the water |
| the same 4 holding in the open v 8 | 0 / 100 / 0 % | 2.6 / 0.4 | |
| 6 + a reserve of 3 held, thrown in on the rules, v 9 | 2 / 92 / 6 % | 3.3 / 1.25 | at this scale holding back when already outnumbered is a mistake: the line breaks in ~7 s, before a reserve 160 off can arrive. The design's expectation (§7.2) does not hold here |
| 6 + 3 thrown in at once v 9 | 40 / 50 / 10 % | 1.9 / 2.0 | |
| outnumbered 5 v 8 with a War Chief | 5 / 90 / 5 % | 3.25 / 1.05 | against 3.0 / 0.65 without: the commander's band takes more of the enemy with it, but still loses |
| mirror, one band commanded (swarms) | 32 / 47 / 21 % | | against 47 / 40 with none: a commander does not yet win a swarm fight |

**Open findings**, for phase 4 and after — now tracked as lab rows (2026-12-06, 40
seeds each; the rows named are in `tools/battle_lab.gd MATCHUPS`, so they are measured
on every run, not remembered):

- *A commander does not yet pay in a fight between crowds* (`m_cmd` against `m_even`):
  their aura and steadier cohesion do not
  outweigh the shock of their fall and the groups they hold back. Their tactics matter where there is
  something to choose: lines, reserves, ground. The value of leading is worth a lab of its own
  in phase 5 with the player's orders.
  | Row | Won / lost | Breaks | Reads |
  |---|---|---|---|
  | `m_even` (no commander) | 45 / 53 % | 2.4 | |
  | `m_cmd` (our chief, crowds) | 35 / 63 % | 2.5 | a chief is worth −10 % in a crowd fight today |
- *A held reserve only helps when there is time*: in fights that turn in seconds, a reserve
  must already be close. Its value should show in longer fights (lines, phase 4's charge and
  missiles).
- *Fights between crowds are fast and bloody for the side that breaks*: the pursuit and the
  rear guard (phase 4).
- *Mirror line-vs-line leans by the order of sides* (`m_lines` against `m_even_swap`, both
  tracked rows): swapping which side plays "ours" moves the lean (28/48 for `m_lines`,
  38/60 for `m_even_swap` against `m_even`'s 45/53), so the lean is the order of sides,
  not the rule.
## 15. Build notes: phase 4

What was built: **the charge** (one who covers the last `charge_r` to its foe at speed, in a group
of `charge_min` cohesion: first blow ×`mult`, the foe rocked `stagger_secs`) and **the set spear**
(a bracing weapon in a line, still for `set_secs`, the charger in front: the charge is turned
round, the spear strikes first and out of turn ×`set_mult`, the charger reels; the moment
"spears_hold"). **Missiles in a battle** (`_missile`: a sling or bow stands `missile_gap` behind
its group, shoots the nearest foe within range that stands clear of everyone of its own side,
`clear_r`, through hunt.gd's archery). **The rear guard** (a side leaving in order leaves the
hardiest `rear_share` of each group of `rear_min` or more behind, a group of its own holding for
`rear_secs` and then following; `battle.order(…, "leave")`). **Duels** (from `duel.when`: a
champion's challenge, answered or refused; the lines of both sides stand and watch; the winner's
side takes heart and the loser's loses it as a shock; ended by time, a third side or an order).
**Last stands** (alone among `last_stand.foes` foes: ×`atk`, never stepping back or running while
foes are near). `test_battle_dynamics`.

Not built from the phase: the era-3 ambush at the staging point, the volley on command, missiles'
`cover` among trees, the "let them go" order (pursuit is still limited only by `pursue_r`), and
the `hedge` formation (a line of spears braces as it stands).

**The lab** (40 seeds, mirror fights, dt 0.05):

| Matchup | Won / lost / neither | Dead ours / theirs | Reads |
|---|---|---|---|
| A's spears in a line, holding, v B's clubs in a crowd | 52 / 32 / 16 % | 0.85 / 1.15 | |
| A's clubs in a line, holding, v the same | 40 / 50 / 10 % | 1.4 / 0.95 | the spear (reach, pierce) is worth it |
| A's spears in a line, advancing, v the same | 67 / 25 / 8 % | 0.65 / 1.4 | better than holding: the crowd seldom charges, so bracing seldom comes into it (8 set-spear moments in 40 fights) |
| A (8) ordered to leave at 5 s, with rear guards | 35 / 50 / 15 % | 0.6 / 1.8 | the rear guard kills more and loses more than leaving without one (0.3 / 1.05): it is a sacrifice, as it should be, not a free escape |
| duels (era 2, 6 v 6 crowds) | | | a challenge in 2 fights of 5, two in five refused; the duel's winner's side won the battle in every fight seen |

**Findings:**

- *Charges are rare between crowds*, because a crowd that runs loses cohesion below `charge_min`
  (the `moving` pressure). Only a line, in good order, charges as one. That is the design's own
  logic; the set spear's worth will show against a charging line (an era-2 band in line: phase 5's
  lab, with the player's orders to charge).
- *Last stands were more than one a fight* when we were outnumbered (alone among two foes is
  common); `last_stand.foes` is 3 so that it stays a named, rare moment.
- *A duel decides the battle it opens* (the morale it swings is a shock). Whether that is too
  strong is a tuning question for phase 5's dials (`duel.win`).

## 16. Build notes: phase 5

What was built:
- **The dials** (`battle.dials`, `set_dials`, `preset`; battle.json `dials`): lethality on every
  blow; grit on every morale loss but the shocks, the break and rally thresholds, the wavering
  point and the rally's recovery; pace on blow times, staggers, commanders' thinking and order
  delays and stamina's recovery. Presets normal, skirmish, heroic, brutal. Story actions
  `battle_dials`, `battle_preset`, `battle_order` for a game master or a scenario.
- **The player's orders** in the emergency bar (emergency.json, verb `battle`): Hold the line,
  Charge!, Draw back, Send the reserve (only a reserve goes in), Leave the field; shown only while
  a battle of ours is near (`battle.order_ours`).
- **What the screen shows, read only:** the tide bar over the battle of ours nearest the view
  (the battle's time and chapter, each side's standing morale and numbers, a mark per group);
  each line's front as a stroke, dashed as it frays; banners over commanders and group leaders;
  dust where blows land; the moments' horns and drums (audio.json `on_battle`); the hit-stop
  (main.gd: a moment that turns the fight, on screen, slows the frame time for a breath, at most
  one every 8 s, never above 2x or in the fast night; off screen it is an alert to click).
- **The chapters** of a battle (approach, skirmish, clash, breaking, pursuit, regrouping),
  recorded, and **the aftermath** told in the chronicle and a toast: how long, the chapters, each
  side's fallen, what turned it, who of ours fell.
- `--demo=battle` for screenshots. `test_battle_show`, `test_battle_dials` (in mirror fights:
  lethality 2 against 0.5, 14 dead against 3; pace 2 against 0.5, 48 s against 67 s).

Not built from the phase: the battle music layer that follows the fight's intensity (the
moments have their horns and drums, the music does not change), the scar of a field on the
ground, and the dials on the New Game screen (they are a story action and an API).

**Seen on screen** (`--demo=battle`): the tide bar, banners, popups, and the chronicle telling
the fight (the challenge, the duel won, the leader falling, the break) read well. Two fixes from
it: a duellist counted as cut off while the watchers stood back, and made a last stand in the
middle of the duel; a clan's name ("The …") came after "against the".

**Open findings**, for phase 6 and after:
- ~~*Lines become a knot at contact*~~: resolved, §19 (a line strikes from its slots).
- *The labels of a crowd overlap* (the names over every warrior): the world view's own labels,
  older than the battle; worth thinning in a fight.

## 17. Build notes: phase 6

What was built:
- **The wounded and the rescue** (`wounds`, behind its switch: off by default, on with the
  `skirmish` and `heroic` presets or `battle.set_wounds()`): one brought below `down_below` goes
  down instead of dying (`went_down`, hooked into `sim.hurt_unit`, `damage_pred`,
  `blow_clan_on_clan`); nobody goes for the downed; the nearest of their side out of the press
  (kin and friends first) carries them to the anchor, where they are out of the battle alive (the
  moment "rescue"); left alone they bleed out after `bleed_secs`; when the battle ends, the downed
  of the side that lost the field are finished with `finish_chance` and the rest are collected.
- **Wolf packs fought as battles**: a pack is the side `beasts:wolf`, hostile to everyone, led by
  its biggest wolf (`command.size`), fighting as a crowd with a bite (`beasts.wolf`), with no
  tactics, no duels and no last stands; it fights while it hunts someone or is struck, and breaks
  and runs for the wilds by morale. Outside a battle, wolves still pick off stragglers by
  `_wolf_target` and give up after `raid_t`.
- `test_battle_wounds_and_packs`.

**The lab:**

| Matchup | Won / lost | Dead ours / theirs | Reads |
|---|---|---|---|
| mirror 6 v 6, wounded on | 45 / 45 % | 0.75 / 0.85 | against 1.2 / 1.35 off; a rescue in one fight of two |
| ours 5 v 8, wounded on | 0 / 100 % | 2.0 / 0 | against 3.1 / 0.8 off: the outnumbered lose fewer |
| ours 4 v 4 wolves, as a battle | 100 / 0 % | 0 / 3.5 | the pack holds until it breaks, so more wolves die |
| the same, the old rules (battle off) | | 0 / 0.55 | the old wolves fled one by one at 20% health |

**What was tried and taken back: lines that keep their shape.** A fighter in a line held to its
slot (striking from it, a step out at most) so that the fronts stay two lines in the clash, as
phase 5's screenshots wanted. In the lab such a line lost badly: against a crowd it won 12 % (it
had won ~57 %), and four holding a ford won 17 % (35 % before): a line that cannot step out to the
foe at its side is cut down by a crowd that picks its angle. A 30-unit step brought it back to
about even, but at that distance the lines meet in a knot anyway. Under these rules a line must
be free to step to its foe to be worth anything, so the fronts still merge on screen. What would
let a line hold its shape and still win is a real reason for it (the neighbour's shield, a
penalty for one who leaves their file): not built.

**What remains of the special cases** (§6 hoped to delete them):
- `defense.flee_below` (people) and a clan warrior's retreat at 20% health still apply **outside**
  a battle; inside one, stepping back and breaking replace them. They stay because not every fight
  is a battle (one who never comes within a foe's reach).
- warfare.json `break_at` applies only to a band none of whose warriors is in a battle.
- the wolves' give-up timer (`raid_t`) runs only outside a battle.
- ~~the tiger is still fought by hunt.gd~~: folded in since, see §18.

**Balance:** the canary (`metrics.gd --runs=2 --days=8 --policies=steward,feaster --baseline=...`)
flags 6 metrics moved, as it did on main before the battle work (the baseline was already out of
date); among them the feaster's deaths 1.5 → 0 and killed 1 → 0. The baseline is not rewritten
here.

## 18. Build notes: the saber-tooth

**The split.** hunt.gd keeps the approach, battle.gd the fight, as warfare.gd and battle.gd split
a raid: a band sent against a saber-tooth still musters at its rally point and charges together,
and nobody takes one on alone unless a match for it (hunt.gd's `can_solo`, `alone`, the calls for
help). Once the band closes with it, the fight is a battle: the tiger is a side of its own
(`beasts:tiger`, hostile to everyone, `fighters.predator_kinds`), struck from places round it,
flanked against its facing, stepping back and breaking by its nerve, and so are the people (the
battle's fall-back, not hunt.json's). Two questions from battle.gd to hunt.gd keep the approach
hunt.gd's: `hunt.mustering(u)` (in a band that has not yet charged: no battle before the charge,
unless struck) and `hunt.would_flee(u, p)` (struck while alone and no match for it: runs to the
others, joins no battle). hunt.gd's ring, flanking bonus and fall-back still move one who is not
in a battle (out of `engage_r`).

**The ring.** At most `max_on_one` (2) set on one foe, right for people; a beast has its own
`beasts.<kind>.max_on` (tiger 6), and bodies still take room round it, so about four strike at
once. A sling or bow may shoot a foe only clear of its own side (`line.clear_r`); a beast's own
`clear_r` (tiger 0) lets a shot land in a beast ringed by our people, as hunt.gd's archery did.

**Fixed on the way:** `line.missile_gap` and `line.clear_r` (phase 4's missiles) were never put
in battle.json, so a sling or bow inside any battle stopped with a script error; no test had an
archer in a battle. test_band_hunt now has one.

**The lab** (one saber-tooth, the game's own, against people of 46 health, 40 fights each):

| Matchup | Tiger killed | Ours dead | Length | Reads |
|---|---|---|---|---|
| 2 v tiger, the old rules | 0 % | 0 | 5 s | it fled at 20 % health, every time |
| 2 v tiger, as a battle | 40 % | 0 | 28 s | it steps back hurt and breaks; caught or gone |
| 3 v tiger, the old rules | 0 % | 0 | 4 s | |
| 3 v tiger, as a battle | 80 % | 0 | 19 s | |
| 5 v tiger, as a battle | 60 % | 0 | 24 s | crowded round it; it slips away more often |

Under the old rule the saber-tooth always escaped a band (a Master of the Hunt needed it to be
killed before it fled); now it is brought down more often than not, and the fight lasts long
enough to watch. Nobody of ours died in either: the tiger's 8 attack against bands of 2 or more is
not a killer. Whether it should be is a balance question (`Predator` defaults, events.json), not
the battle's.


**The stalk** (before any battle: hunt.gd `stalk`, config/hunt.json `stalk`). A saber-tooth now
hunts people as a stalker: someone alone, unseen until it springs, letting them be when others
are near, slinking off from a crowd, home after a kill; struck, it fights by the plain rules and
a band's hunt is a battle as above. In 20 seeded games of 12 days (`metrics.gd --runs=10
--policies=steward,feaster`), deaths by a saber-tooth went from 2 to 12 (0.1 to 0.6 a game; the
old tiger went for anyone within 280, groups included, and fled at 20 % health once help came,
so it seldom killed). Being sated after a kill did not change the count: the kills are of
different tigers or days. How deadly it should be is open; the knobs are `alone_r`, `crowd`,
`pounce_mult`, the tiger's own numbers, and the lookouts that give it away.

**The hold** (`stalk.pin`): a lone victim could stand and trade blows with the tiger nearly
evenly (it lost ~5 health a blow to their ~6), so one helper tipped it and the tiger died: in 20
staged springs on someone alone it killed 1. Now, with nobody within `pin_r` (45) of it, it
holds them down (they neither run nor strike, and neither joins a battle) and bites ×`pin_mult`
(3): alone with nobody coming they die in 2-5 s, every time; 11 of 17 springs killed, the other
6 were reached by someone within ~4 s. Over the same 20 games of 12 days, deaths by a saber-tooth
went from 12 to 30 (0.6 to 1.5 a game). The knobs: `pin_mult`, `pin_r`, and `sated_secs` (180,
two game days: how soon it hunts again after a kill).

## 19. Build notes: a line strikes from its slots

The knot of §16 came from the line's pick and walk: a fighter in a line went for any foe within
its reach + `slack` (40) of its slot and walked to a place round it like anyone in a crowd, so at
contact the fronts melted into one scrum. Now (`line.step_out`, `line.wheel_r`):
- **A line man strikes from his slot.** He goes for a foe within reach + `step_out` (14), less a
  small margin, of his slot (what he can strike from a step out of it), and steps at most
  `step_out` from the slot toward it.
- **The idle help.** One with no foe before his slot while his group fights (tactic fight or
  commit) goes to the nearest foe within `wheel_r` (80) of his slot as in a crowd: in the front
  rank any (he helps along the front where the enemy has massed), in a rank behind only one beyond
  reach of every front slot (coming round an end); the rest wait their turn and step up by the
  rotation. Without this a club line lost to a crowd (it fought with fewer hands where the crowd
  massed): line v crowd fell from 48 % won to 20 %.
- **Beasts are met as a crowd** (`formation_rules` `against: "beasts"`): a band rings a
  saber-tooth and a pack comes from every side, whatever the age.

The lab, 40 fights each (*off-slot*: the share of line fighters with a foe standing more than
`file_w` from their slot, a new column of the bench):

| Matchup | Before: won / lost, off-slot | After |
|---|---|---|
| ours line v clan swarm (`line`) | 75 / 18 %, 61 % | 78 / 10 %, 43 % |
| ours swarm v clan line (`swarm`) | 70 / 20 %, 56 % | 73 / 23 %, 38 % |
| both lines (`lines`) | 98 / 0 %, 28 % | 80 / 18 %, 26 % |
| mirror, line v swarm (`m_line`) | 48 / 48 %, 52 % | 38 / 53 %, 30 % |
| mirror, swarm v line (`m_swarm`) | 30 / 50 %, 55 % | 35 / 50 %, 37 % |
| mirror, both lines (`m_lines`) | 78 / 10 %, 36 % | 23 / 48 %, 16 % |
| spears moving (`m_spears_move`) | 68 / 25 %, 39 % | 73 / 23 %, 17 % |
| spears set (`m_braced`) | 53 / 33 %, 44 % | 55 / 23 %, 17 % |
| 4 holding a ford v 8 (`ford_hold`) | 35 / 55 %, 76 % | 13 / 78 %, 8 % |
| 4 holding in the open v 8 (`open_hold`) | 0 / 100 %, 64 % | 0 / 100 %, 7 % |

A test (`test_battle_model`) checks two lines keep their slots (under 15 % off; 2 % in its fight).
Off-slot that remains is mostly the idle helping. Reads: a line still holds its own against a
crowd, spears gain the most from keeping their line, and fights between lines are longer and
less deadly until one breaks. The ford's defenders win less (13 % against 35 %): before, three in
four of them had left their line and fought as a crowd in the water; now they hold the bank
in a line, which still beats the same four in the open (dead 1.5 against 2.9). Mirror fights
between two lines lean to one side (78/10 before, 23/48 after, from 40 seeds each): that lean
was there before and is the order of sides, not the rule; it is worth a look with `m_even_swap`.
