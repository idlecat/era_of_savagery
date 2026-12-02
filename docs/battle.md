# Battle: dynamic, watchable, tunable

Status: design, not built. Builds on `warfare.gd` (the operation before contact: muster, scout,
feint, strike), `hunt.gd` (band tactics against beasts), `threat.gd` (who is worth what),
`arms.gd` (weapons) and `crisis.gd` (the Chieftain's orders). This doc is about what happens
**after contact**: the fight itself.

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

Per the project's principles (CLAUDE.md, `fundamental-rules`): **one rule for every
fighter**. Morale, lines and rout apply to our people, clan warriors and wolf packs alike. The
data picks the numbers, and the code holds a small set of verbs.

## 3. The core: a battle is an object with two sides

When fighters of two sides come within `engage_r` of each other, a **battle** forms
(`battle.gd`, `sim.battle`, a list of plain dicts like `war.bands`). Nearby battles merge, and a
battle ends when one side has no fighters within `leave_r`. A battle holds:

```
{id, at (centre), sides: {ours: S, theirs: S}, t0, front (a line: point + direction),
 log: [moments], lead_changes, intensity}
S = {who: [ids], morale: 0..1, leader_id, n0, fallen, routed, stance}
```

Everything below reads and writes this object, and nothing else in the sim needs to know a
battle exists. Outside a battle, the old rules run unchanged, so a lone wolf on a lone gatherer
stays what it is. Its cost is bounded: only fighters in a battle pay, and they find each other
through `units_near` and the side lists.

### 3.1 Morale: the tide (the biggest single win)

Each **side** has a morale (0..1), and each **fighter** has nerve (their temperament, health
and closeness to friends). A side breaks when its morale falls below `break_at`. This replaces
the fixed `break_at` share of losses in warfare.json, which becomes only a floor. When a side
breaks, its fighters rout: they run, and their pursuers get a free blow on the turned back.

Morale moves on events (all numbers in `config/battle.json morale`):

| Event | Default | Why it is there |
|---|---|---|
| a fighter of the side falls | −0.06 | attrition still matters |
| its **leader** falls | −0.30 | a single moment that turns the fight |
| a champion of the other side kills one of ours | −0.08 extra | heroes swing fights |
| flanked: struck from behind the front | −0.02 a blow | shape matters |
| locally outnumbered 2:1 for `outnumber_secs` | −0.01 a second | numbers press |
| a friend of the side routs within sight | −0.05 | panic spreads; routs cascade |
| fresh friends join (the reserve) | +0.10 a fighter, at most +0.25 | the reserve's arrival is a moment |
| leader alive and within `aura_r` | +0.01 a second, up to `aura_cap` | why leaders matter |
| defending the hearth (near our fire or stores) | ×0.7 losses | people fight harder at home |
| behind a wall, or at its gate | ×0.6 losses | the wall is worth more than DEF |
| culture `martial`, war dance blessed, a totem or banner | start +0.1 | data hooks: `inv.add("morale")` |
| night, for whichever side did not plan it | −0.1 at start | the dawn strike is a doctrine for a reason |

Nerve per fighter: at their own morale plus temperament (`belligerent` +, `timid` −), with
health below `waver_below`, one may waver and fall back a few steps before the side breaks. You
can see a line fraying before it snaps.

**A rally.** A broken side that reaches its leader or its fire, with the pursuers gone, may
reform (`rally_at`). Then a fight can go on: broken at the field, it reforms at the wall.

Morale is what makes battles **close and swingy** without making them random: the stronger side
still wins on average, but a well-timed leader kill, flank or reserve can turn it.

### 3.2 Lines and ranks: the shape

When a battle forms, each side's centre and the line between them give a **front**. Each fighter
takes a slot (generalising `hunt.spot()` from a ring round a beast to a line facing a line):

- **Front rank**: the hardiest (by `threat.score`), spaced `file_w` apart along the front, as
  wide as the side's numbers allow.
- **Second rank**, `rank_gap` behind: spears (reach 32) strike past the front rank's clubs
  (reach 24) from there. That is a reason to carry a spear that can be seen.
- **Missile line** behind: slings and bows (`arms.ranged`), shooting over their own line at
  whoever their front is engaged with.
- **Gang-up limit**: at most `max_on_one` (default 2) attackers on one target, so the rest find
  another or wait in rank. The knot becomes two lines.
- **Rotation**: a hurt front-ranker (`fall_back_below`, as in hunt.json) steps back and the
  rank behind steps up. The line visibly breathes.
- **Flanks**: a side that is longer than the other's front wraps its ends round (`wrap`). Blows
  from behind the enemy front count as flanking (+`flank` damage, as in hunt.json, and the
  morale hit above). Outnumbering becomes something you see.

The **era doctrine** decides how much of this a side does (warfare.json doctrines gain keys):

| Doctrine | Line | Ranks | Volley | Gang-up limit | Typical look |
|---|---|---|---|---|---|
| rush (era 1) | no: a loose crowd | no | no | 3 | a melee, but it can break and run |
| raid (era 2) | yes | 2 | missiles, loose | 2 | two lines, a fraying edge, a rout |
| war (era 3) | yes, with a wrap | 2 + reserve | volleys on command | 2 | a shield line, a volley, a flank, a reserve |

Our side follows **our** era plus the War Chief's office: without a War Chief, we fight in the
rush shape whatever the era. The office already gives the line before the battle (warfare.gd);
this makes it hold the line during it.

### 3.3 The charge and the clash: momentum

- **Charge**: a side that closes the last `charge_r` at a run gets a first blow ×`charge_mult`
  and staggers its target (`stagger_secs`: no blow back for a moment). Spears **set** against a
  charge (the defenders standing still in line with spears) turn the bonus round, so a raid
  that charges a set spear line pays for it.
- **Fatigue in battle**: each blow costs `stamina`, and a tired fighter strikes slower. Fresh
  rotation matters, and long fights slacken into a lull, then flare again when the reserve
  comes. This makes the **rhythm** of a fight: clash, grind, lull, a second clash, rout.

### 3.4 People who matter

- **War leaders.** Every clan band gets a leader (`rivals` spawns one with `leader: true`, a
  stronger, named warrior with a clan banner in the drawing). Our War Chief is ours. Leaders
  give the aura, call the charge (`u.say`) and, when they fall, the side's morale drops sharply.
  Targeting the leader is an order (§5).
- **Champions and challenges.** From `duel.when` (era 2 by default, the heroic age), before
  the lines close, the best fighter of a side may step out and call a challenge (chance
  `duel.chance`, more for a `belligerent` or a culture that prizes it). If the other side's best
  answers, the lines stop and watch (they stand, `pose: "watch"`) while the two fight. The
  winner's side gains `duel.win` morale and the loser's loses it, and then the lines close.
  This is the most watchable thing in the doc, cheap to build on the battle object, and it is
  history (and a chronicle line every time).
- **The wounded and the rescue** (optional; see §8, it changes how deadly war is).
  Below `down_below` health a fighter is *down*, not dead: they bleed out after `bleed_secs`
  unless someone drags them out (kin and bonds first, the `aid` reaction verb) to the fire, where
  the healer finishes. Enemies may finish off the downed (`finish_chance`, by doctrine: a rush
  kills; a later doctrine could take captives instead). It gives fights small stories ("Reed dragged a
  brother out under the spears") and makes the death count a result of what people did.
- **Last stand.** A fighter cut off (no friend within `alone_r`) who cannot run (cornered by
  the wall or water, or protecting a child or the downed) fights at `last_stand` attack and
  never wavers. A rare, named moment.

### 3.5 Ground

The map already has what battles need; the battle only has to read it:

- **Fords** are chokepoints. A side in the water (`D.is_water`/near `D.ford_at`) fights at
  `ford_def` and its front can be only as wide as the ford. Meeting a raid at the ford is a
  real choice for the War Chief's line (warfare.gd `_post` could prefer a ford on the band's
  way when one is within reach).
- **Walls and gates**: already block movement. The gate becomes the front, so the gang-up limit
  makes a few defenders hold it against many, and the wall's morale factor (§3.1) applies.
- **Fire and dark**: at night sight is short (`is_visible`). Torches (the crisis order) light the
  front, and a side fighting in the dark it didn't plan for loses morale.
- **Woods**: missiles lose `cover` of their hits into trees (`nodes_of` trees within a short
  radius), so the archers want open ground.

### 3.6 Retreat and pursuit

- A **planned withdrawal** (a band leaving with its spoils, warfare.gd) is not a rout: it backs
  off in order with a **rear guard** (its `rear_share` hardiest face about) and takes no free
  blows.
- A **rout** is a run: free blows to the pursuers, morale lost by friends who see it.
- **Pursuit** stops at `pursue_r` from where the battle began (and our people never chase past
  the River in flood, nor into the band's staging point at night: `weigh.danger_at`). Chasing
  too far is how a winning side walks into the third-age reserve or an ambush (an optional
  doctrine key `ambush` for era 3: a share hides at the staging point to catch pursuers).

## 4. Making it fun to watch (presentation)

Rendering only; nothing here changes the sim. Each item reads the battle object.

- **The tide bar.** In the crisis banner (or, without one, a small floating strip over the
  battle), a tug-of-war bar of the two sides' morale with their numbers (`12 ⚔ 9`), coloured by
  clan. You read who is winning at a glance, and you see it turn.
- **The front, drawn.** A faint trodden line on `GroundFX` where the fronts met, dust at the
  clash (`world_view` particle puffs per blow on the front), and banners over the leaders.
- **Moments, called out.** Each battle keeps a `log` of moments (charge, challenge, champion
  wins, leader falls, flank turned, reserve arrives, a side breaks, rescue, last stand). Each
  one gets a big popup at its place, a speech mark from someone near it (`u.say`), and a
  chronicle line. Key ones (leader falls, a side breaks, duel won) get a short **hit-stop**:
  `crisis.slow()` dips to `moment_slow` for `moment_secs`, and the camera gets a one-click
  "jump to the battle" if it is off-screen.
- **Sound.** The music gets a battle layer whose drums follow `intensity` (blows a second
  near the front): drums quicken in the clash and thin in a lull. A horn plays at the charge
  and at the rout (audio.json `on_battle`). The clash `hit` sounds come in bursts at the front
  instead of evenly.
- **Bodies and traces.** The fallen stay where they fell until buried (they do already), and the
  ground keeps a scar a few days, so you can walk the field afterwards.
- **Aftermath card.** When a battle ends, a short report (a toast that opens the chronicle):
  where, how long, each side's fallen, who turned it ("Ash killed their war leader"), who was
  saved and by whom. It feeds memories, feats ("Held the ford"), the LLM saga, and the rivals'
  deeds (they remember the duel's winner by name).

## 5. Knobs

### 5.1 `config/battle.json` (new; every number above lives here)

```jsonc
{
 "engage_r": 220, "leave_r": 420, "merge_r": 300,
 "morale": {
  "start": 0.7, "break_at": 0.25, "rally_at": 0.45,
  "fall": 0.06, "leader_fall": 0.30, "champion_kill": 0.08, "flanked": 0.02,
  "outnumber": 0.01, "outnumber_secs": 3, "see_rout": 0.05, "see_rout_r": 260,
  "reserve": 0.10, "reserve_cap": 0.25, "aura": 0.01, "aura_r": 140, "aura_cap": 0.2,
  "hearth_mult": 0.7, "hearth_r": 300, "wall_mult": 0.6, "unplanned_dark": 0.1,
  "waver_below": 0.3, "free_blow": 1.5
 },
 "line": {"file_w": 22, "rank_gap": 20, "max_on_one": 2, "wrap": true, "fall_back_below": 0.35},
 "charge": {"charge_r": 90, "mult": 1.5, "stagger_secs": 0.6, "set_mult": 1.4},
 "stamina": {"per_blow": 0.08, "regen": 0.05, "slow_below": 0.3, "slow_cd": 1.4},
 "duel": {"when": {"era": 2}, "chance": 0.35, "win": 0.2, "watch_r": 160},
 "wounds": {"on": false, "down_below": 0.12, "bleed_secs": 40, "drag_speed": 0.6, "finish_chance": 0.3},
 "last_stand": {"alone_r": 90, "atk": 1.4},
 "ground": {"ford_def": -3, "ford_width": 60, "cover": 0.3},
 "retreat": {"rear_share": 0.25, "pursue_r": 450},
 "show": {"moment_slow": 0.15, "moment_secs": 1.2, "tide_bar": true, "dust": true},
 "texts": {"...": "moments, chronicle lines, barks, all translated"}
}
```

Each doctrine in warfare.json gains `line`, `ranks`, `volley`, `max_on_one`, `duel`,
`rear_share`, `ambush`, so the era sets the look and the data owns it.

### 5.2 Three dials over the knobs

The many numbers above are for tuning. A designer, a player setting or a game master should turn
three dials instead, each scaling a group of keys:

| Dial | What it scales | Low end | High end |
|---|---|---|---|
| **lethality** | damage ×, `wounds.on`, `finish_chance`, `free_blow` | few deaths, many wounded, fights are about breaking | bloody, fights are about killing |
| **nerve** | `break_at`, all morale losses ×, `rally_at` | brittle: early routs, short fights, many swings | stubborn: long grinds, last stands |
| **pace** | blow cd ×, stamina, `charge_r` | slow, readable, tactical | fast, chaotic brawls |

Presets combine them: `skirmish` (low lethality, low nerve: raids that are mostly bluff and
rout), `heroic` (duels on, high nerve, leaders matter most), `brutal` (high lethality, low
pace). These are a New Game option and a `story.run()` action, so a scenario or a game master can
set the tone of a war.

### 5.3 For a game master (MCP-ready)

- `battle.summary()`: every battle with its sides, morale, leader, fallen, front, and the last
  moments.
- Story actions (typed in `story.ACTION_TYPES`): `battle_order {side, order}`,
  `battle_morale {side, add}` (an omen, a war cry from the gods), `battle_dials {lethality,
  nerve, pace}`, `challenge {side}` (force a champion's challenge).
- Signals: `battle_started`, `battle_moment {kind, battle, who}`, `battle_ended {report}`. A game
  master can narrate from these, and audio/HUD subscribe to the same ones.

### 5.4 For the player: battle orders

The crisis (emergency mode) gets battle verbs, data in emergency.json, shown only while a
battle is on:

- **Hold the line**: stay in the slots and don't pursue (the default with a War Chief).
- **Charge!**: close at a run (the charge bonus), and morale +`charge_morale` if it lands.
- **Fall back to the wall / the fire**: a planned withdrawal (rear guard, no free blows), so the
  wall and hearth factors apply.
- **Strike their leader**: the best fighters go for the enemy leader, accepting the flank risk.
- **Send the reserve**: commit the stores' guard now (its arrival morale bonus).
- **Let them go**: no pursuit, which avoids the ambush at the cost of the spoils.

They are storyteller-layer (crisis.gd), so with the storyteller off, the War Chief's own rules
pick among them (hold by default, charge when our morale leads by `chief_charge_lead`, fall back
below `chief_fall_back`). That keeps the core playable and gives the office a mind of its own.

## 6. One rule for every fighter

The battle object does not care what fights. With the same rules:

- A **wolf pack** is a side with a leader (the biggest wolf). Kill it and the pack breaks.
  Today wolves flee on a timer.
- **Our hunting band vs a tiger** is a side vs a side of one. `hunt.gd`'s muster and ring become
  the line rules with a ring formation for a lone foe, and hunt.json's numbers move into battle
  doctrines (`ring` vs `line`).
- **Our war contracts** (assaulting a clan village, `rivals.defend()` guards) use the same object
  with sides swapped: the clan defends its hearth, we need the morale to break it.

The aim is to delete special cases: `defense.flee_below`, the predator `hp < 20%` retreat,
warfare.json `break_at` and the wolf `raid_t` all become morale and nerve.

## 7. Measuring it (make_it_fun.md style)

Add to `tools/metrics.gd` a **battle report** with bands, so tuning is measured, not felt:

| Metric | Target band | Reads |
|---|---|---|
| battle length (s, game time) | 20–90 | too short: no story; too long: a grind |
| lead changes (the morale lead swapped) per close battle | ≥ 1 in 40% | the tide turns sometimes |
| ended by rout (not annihilation) | 70–95% | morale, not attrition, decides |
| moments per battle | 2–6 | enough to retell, not noise |
| our dead per raid (era 2+, with a War Chief) | 0.5–2.5 | costly, not ruinous |
| upset rate (weaker side by `power()` wins) | 10–25% | swingy, not random |

`tools/battle_lab.gd` (new): fight two configured sides on an empty map N times (sizes, weapons,
eras, ground, dials) and print the table. This is the tuning bench. It is fast because it runs
nothing but the fighters.

## 8. Open decisions

1. **Wounded instead of dead (§3.4)?** It makes battles kinder and more storied, but it changes
   society numbers (fewer deaths, healers busier) and the balance baseline. Recommendation: build
   it behind `wounds.on`, off at first, and turn it on with the `skirmish`/`heroic` presets.
2. **How much the player commands.** Recommendation: only the six orders above, in the crisis,
   never unit-by-unit. The game is a society sim, and the fun is watching your choices
   (walls, weapons, the War Chief, the reserve) play out.
3. **Core or storyteller?** Recommendation: the battle object, morale, lines and rout are
   **core** (one rule for all fighters). The player's orders, hit-stop and duels-forced-by-a-GM
   are storyteller.

## 9. Phases

Each phase is playable and tested on its own (`test_battle_*`, the replay fingerprints will move,
and the balance baseline is rewritten at the end of each phase on purpose).

1. **Morale and rout** (the biggest win for the least code): the battle object, side morale with
   the event table, break and rally, rout with free blows, leaders for clan bands, the tide bar,
   moment popups and chronicle lines, `battle.summary()`, signals. Replace `break_at` and the
   `hp < 20%` retreat for clan warriors.
2. **Lines**: fronts, slots, ranks (spears from the second rank), gang-up limit, rotation, flank
   bonus, doctrine keys; the battle lab and the metric bands.
3. **Momentum and people**: charge and set spears, stamina, champions' challenges, last stand.
4. **Ground and retreat**: fords, gates, cover, the dark, rear guards, pursuit limits, the era-3
   ambush; the War Chief's post prefers a ford.
5. **Orders and dials**: the crisis battle verbs, the War Chief's own picks with the storyteller
   off, the three dials and presets, the story actions.
6. **Show**: dust and the front scar, banners, hit-stop, the battle music layer, the aftermath
   card. Wounded and rescue behind its switch.
7. **Fold the rest in**: wolf packs and the tiger hunt onto the battle object; delete the special
   cases listed in §6.
