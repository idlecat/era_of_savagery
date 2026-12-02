# Battle: dynamic, watchable, tunable

Status: design, not built (third revision, after two outside reviews; §11 records what each
review changed and what it did not). Builds on `warfare.gd` (the operation before contact:
muster, scout, feint, strike), `hunt.gd` (band tactics against beasts), `threat.gd` (who is
worth what), `arms.gd` (weapons) and `crisis.gd` (the Chieftain's orders). This doc is about
what happens **after contact**: the fight itself.

## 1. What a fight is today, and why it is dull to watch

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
          groups: [ids], reserve: [group ids], resolve, n0, fallen, broken, anchor}
Group    {id, side, members: [ids], leader_id, formation, front: {at, n}, cohesion, morale,
          tactic, state (formed | broken | withdrawing), rallies}
fighter  state kept in the battle (not on the entity): in | back | routed; stamina; slot
```

- **Battle**: when fighters of two hostile sides come within `engage_r` of each other, a
  battle forms (`battle.gd`, `sim.battle`: plain dicts in a list, like `war.bands`, so they
  are saved). It ends when only one side, or only allies, has fighters within `leave_r`.
- **Side**: everyone fighting for one coalition. `sides` is a **list**, not a fixed pair:
  most battles have two, and a third (a clan arriving to fight both, a wolf pack drawn to the
  noise) is just one more entry. Each side has its commander (§3.6) and doctrine.
- **Group**: the unit of formation, cohesion and local morale. A side is cut into groups of at
  most `group_max` (8) by where its fighters stand (nearest group front, then split along the
  front when it grows past the size). A band of 6 is **one group**, the old "side" exactly. A
  War Chief's 8 and a reserve of 3 are two groups. A 15-man coalition raid is two or three
  groups, each with a left, centre or right. Each group has a leader (the side commander for
  the group they stand in, otherwise its best fighter by `threat.score`).
- **Fighter**: one of three states, kept in the battle:
  - `in`: in their group, at their slot.
  - `back`: stepped out of reach a while, hurt (`fall_back_below`) or wavering (nerve, §3.2).
    They are still in the group, count as neither fallen nor routed, and **nothing triggers on
    `back`**.
  - `routed`: running, and only ever because **their group broke**. No one fighter routs alone.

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
no two **hostile** sides both have fighters within `leave_r`.

**Merging.** Two battles merge when they come within `merge_r` of each other and **share a side**
(the same coalition in both, which is nearly always `ours`). Sides are then joined by coalition,
and a side found only in one battle comes along as it is. Two battles with no side in common
(two clans fighting each other next to a fight of ours with wolves) stay apart even when they
overlap, and a fighter belongs to the first battle that took them. When sides join, **their
groups are kept as they are**, each with its own leader, cohesion and morale, so two allied
bands never lose their command. The side's commander is the better of
the two by command (§3.6), and the other becomes a group leader. `n0` and `fallen` are summed,
`t0`/`at0` are the older battle's, and the logs are joined in time order. Since morale lives in
groups (§3.2), nothing is averaged: a group at 0.9 and a group at 0.2 stay what they are.

**Counting.** `n0` is everyone who has **ever** fought for the side, late joiners included,
so `fallen / n0` stays a share of those who fought.

**Cost.** Groups are re-cut and fronts updated every `group_secs` (0.5); commanders decide every
`think_secs` (§3.6); blows are resolved per tick as now. Only fighters in a battle pay, and they
find each other through `units_near` and the group lists. Outside a battle, the old rules run
unchanged.

### 3.1 Cohesion: the group as a fighting thing

**Cohesion** (0..1, per group) is how well a group holds its shape and covers its own: the
neighbour's shield, the man behind stepping up, a front with no gaps. It is **not a second
health bar**: it is worked out from what the group's position and state are, and eased toward
that (`cohesion_ease`) so it moves visibly rather than jumping.

Its target is 1 minus the sum of what is wrong now (numbers in `battle.json cohesion`):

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
- the group's leader alive within `aura_r` (ease ×`led_ease`);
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
| its group leader falls | −0.15 (a shock) | the side commander falling is −0.30, a shock, for the group they led and −0.10 for every other group of the side |
| a champion of the enemy kills a member | −0.08 extra | |
| a flanking blow on a member | −0.02 | (already reduced by cohesion, §3.1) |
| locally outnumbered 2:1 (enemies vs members within `local_r`) for `outnumber_secs` | −0.01 a second | |
| **a neighbouring group** (same side, within `neighbour_r`) **breaks** | −0.10, and its flank is now open (the `sides` term in cohesion) | the cascade travels along the line, through **exposure**, not by decree |
| reinforcement takes empty slots | +0.05 a slot filled, at most +0.2 | follows from the restored cohesion, it is not a gift |
| leader alive within `aura_r` | +0.01 a second, up to `aura_cap` | |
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

**Side resolve** is the side's will to stay in the fight at all. It starts at `resolve_start` and
falls by `resolve_per_break` (0.25) for each group of it that breaks (more for the commander's
own), by `resolve_loss` × the share fallen, and **by every rally**: a group that rallies and
breaks again costs the side resolve again. When resolve falls below `give_up` (0.2), the side's
commander orders a general withdrawal (§3.5) of everyone still formed. Without a commander, each
group simply breaks as it reaches its own end. Resolve is where "they broke twice at the wall and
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
- **Rotation**: a front-ranker below `fall_back_below` goes `back` and the second rank steps up.
- **Frontage** is the group's width, set by its members and formation, and capped by the
  **ground** (§3.7). That is what makes a ford a ford.

### 3.4 Blows: weapons, armour and the press

A blow stays **one formula**, the one every fight already uses (`rules.json combat`: attack ×
roll × `armor/(armor + def)`). What changes is that the **context** of the blow feeds it
through named factors, each from data, each with a reason:

```
harm = atk × roll × armor_mult(def − pierce) × reach_f × charge_f × flank_f × tired_f
def  = the target's DEF + cohesion × formation.def (+ wall, rally, bronze, as today)
```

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
- **The press**: in a crowd (enemies and friends packed within `press_r`) a long weapon is worth
  less and a short one is not. A hedge broken into is a hedge in trouble.
- **Engagement capacity** replaces the hard gang-up cap: the number who can strike one target
  at once is the **free places round it**, `floor(2π × reach / file_w)` minus the places taken by
  the target's own friends within `file_w` of it, at most `max_on_one` (3). A fighter in a line has
  one or two open places (their front); one alone has five or six. That is why a line protects
  and why being cut off kills. Fighters with no place take the nearest target with one within
  `retarget_r`, or stand in the second rank behind the thinnest part of their own front, and step
  in when a place opens. They never run past their own front alone.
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
- **The rear guard** is a group of its own: when a group of more than 2 withdraws, its
  `withdraw.rear_share` hardiest split off as a new group (formation `line`, tactic `hold`,
  facing the enemy), so it has its own cohesion and morale and the rules need nothing special
  for it. It holds for `withdraw.rear_secs` (6), then withdraws itself toward the same anchor,
  and it folds back into its parent group when within `rally.rally_r` of it. If the parent
  reaches the anchor first, the rear guard's hold ends at once. If the parent breaks, the rear
  guard is a neighbour that broke (§3.2): it may hold, withdraw or break by its own state. If
  the rear guard breaks, the parent takes the same neighbour loss and its flank toward the
  enemy is open.

A group's states and the only ways between them:

```
formed ──(tactic withdraw)──> withdrawing ──(at the anchor)──> formed
formed ──(morale < break_at)──> broken
withdrawing ──(morale < break_at, or cohesion < hold_min while pressed)──> broken
broken ──(rallied, §below)──> formed          broken ──(rally_max, anchor overrun, off the field)──> gone
```

A broken group never goes straight into a withdrawal: it must rally to `formed` first, and only
then can it be ordered back in good order.
- **The band leaving with its spoils** (warfare.gd `loot_home`) is a withdrawal.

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
- A group whose anchor is overrun never rallies, and every rally costs the side resolve (§3.2).

### 3.6 Command: who decides, and how well

Every side has a **commander**: our War Chief, the band's war leader (rivals spawns one, named,
`leader: true`, with a banner), the biggest wolf, the tiger itself.

**Succession.** When the commander falls, the shock hits (§3.2), and after `succession_secs` (4,
×2 without a War Chief office or a clan's leader), the best surviving group leader (command
score, below) takes command. Until then the side has no commander: groups keep their last tactic
and nobody commits the reserve. A fallen commander costs the fight **coordination for a while**,
not the fight outright.

**Command quality.** A commander's `command` score is their combat level and rank (ranks.gd), the
`warchief` career, and experience in battles won (a new `u.battles` count). It sets:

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
the gate if walled. The score is `frontage_ratio` (their frontage there over ours, capped at our
numbers) × the hearth/wall factor × the distance from the target. The best is taken. That is how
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
 "engage_r": 220, "leave_r": 420, "merge_r": 300, "group_max": 8, "group_secs": 0.5,
 "cohesion": {"ease": 0.5, "gap": 0.5, "moving": 0.3, "turning": 0.3, "sides": 0.25, "press_secs": 3,
  "penetrated": 0.1, "tired": 0.3, "thinned": 0.4, "settle_secs": 3, "led_ease": 1.5,
  "hold_min": 0.3, "give_ground": 8, "charge_min": 0.5, "loose_morale": 0.8},
 "morale": {"start": 0.7, "break_at": 0.25, "max_drop_s": 0.15, "shocks": ["leader_fall", "commander_fall", "duel"],
  "fall": 0.06, "leader_fall": 0.15, "commander_fall": 0.30, "commander_fall_other": 0.10,
  "champion_kill": 0.08, "flanked": 0.02, "local_r": 80, "outnumber": 0.01, "outnumber_secs": 3,
  "neighbour_break": 0.10, "neighbour_r": 160, "fill": 0.05, "fill_cap": 0.2,
  "aura": 0.01, "aura_r": 140, "aura_cap": 0.2, "hearth_morale": 0.7, "hearth_r": 300, "wall_morale": 0.6,
  "unplanned_dark": 0.1, "waver_below": 0.3, "hurt_nerve": 0.3, "free_blow": 1.5},
 "resolve": {"start": 1.0, "per_break": 0.25, "loss": 0.6, "give_up": 0.2},
 "rally": {"safe_r": 160, "safe_secs": 4, "regen": 0.04, "rally_at": 0.4, "rally_step": 0.15, "rally_max": 2, "rally_r": 80},
 "withdraw": {"speed": 0.5, "rear_share": 0.25, "rear_secs": 6},
 "formations": {"swarm": {...}, "line": {...}, "hedge": {...}, "ring": {...}, "screen": {...}},
 "line": {"file_w": 22, "rank_gap": 20, "missile_gap": 40, "clear_r": 20, "max_on_one": 3, "retarget_r": 60,
  "flank_deg": 60, "flank": 0.15, "fall_back_below": 0.35, "front_ease": 0.5, "reslot_d": 40, "reslot_deg": 25, "press_r": 12},
 "stagger": {"guard": 1.0},
 "charge": {"charge_r": 90, "charge_speed": 0.8, "mult": 1.5, "stagger_secs": 0.6,
  "set_still": 6, "set_secs": 1.0, "set_mult": 1.4},
 "stamina": {"per_blow": 0.08, "regen": 0.05, "rest_regen": 0.25, "rest_gap": 30, "slow_below": 0.3, "slow_cd": 1.4},
 "command": {"think_secs": [4, 10], "order_delay": [0.5, 3], "command_r": 300, "voice_r": 100, "succession_secs": 4, "refuse_below": 0.35},
 "tactics": [ ... ],
 "ground": {"ford_width": 60, "ford_slow": 0.6, "wood_slow": 0.8, "wood_cohesion": 0.6, "cover": 0.3},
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

### 7.1 Metric bands (`tools/metrics.gd`, make_it_fun.md style)

| Metric | Target band | Reads |
|---|---|---|
| battle length (s, game time) | 20–90 | too short: no story; too long: a grind |
| lead changes in a close battle | ≥ 1 in 40% | the tide turns sometimes |
| ended by a break or withdrawal (not annihilation) | 70–95% | morale, not attrition, decides |
| moments per battle | 2–6 | enough to retell, not noise |
| our dead per raid (era 2+, with a War Chief) | 0.5–2.5 | costly, not ruinous |
| upset rate (weaker side by `power()` wins) | 10–25% | swingy, not random |
| participation (share of fighters who struck at least once) | ≥ 70% | nobody stands about |
| rallies per battle | ≤ 1.5 on average, never > `rally_max` per group | battles end |
| a group broke while another of its side held | in 20–50% of battles with 2+ groups a side | flanks collapse on their own |
| casualties in the front rank vs the second | front > second | the line takes the blows |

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
| 2 | 6 in `line` vs 6 in `swarm` (same men) | the line keeps cohesion longer and wins more |
| 2 | 4 slings vs 4 clubs in bronze, and vs 4 in hide | slings do little against bronze, more against hide |
| 2 | 6 fresh vs 6 at 0.3 stamina | the fresh side wins clearly more |
| 2 | a group flanked vs the same group met head-on | the flanked group breaks sooner |
| 3 | 4 at a ford vs 8 attacking | the defenders win more often than the same 4 vs 8 in the open |
| 3 | 8 with a commander vs 8 without (tactics now) | the commanded side rotates and uses its reserve, and wins more than in phase 1 |
| 3 | 6 + a reserve of 3 vs 9 | committing the reserve when the enemy is committed beats committing it at once |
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

1. **The model.** Battle, sides (a list) with `hostile()`, groups (one group for a small side),
   fighter states; cohesion from the terms that need no slots (`moving`, `turning`, `sides`,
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
3. **Command and ground.** Command quality, tactic rules and the verbs, the reserve, cover-flank,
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
