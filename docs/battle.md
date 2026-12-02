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
{id, at (centre, moving), at0 (centre at the start, fixed), sides: {ours: S, theirs: S}, t0, front (a line: point + direction),
 log: [moments], lead_changes, intensity}
S = {who: [ids], morale: 0..1, leader_id, n0, fallen, routed, stance, anchor}
```

A fighter in a battle is in one of three states, kept on the battle (`state[id]`), not on the
entity:

- `in`: fighting from their slot.
- `back`: stepped out of reach a while: hurt (`fall_back_below`) or wavering (their nerve, below).
  They are still in the side, can step back in, and count as neither fallen nor routed. **Nothing
  triggers on `back`.**
- `routed`: running, only ever because **their side broke**. No single fighter routs alone in a
  battle, and `see_rout` (§3.1) fires on a side breaking, never on one fighter stepping back.

Outside a battle the old personal rules still hold (`defense.flee_below`, a raider's 20%
retreat). Inside one, `back` replaces them, so the two never fire for the same person.

**Who counts and when battles merge.**
- `n0` is everyone who has **ever** been in the side, late joiners included, so `fallen / n0`
  stays a share of those who fought. Fresh joiners after `join_grace` (5 s) from `t0` count as a
  reserve for morale (§3.1); before that they are only the battle forming.
- Two battles merge only when their enemy sides are **compatible**: the same clan, or clans
  marching in the same band (a coalition, `war.bands`). A wolf pack and a war band near the same
  field stay two battles, and each fighter belongs to the one that took them first.
- On a merge, each side's `who` is the union of both, `n0` and `fallen` are summed, `morale` is
  the mean weighted by fighters now standing, the leader is the bigger side's (the other leader
  stays a fighter, and their death is no shock), `t0` and `at0` are the older battle's, and the
  `log`s are joined in time order (each moment keeps the battle it happened in). A merge is a
  moment of its own ("The two fights become one"), so the history reads straight.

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
| a **friendly side breaks** (another battle's, within `see_rout_r`), once per break | −0.05 | panic spreads; routs cascade |
| fresh friends join after `join_grace` (the reserve) | +0.10 a fighter, at most +0.25 | the reserve's arrival is a moment |
| leader alive and within `aura_r` | +0.01 a second, up to `aura_cap` | why leaders matter |
| defending the hearth (near our fire or stores) | morale losses ×`hearth_morale` (0.7) | people fight harder at home |
| behind a wall, or at its gate | morale losses ×`wall_morale` (0.6) | the wall is worth more than DEF |
| culture `martial`, war dance blessed, a totem or banner | start +0.1 | data hooks: `inv.add("morale")` |
| night, for whichever side did not plan it | −0.1 at start | the dawn strike is a doctrine for a reason |

The hearth and wall factors scale **morale losses only**. Damage is unchanged: a wall already
gives DEF through `sim.wall_def()`, and a second damage factor would count the wall twice. If
the hearth ever needs a damage factor, it gets its own key (`hearth_dmg`), never a shared one.

**No cascade in one instant.** Several losses can land in the same second (a volley drops three
at once, two groups seen breaking). A side's morale falls at most `max_drop_s` (0.15) a second;
the rest is carried over and paid out in the next seconds. Only the **shocks**, the leader
falling and a lost duel, bypass the cap, because they are meant to be the one moment that turns
the fight. So a side can be ground down quickly, but only a shock breaks it at a stroke, and the
player can see the bar slide before it snaps.

Nerve per fighter: their side's morale plus temperament (`belligerent` +0.1, `timid` −0.1).
When it falls below `waver_below` (0.3), they go `back` a few steps before the side breaks, so
you can see a line fraying before it snaps. Rotating out hurt (`fall_back_below`, §3.2) is the
other way into `back`. The two differ only in cause, behave the same, and neither is a rout.

**A rally.** Breaking and rallying are two thresholds with a gap between them, so a side does
not flicker between the two:

- A broken side takes **no further morale losses** while it runs. It already lost the fight,
  and piling losses on it would only make the rally impossible.
- When it breaks, the side gets a rally **anchor**: its living leader if they are routed too,
  otherwise its nearest fire or stores (ours), or the band's staging point (a clan's). Routed
  fighters run toward it.
- The **side's** morale recovers while no enemy has been within `safe_r` (160) **of the anchor**
  for `safe_secs` (4): at `rally_regen` (0.04) a second, twice as fast at a fire or with the
  leader. One straggler still chased far off doesn't stop the others recovering.
- At `rally_at` (0.4) the side re-forms. Each routed fighter rejoins (`in`) on their own
  terms, once they are within `rally_r` (80) of the anchor with no enemy within `safe_r` of
  **them**. A fighter still pursued keeps running and rejoins when shaken off, or not at all.
- A side broken at 0.24 therefore needs about 4 s clear at its anchor plus 4 s near its fire.
  That happens when the pursuit stops at `pursue_r`, or when it reaches the wall the pursuers
  cannot pass. A side whose anchor is overrun never rallies.

So broken at the field, it re-forms at the wall, and the fight goes on.

Morale is what makes battles **close and swingy** without making them random: the stronger side
still wins on average, but a well-timed leader kill, flank or reserve can turn it.

### 3.2 Lines and ranks: the shape

When a battle forms, each side's centre and the line between them give a **front**: a point
and a facing `n` (the unit vector from the side's centre toward the enemy's). Each fighter takes
a slot (generalising `hunt.spot()` from a ring round a beast to a line facing a line):

- **Front rank**: the hardiest (by `threat.score`), spaced `file_w` apart along the front, as
  wide as the side's numbers allow.
- **Second rank**, `rank_gap` behind: spears (reach 32) strike past the front rank's clubs
  (reach 24) from there. That is a reason to carry a spear that can be seen.
- **Missile line**: slings and bows (`arms.ranged`), `missile_gap` (40) behind their own front,
  spread along it like the front itself (not in a clump). Missiles arc, so they shoot over their
  own line: there is no line-of-sight check and no friendly fire. The rules are distance only:
  - an archer shoots at enemies between `min_r` (the weapon's `keep`) and its `range`, the
    nearest to their own slot first;
  - they never shoot at an enemy closer than `clear_r` (20) to one of their own, so there are no
    shots into a scrum;
  - an enemy inside `keep` makes them step back toward their slot, as `hunt.gd` already does.
- **Gang-up limit**: at most `max_on_one` (default 2) attackers on one target. Those left over
  take the free target nearest their slot within `retarget_r`. If there is none, they stand in
  the second rank behind the thinnest part of their own front, facing the enemy, and step in
  as soon as a place opens (a fighter falls back, falls or a target moves). They never run past
  their own front alone: only the `wrap` (below) sends them round a flank, and only from the
  ends of the line. The knot becomes two lines.
- **A front that moves smoothly**: the front's point and facing are eased toward the sides'
  centres (`front_ease`, a share a second), never snapped, so a merge or a dead leader doesn't
  make the whole line pivot at once. Slots are given out again only when a side's numbers
  change, a fighter's slot is more than `reslot_d` (40) from where it should now be, or the
  facing turns more than `reslot_deg` (25°). Between those, each fighter keeps their own slot.
  When two battles merge, the front of the bigger one is kept and eased toward the new centre.
- **Rotation**: a hurt front-ranker (`fall_back_below`, as in hunt.json) steps back and the
  rank behind steps up. The line visibly breathes.
- **Flanks**: a side that is longer than the other's front wraps its ends round (`wrap`). A blow
  counts as **flanking** when it comes from behind the target's own front:
  `(attacker.pos − target.pos) · n_target < −cos(flank_deg)`, where `n_target` is the facing of
  the target's side and `flank_deg` is 60°. That is any blow coming from more than 120° away
  from where the target's side faces. It reads the side's facing, not each fighter's, so it
  needs no facing per fighter, works for clan warriors (which have none) and doesn't flicker
  as fighters turn. A flanking blow does +`flank` damage (as in hunt.json) and costs the
  morale above. Outnumbering becomes something you see.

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

- **Charge**: a fighter who covers the last `charge_r` (90) to their target without stopping,
  at their full speed or nearly so (at least `charge_speed`, 0.8), gets a first blow ×`charge.mult`
  (1.5). The target is staggered for `stagger_secs` (0.6): its blow timer is pushed back by that
  much. A charge is spent on the first blow it lands.
- **A set spear**: a defender wielding a spear (`arms.wielded`, `reach` ≥ `set_reach`) who has
  moved less than `set_still` (6 units) in the last `set_secs` (1.0) and faces the charger
  (`(charger.pos − spear.pos) · n_side > cos(60°)`, the charger in front of its side). Against a
  set spear the charge is **turned round**. The charger gets neither the bonus nor the stagger.
  The spear strikes first, out of turn (its timer is ignored once), at ×`set_mult` (1.4), and
  the charger is the one staggered. Only a charge brings this on, so a raid that walks up to a
  set line only loses its bonus, while one that charges it pays.
- **Fatigue in battle**: each blow costs `per_blow` stamina (0.08). Stamina comes back at
  `regen` (0.05) a second while fighting, and at `rest_regen` (0.25) a second for anyone with no
  enemy within reach + `rest_gap` (30), for example a front-ranker rotated back, someone waiting
  in rank, or everyone in a lull. Below `slow_below` (0.3) a fighter's blow time is ×`slow_cd`
  (1.4), and it gets no slower than that: that is the floor. A long scrum with no rotation does
  sink into slow blows, and that is meant to happen. It is the lull, and the side that rotates
  or brings the reserve breaks it. Nobody crawls for long, because one step back restores them in
  a few seconds. This makes the **rhythm** of a fight: clash, grind, lull, a second clash, rout.

### 3.4 People who matter

- **War leaders.** Every clan band gets a leader (`rivals` spawns one with `leader: true`, a
  stronger, named warrior with a clan banner in the drawing). Our War Chief is ours. Leaders
  give the aura, call the charge (`u.say`) and, when they fall, the side's morale drops sharply.
  Targeting the leader is an order (§5).
- **Champions and challenges.** From `duel.when` (era 2 by default, the heroic age), before
  the lines close, the best fighter of a side may step out and call a challenge (chance
  `duel.chance`, more for a `belligerent` or a culture that prizes it). If the other side's best
  answers, the lines stop and watch (they stand, `pose: "watch"`) while the two fight. The
  winner's side gains `duel.win` morale and the loser's loses it (a shock: §3.1), and then the
  lines close. The duel ends early and the lines close at once when it runs past `duel.max_secs`
  (20), when anyone else strikes either duellist or anyone watching, when a battle order is
  given to either side, or when a third side joins the battle. The watchers stand only while
  nothing touches them, so a duel never freezes a fight that has already turned into a brawl.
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
- **Pursuit** stops at `pursue_r` from `at0`, the battle's centre when it began, kept fixed for
  the whole battle (the moving centre `at` is for drawing and merging only, so a running side
  cannot drag the boundary along with it) (and our people never chase past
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
  `main.gd`'s time scale dips to `moment_slow` for `moment_secs`. This is a frame-time effect:
  the sim's fixed step is unchanged, so the game stays deterministic. It is held back:
  - at most one every `moment_gap` (8 s of real time), and the rest are only called out;
  - only when the moment is on screen. A moment off screen gets a HUD prompt ("Their war leader
    falls - at the east field ▸") that jumps the camera there, and time doesn't change;
  - never at the game's fast speeds (`moment_max_speed`, 2×), nor during the fast night;
  - not when another battle's moment hit-stopped within the gap, so several fronts don't add up
    to a slow game.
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
  "start": 0.7, "break_at": 0.25, "rally_at": 0.4, "max_drop_s": 0.15, "shocks": ["leader_fall", "duel"],
  "safe_r": 160, "safe_secs": 4, "rally_regen": 0.04,
  "fall": 0.06, "leader_fall": 0.30, "champion_kill": 0.08, "flanked": 0.02,
  "outnumber": 0.01, "outnumber_secs": 3, "see_rout": 0.05, "see_rout_r": 260,
  "reserve": 0.10, "reserve_cap": 0.25, "aura": 0.01, "aura_r": 140, "aura_cap": 0.2,
  "hearth_morale": 0.7, "hearth_r": 300, "wall_morale": 0.6, "unplanned_dark": 0.1,
  "waver_below": 0.3, "free_blow": 1.5, "rally_r": 80, "join_grace": 5
 },
 "line": {"file_w": 22, "rank_gap": 20, "missile_gap": 40, "clear_r": 20, "max_on_one": 2, "retarget_r": 60,
  "wrap": true, "flank_deg": 60, "fall_back_below": 0.35, "front_ease": 0.5, "reslot_d": 40, "reslot_deg": 25},
 "charge": {"charge_r": 90, "charge_speed": 0.8, "mult": 1.5, "stagger_secs": 0.6,
  "set_reach": 30, "set_still": 6, "set_secs": 1.0, "set_mult": 1.4},
 "stamina": {"per_blow": 0.08, "regen": 0.05, "rest_regen": 0.25, "rest_gap": 30, "slow_below": 0.3, "slow_cd": 1.4},
 "duel": {"when": {"era": 2}, "chance": 0.35, "win": 0.2, "watch_r": 160, "max_secs": 20},
 "wounds": {"on": false, "down_below": 0.12, "bleed_secs": 40, "drag_speed": 0.6, "finish_chance": 0.3},
 "last_stand": {"alone_r": 90, "atk": 1.4},
 "ground": {"ford_def": -3, "ford_width": 60, "cover": 0.3},
 "retreat": {"rear_share": 0.25, "pursue_r": 450},
 "show": {"moment_slow": 0.15, "moment_secs": 1.2, "moment_gap": 8, "moment_max_speed": 2, "tide_bar": true, "dust": true},
 "texts": {"...": "moments, chronicle lines, barks, all translated"}
}
```

Each doctrine in warfare.json gains `line`, `ranks`, `volley`, `max_on_one`, `duel`,
`rear_share`, `ambush`, so the era sets the look and the data owns it.

### 5.2 Three dials over the knobs

The many numbers above are for tuning. A designer, a player setting or a game master should turn
three dials instead. Each dial is a factor `k` in [0.5, 2] (1 = the config as written), and
**raising a dial always means more of its name**: more deadly, more stubborn, faster. Each key
it touches is scaled by `k`, by `1/k` or not at all, as the table says. The direction is fixed
here so that no key turns the wrong way:

| Dial | ×k | ×1/k | Untouched | Low end (k=0.5) | High end (k=2) |
|---|---|---|---|---|---|
| **lethality** | blow damage, `free_blow`, `finish_chance` (clamped to 1) | — | `wounds.on` (a preset's choice, never a dial's) | few deaths, fights are about breaking | bloody, fights are about killing |
| **nerve** | `rally_regen` | `break_at`, `rally_at`, every morale **loss**, `waver_below`, `max_drop_s` | shocks' size, morale gains | brittle: early routs, short fights, many swings | stubborn: long grinds, last stands |
| **pace** | stamina `regen`, `rest_regen`, `front_ease` | blow cd, `stagger_secs`, `set_secs`, `duel.max_secs`, `safe_secs` | `charge_r`, `per_blow`, every distance | slow, readable, tactical | fast, chaotic brawls |

Notes on the less obvious choices:
- **Pace scales time, never space.** Distances (`charge_r`, `file_w`, `safe_r`...) stay as they
  are, because faster fights should not look like different geometry. Per-blow stamina stays per
  blow, so faster blows drain stamina faster a second, and the regens scale with `k` to keep
  the same share of the fight in the lull.
- **Nerve leaves the shocks alone.** A stubborn side shrugs off grinding losses, but a dead
  leader still hits as hard. That keeps the turning moments at every setting.
- `test_battle_dials` checks the direction in the battle lab: at k = 2 against k = 0.5,
  lethality gives more dead, nerve gives longer fights with fewer routs, and pace gives shorter
  fights in game seconds with the same share of routs (within noise, over N seeded fights).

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

  Beasts don't inherit what is only human: a doctrine names a side's **formation**, `line` for
  people, `pack` (a loose ring round the prey, no slots and no ranks) for wolves, and `lone`
  (the side is one beast; it is its own `leader_id`, and its foes take `ring` places round it as
  in hunt.gd) for a tiger. Banners, challenges, set spears, rallies at a fire and the crisis
  orders belong to `line` sides only. Morale, breaking, the leader shock and pursuit belong to
  all of them.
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
   it behind `wounds.on`, and keep it off and out of every preset until phase 6, so the battle
   lab and the balance baseline for phases 1–5 measure morale, lines and pace alone. After that,
   turn it on with the `skirmish`/`heroic` presets.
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
