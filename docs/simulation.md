# The simulation: how the world behaves

Written 2026-12-01. **What the simulation does, rule by rule, with no implementation in it**:
no scripts, functions, files or data formats, only behaviour that a player, a tester or a
game master could observe. It is the one place that says how the world works. The other
docs are its sources and keep their detail: [VISION.md](VISION.md) (why), [society.md](society.md)
(the economic model and its derivations), [families.md](families.md), [weigh.md](weigh.md),
[battle.md](battle.md), [turn_model.md](turn_model.md) (how it is computed).

Each rule is marked:
- **(built)**: the game does this now;
- **(designed)**: settled in a design doc and not yet built;
- **(proposed)**: put forward here or in a draft and still to be decided.

Numbers are the current defaults. Every one is tunable data, not part of the rule.

---

## 0. How a shortage changes a day's work (built)

A gatherer near a winter fire has food within reach farther from camp. The walk out,
the work and the return all cost warmth. When stores are full, the trip may cost more
health than the gatherer will risk. As stores fall, food work becomes more valuable
(§9.2–9.3) and the same person may accept that trip (§9.6). Several people making
that choice can shift the village's work toward food. A blizzard can still make the
return too dangerous. The population's response depends on what its people can reach.

The [design pillars](VISION.md#2-pillars) explain why rules take this form.

---

## 1. Time

- **The clock (built).** The world advances in fixed steps of 0.05 game seconds, 20 a game
  second. Every rule is defined per game second or per event, never per real second or per
  frame.
- **A day (built)** is 90 game seconds. Its parts, as shares of the day: dawn, morning,
  day, dusk, night (the rest hours, about 0.74 to 0.96 of the day) and dark (around the
  night). A rule asks "is it night?", never compares the hour with a number.
- **Seasons (built):** spring, summer, autumn and winter, 2 days each; a year is 8 days.
  How long a game year stands for in history is open (§20, D1).
- **Speed (built).** The player runs time at 1×, 2× or 4×. While everyone is asleep and
  nothing stirs, the night passes at 12×. An alarm returns to normal speed at once. A
  machine too slow for the speed asked plays the same game, only slower than asked: game
  time is never skipped or stretched.
- **Pausing (built).** A decision the player must make (a dilemma, an emergency) pauses the
  world until it is made.
- **Order within a moment (built).** Within one step, people act one after another in a
  fixed order, and each sees what those before them did. A decision is made with the
  latest state, so two people never take the same last thing.

---

## 2. The world

- **Land (built).** A map is flat ground crossed by one to three meandering rivers. Rivers
  can be crossed only at fords and bridges. The land between rivers is split into
  **regions**, and every region can be reached from every other. People and beasts route
  over fords and bridges.
  Wild beasts keep to their own region.
- **Kinds of land (built).** Steppe, parkland, woodland or old forest. The kind sets how
  wooded the land is, how many bushes and herds there are, the weather's chances, how
  readily wildfire spreads and the colour of the grass.
- **What grows and lives (built):** trees (wood), berry bushes (food), deer herds (food,
  hides), stone and ore outcrops, and **finds** (twelve kinds: mushrooms, tubers, wild
  grain, honey, fish, willow bark, yarrow, flint, copper, tin, ochre, salt, and obsidian
  after an eruption). Bushes and trees regrow; deer wander their region, breed and migrate
  in winter.
- **Finds are unknown until noticed (built).** A find can't be gathered until someone able
  to recognise it (a forager for foods, someone with lore for healing plants, a crafter
  for stones) notices it nearby. The chance is higher for the skilled and for what they
  are doing. The tribe then knows that kind of find everywhere.
- **Landmarks (built):** caves, standing stones, bone pits, peaks, springs, dens, perhaps
  a fire mountain. The first to see one gains its reward and a memory.
- **What the tribe knows of the land (built).** Land is unknown until someone sees it,
  remembered once seen, and in view while someone or something of ours is near. Rules that
  weigh danger or plan a journey use only what the tribe has seen.
- **Trails and roads (built).** Where people walk again and again a trail forms (+10%
  speed) and fades if unused for days. Roads are built (packed earth +25%, stone +40%).
- **Bridges (built).** With Road Making a bridge can be built across a river, clear of the
  fords and of other bridges. Once built it is a crossing like a ford for everyone, raiders
  included, but its deck is walked at full speed (a ford is waded at about half), and the
  flood neither shuts it nor sweeps anyone off it. The planner builds one where it saves
  the most walking, and only when that saving pays back its cost. The walks that cross a
  river are kept. A spot saves each of them the walk it would no longer need, which gives
  hand-seconds of walking saved a day. That is set against the bridge's cost in
  hand-seconds: the builders' work plus the labour of gathering its wood at the tribe's
  measured rate. It is built only if the saving repays the cost within `payback_days` (8),
  and it is priced by the labour it saves (`config/bridges.json`, `bridges.gd`).
- **The War Chief holds a passage (built).** He lists the passages on a war band's way to
  its target, in the order it meets them. First come the fords and bridges its route
  crosses. Then comes where it reaches our wall: the gate or wall piece it must break, or a
  breach it can walk through. All are held by one rule. Of the kinds the config lists, he
  holds the first passage near the target whose mouth on our side his line can reach
  before the band. That mouth is in a ford's shallows, at a bridge's head, or just inside a
  gate, wall piece or breach. There the band meets the line only as many abreast as the
  passage is wide. Each kind's distance and chronicle line are data
  (`config/warfare.json defence.ground.passages`).
- **Picking a way (built).** A person walks the least-cost way over the land, not a straight
  line: a pace on untouched ground costs twice one on ground worn bare (a trail or road
  counts as worn, a road's speed lowers it further), a building's ground costs more, deep
  water is closed (`config/roads.json routing`, `roads.way()`). So walkers bend toward the
  ways others have worn, those wear deeper and draw more feet, and the scattered tracks
  fanning out from every door gather into a few trails, which the Steward may then pave;
  the gaps between buildings wear into streets. Short trips and a fighter's dash go straight.

---

## 3. Who acts

| Actor | What it is |
|---|---|
| **A person** | one human life: walks, works, fights, talks, feels. The only agent that acts in the world (§4) |
| **A family** | owns the purse, goods and homes; is born into, splits, leaves together, wears one colour, marries into and allies with other families, and is the unit that knows (built: §5, §14.9) |
| **The tribe** | everyone of ours: its stores, its prices, its methods, its culture, its Council (§8, §11, §17) |
| **A settlement** | the village and each outpost: its homes, fire, beds and people (§13) |
| **A rival clan** | a society beyond the river, living by the same model at a coarser grain (§16) |
| **Beasts** | deer (prey), wolves and sabre-tooths (predators), oxen (kept) (§14, §7) |

---

## 4. A person

### 4.1 What a person is

- **Body (built):** health (a maximum and a current value), hunger (0 to 100, falling with
  time), fatigue (0 to 100), sickness (a fever that runs its course), wounds, immunity
  after a fever.
- **Mind (built):** traits (temperament: cautious, belligerent, devout, gluttonous, lazy...),
  morale (0 to 100), grief, cheer from their own deeds, memories (the weightiest events of
  their life: a dozen or so are kept, the most moving first, and only a few of any one kind,
  so a run of the same happening, a raid's deaths or the winters, doesn't wash out the rest
  of a life; a witness remembers a killing once, and the same memory is kept once).
- **Abilities (built):** five skills (foraging and hunting, crafting, combat and leadership,
  lore, trade), each with a level of 0 to 10, which fade when unused (§11.4); ranks won by trials (§11.5); a mastery level
  in each weapon and a knack for each weapon fixed from birth; a **calling** (points toward
  each trade from the work they have done) and perhaps a **career** (a trade they live by).
- **Ties (built):** a bond with each person they know (−100 to 100: friends above, rivals
  below, §6.3), kinship through parentage, perhaps a spouse in another family, and a
  family (§5), whose knowledge they share (§14.9).
- **No ageing (built, kept).** A person is a child for 3 days, then grown, and stays grown.
  Nobody dies of age.

### 4.2 Childhood (built)

- A child is born into the tribe at a parent's settlement (§10) and named from the names of
  the tribe's people (its culture's, if it has one). For 3 days they play
  (chase, play at hunters, watch a grown-up work, which slowly teaches that skill), eat 0.6
  of a grown-up's hunger, sleep indoors, run from danger, and take no work or orders.
- Then they **come of age** before the tribe: full strength, a memory, and the skills
  their culture's traditions give.

### 4.3 How a person's life ends (built)

A person dies only from harm: wounds (beasts, raiders, war, falls), starvation, cold,
sickness, fire, flood, lava, lightning, a collapsing building. Or they **leave**: they are
gone from the tribe but not counted as a death. The dead are carried to the burial ground
and buried, unless they lie too far away (over 1,500 units) or beasts are near the body.
After a day they are counted lost and remembered by a name-stone.

---

## 5. Families (built: families.md)

- **A family begins with one person** and grows when children are born into it. It ends
  when its last member dies or leaves.
- **A family owns** its purse, goods, homes and workshops, shared by all its members, and
  keeps a ledger of what each member brought in. **A person keeps** their own body, mind,
  skills, ranks, weapons, calling and career, and personal bonds.
- **Kin** are the members of one family, the families that split from one another, and a
  husband and wife.
  Kin grieve for each other, come to each other's defence first, and inherit offices and
  property.
- **The head** speaks for the family: buying or enlarging a home, founding a workshop,
  answering a split. When the head dies, the member with the most skill, rank and office
  becomes head (ties: who joined first). Everyone still chooses their own work.
- **Births go into a family.** The parent is chosen first from families whose own home has
  room, so families with homes grow.
- **Splits.** When a family's home is full and no room is coming, a grown member may found
  a branch, sooner if they are on bad terms with the head. The branch takes what the
  ledger says they brought (up to a cap) and no home.
- **The end of a family.** Its homes and workshops go to a branch of the same blood, else
  to an allied family, else to the commons. Its purse goes the same way, else to the
  public purse. The chronicle marks the house's end and why.
- **Leaving.** A family leaves together when its head is in despair, or when most of its
  members are. One member in despair founds a branch if there is room, or leaves alone.
- **Newcomers.** A wanderer founds a family of one. Clan migrants found a family each,
  unless they arrive as kin. An absorbed clan's people keep their own families. Nobody
  joins a family except by birth or an explicit act (adoption, a game master).
- **Marriage (built; decided 2026-12-03).** A lasting bond between two people of different
  families. Neither moves, and nothing merges: each keeps their own family, purse and home,
  and a child is still born into one parent's family. No romance, no courtship scenes.
  - **How it comes about:** two unmarried grown-ups of different families, not kin nor
    children of the same parent, whose bond has stood high (close friends) for a few days
    may wed, with a small chance a day.
  - **Across a feud:** if their families are at odds, the chieftain is asked whether to
    bless the match, bless it with a feast, or forbid it (a routine matter: a Steward
    forbids it, as the rule does with the storyteller off, where such a pair never weds).
  - **What it does:** the two are kin to each other (they grieve, defend and tell each
    other everything as kin do), their spirits rise, the chronicle tells it, and their
    families' **alliance** rises.
  - **Widowed:** when one dies the other grieves as for kin and may marry again; the
    alliance the marriage held up fades.
- **Alliances (built).** Between two families, from −100 (a feud) to 100. Weddings raise it,
  a game master may change it, and every quarrel between members of the two families wears
  it. Each day it drifts toward what the living marriages between the two families hold up
  (none: back toward nothing, so a feud also cools in time). Allied families' members bond
  faster working together and come to each other's defence (less than kin or friends), and
  an allied family is the heir of last resort of a family that ends.
- **A trade in the blood.** A child who comes of age starts with a share of their parent's
  calling, so a potter's child leans to pottery but chooses by price like anyone else.
- **What a family knows (built).** A family is the unit that knows: what one member saw or
  heard, all of it knows. News reaches other families by gossip (§14.9), and a branch takes
  what its house knew. Each family fears the places it has heard were deadly (§14.8).

**Built (steps 1 to 4 of families.md §6; step 6, skills that fade, is §11.4):**
- the family as an entity (`E.Family`, `sim.fam`) that owns the purse, the goods and the homes, with a ledger of what each member brought in, and old saves converted;
- kin read through the family;
- births into the parent's family, the parent drawn first from families with room at home;
- the head and succession;
- a family's end, its purse passing to its members' kin (else the public purse), told in the chronicle;
- a share of the parent's calling on coming of age;
- splits: a family with more members than beds in its own homes, and no home of its own being built or enlarged, loses a grown member to a branch, the worse their bond with the head the likelier;
- despair: one member alone in despair founds a branch, while a family whose head or most of whose grown-ups are in despair asks to leave, and leaves together;
- the chieftain's questions: a big house's split (four or more) and an unclear heir (two claims within a margin) are dilemmas, routine matters a Steward decides by the rule;
- a family's colour on its members' clothes and by its door, a branch a shade of its parent's; the sheet names a person's house, its head and the house it branched from, a Families panel lists the houses, and the chronicle names the house a child is born into;
- for a game master: the story actions `family_split`, `found_family`, `join_family`, `family_head`, `marry`, `divorce`, `ally` and the condition `family` (with `married` and `allied` among its keys);
- marriage and alliances (step 7): matches from lasting close bonds, a match across a feud asked of the chieftain, spouses as kin, alliances raised by weddings, worn by quarrels, drifting toward what the living marriages hold up; allies bond faster, defend each other and inherit last; the sheet names a spouse and the house's allies, the Families panel counts couples and alliances;
- what a family knows: news and remembered danger held per family and passed by gossip (§14.9).

Still designed: newcomers arriving as kin, absorbed clans keeping their families. The end of a family passes its purse to its members' kin, else to the house most allied with it, else to the public purse; its homes still pass by the inheritance rule that already existed (kin of its last head, else a family living there, else the commons), not yet to an allied family. Not in the first cut of marriage: children of a marriage, divorce of their own accord, inheritance between spouses, and a death one family caused the other wearing their alliance (our people don't kill each other yet).

Measured over three 120-day games on The Ford: 6–8 weddings a game, 5–7 pairs of houses
allied at the end; no match crossed a feud (quarrels are rare, so no alliance fell that low).

---

## 6. A person's day

### 6.1 The rhythm (built)

- **Dawn:** people wake and take a moment before work (talk, a stretch, a look at the sky).
- **Work** comes in **stints** of most of a morning. At a stint's end the person brings
  their load home and chooses (or is given) work again, so the work follows the needs of
  the moment. An order from the player lasts until changed.
- **Meals:** at the meal times of the day, anyone hungrier than a threshold puts down
  their work and eats. They choose the nearest fire if the company there is worth the walk
  (a full ring of people is less worth joining), else they eat where they are. A meal is
  taken from the stores (§7.1). Meals interrupt work, and the work resumes after.
- **Idle hours:** a grown-up with nothing needed does an idle act chosen by weight from
  their state and the moment: rest when tired, warm up when cold, tend a wound, visit a
  grave when grieving, play with their child, carve or paint, talk with a friend, spar at
  a weapon rack.
- **Dusk:** people drift to the fire.
- **Night rest:** between nightfall and dawn, everyone without a reason to stay up goes to
  bed, in their own home, the same bed every night. A person chooses a home only when they
  have none, it is gone, or they have moved to another settlement: their family's own home
  with room first, else the free bed nearest the settlement's heart, one nobody owns before
  another family's; and they move into their family's home when it has room. They walk home
  when the walk (over fords; across a flood only by a bridge) is under 1000 units or the home
  is in the settlement they are at; otherwise they sleep by a fire, or where they stand. They
  never take another's bed for the night.
- **Work near home:** work is sought round each person's own house, not the settlement's
  centre: the nodes they gather (within 900 units of it, the nearest first), the field and
  the cookhouse they go to. The bed's reach (1000) is kept above that, so a day's work never
  leaves anyone out of reach of their bed.
- **Who stays up:** anyone fighting, fleeing or freezing, the gravediggers, a war party on
  the march, and anyone given an order after nightfall. Day-only work (renovating) waits
  for morning whenever it was ordered.
- **Alarms at night:** beasts or raiders near the village, someone being hit, or a flood
  rouse the camp. Those indoors stay in. Sleepers in the open get up and keep watch.
  Fighters answer. Once the danger passes they sleep on.

### 6.2 Moving (built)

- People walk at their own speed, slowed by weariness, hunger and a load, and hurried by
  an alarm or by flight. Roads and trails speed them up.
- **Walls block everyone.** People go round them and through gates, and a gate opens only
  for its owner's people (and the clans' traders). Raiders with no way in hack at the wall.
- **While a river is in flood nobody wades it.** People wait on the bank, or go round by a
  bridge if one leads where they are going. An errand across the river is refused unless a
  bridge reaches it. **Nor walks under the risen water:** while the spring flood is up (and
  rising after its warning) the land within its reach of a river is water too
  (`nat.flooded()`; a bridge and its causeway stand above it). A walk along the bank keeps
  to the water's edge, a place under it is reached from its edge, someone it rose round
  wades out first — whoever stands in it, errand or no errand, drops it and runs for high
  ground — and nobody is sent to gather under it.

### 6.3 Bonds between people (built)

- **At the start** each family has a friend in another, and perhaps a rival. A child starts
  as kin to its parent's family.
- **Bonds grow** from time spent together: a little each second working within call of
  each other (each counts only the few nearest, so a crowd is not everyone's friend), more
  fighting the same foe, dancing at a festival, eating at the same fire, and each chat. A chat
  can turn into a quarrel instead, which costs the bond and spirits; quarrels are likelier
  for the belligerent, for those in low spirits and between rivals.
- **Between allied families** bonds grow half again as fast at work, and a quarrel between
  two of them wears their families' alliance (§5).
- **What bonds do:** friends and kin working near each other work a little faster (a few
  per cent each, up to a cap), and rivals nearby slower. A death grieves those bonded to the
  dead, kin always, the closer the deeper. Bonds carry news: kin and close friends tell each
  other almost everything, rivals nothing (§14.9). Hearing of someone's deed or quarrel
  shifts one's bond with them (§14.9 rule 8).
- **Talk (built):** people talk as they go about their day, not only when idle. Two
  grown-ups a few steps apart (working side by side, eating, at the fire, at an idle act),
  neither fighting, fleeing, asleep or indoors, may fall into a conversation: friends
  sooner, strangers less often, rivals never. It lasts a few seconds while they stay close,
  and their work goes on. When it ends their bond grows, or it turns into a quarrel; if one
  walks off first, nothing comes of it. Seeking someone out to talk, the idle act, remains.
  In 20 seeded games of 12 days a tribe has about 43 conversations, nearly half broken off
  by work moving the two apart, and about 3 quarrels. Before this the idle chat alone almost
  never found anyone free to talk with, and nobody quarrelled.
- **Speech:** people say short things as they live (over a meal, at work, in a chat, in
  grief, wary of a feared place), heard over their heads.

---

## 7. The body's needs

### 7.1 Hunger (built)

- Hunger falls about 0.33 a second (about 30 a day). It falls faster with every step
  walked, half again while carrying a load, and faster for the gluttonous.
- A meal costs 3 food from the stores and fills 30 (38 once the tribe has fire). A
  grown-up eats about 2.3 food a day at rest, about 3 a working day, and 25% more in
  winter.
- **Starving:** with empty stores and hunger at zero, health falls 0.5 a second. The
  starving walk slowly. Tribe-wide shortage raises a famine (§15).

### 7.2 Stores and spoilage (built)

- Food goes into common stores. The village holds 80 and each granary or warehouse adds
  more. Food above the limit rots fast (3% of the excess a second). Below it, food above a
  small reserve still spoils slowly. Pottery, salt, a smokehouse and smoking racks slow
  spoilage.
- **Wood, stone, ores, hides, fibre, herbs and goods** are stored too and do not spoil.
- Everything that enters or leaves the stores is booked by source and use (the food
  ledger), and the books always balance.

### 7.3 Cold and warmth (built)

- In winter and at night the cold takes health from anyone not near warmth: a fire, a
  hearth, a home. Blizzards are far colder. Cloth (the bone needle, hide tailoring) makes
  the cold bite less.
- **Fuel:** in winter the fires burn wood for each person, twice as fast in the dark. With
  the woodpile empty the fires give no warmth until there is wood again.
- **Freezing:** someone losing health to the cold heads for the nearest warmth on their
  own, and returns to work when warm. People weigh a trip's cold before they go (§9.6).

### 7.4 Sickness (built)

- A coughing fever breaks out in hard times (winter, hunger, crowding past 4 in 5 beds
  taken, ashfall) and spreads between people close together. A fever runs its course,
  faster near a fire, a shrine, a healer, with willow-bark tea, or at the hot spring.
  Survivors are immune for a while. Fever can kill the weak.

### 7.5 Wounds and healing (built)

- Health returns slowly at rest, faster near the village with yarrow, dressings, a
  healer's care or bone setting. The badly hurt are slowed until healed (unless bone
  setting is known).

### 7.6 Fatigue and morale (built)

- **Fatigue** rises with work (faster for the lazy) and falls with rest, meals and idle
  acts. Sleep clears it. Above a level it slows work, up to a set loss at 100.
- **Morale** follows the tribe's mood, adjusted by what weighs on or lifts this person:
  hunger, sickness, wounds, weariness, grief, praise for their deeds, friends or rivals
  working nearby. Work speed rises or falls with morale against the tribe's mood.
- **The tribe's mood** (0 to 100) drifts toward a target: about 55, raised by painted
  homes, treasures and recent festivals, lowered by hunger, sickness, recent deaths and
  panic. It sets work speed (0.9× at 0, 1.1× at 100). Births, comings of age, art, trade
  and festivals lift it directly.

---

## 8. Work and production

### 8.1 One formula for every kind of work (built)

A second of work yields

**rate = the method's base × known × the goods it uses × skill × techniques × culture × the land**

- **The method:** what the tribe knows sets how the work is done and its base rate
  (gathering, fields, the plough).
- **Known:** a worker who knows the method works at full rate; one who doesn't works at
  half while they learn.
- **Goods in use:** tools for fields and building, weapons for guarding, medicine for
  healing, as the share of the workers who have them.
- **Skill:** ×1.0 at level 0 to ×1.4 at level 10, on one curve for all work. A career
  holder works their trade faster still.
- **Techniques:** small permanent gains from inventions (smoking meat, bone setting).
- **Culture:** a tradition's lean, up to ×1.2 on one kind of work.
- **The land:** each extra hand on the same patch adds less than the last. Over-harvest
  thins game **[built: herds and nodes deplete and regrow, `regrow`]** and tires soil
  until the patch is rested **[designed: no soil fatigue in the code yet; E.1]**.
- **Also multiplied in:** morale, fatigue, the tribe's mood, weather, darkness.

### 8.2 The kinds of work (built)

- **Gathering:** chop wood, pick berries, hunt deer (then butcher the carcass, which keeps
  a day and then rots; a hunter who hauls a load home goes back for the rest), fish, dig
  tubers, quarry stone and ores, gather finds. A
  gatherer carries a load (10, more with a carrying frame or a pack ox) to the nearest
  drop-off of ours (food also to a granary), then chooses again from where they are. Many at
  one spot spread out along it (a crowd at a shoal stands along the bank).
- **Fields and docks:** a worked field or dock yields far more than one left alone. Three
  hands a field and two a dock. Nothing grows in winter. Silt after a flood and ash after
  an eruption make fields richer for a while.
- **Building:** raising, renovating, upgrading, repairing, laying roads and walls, paid
  from the stores (or a purse: §12) and built by hands at the site.
- **Flax:** a field may be worked for fibre instead of food (flax pulled in the growing
  seasons, stored for the winter's weaving), by the same hands and places as its food.
- **Making:** tools, cloth, pots (made indoors at home, wearing out with use), art (carved
  figurines, beads, painted homes), and rarely a named **treasure** that lifts the mood
  for good. When a home exists, art is done inside it.
- **Services:** healing (a healer with the lore tends a few of the sick near them at once),
  keeping order (§9.1), teaching, the rites, guarding, training (sparring at the weapon rack
  while the tribe is weaker than the biggest band a clan could send), and cooking (cooks at
  a cookhouse feed a number of people each, and those fed eat less for the same fill). Once the
  corresponding civic buildings stand, healing uses the healer's house, order the council
  ring, training the barracks, experiments the scribes' house, and rites the temple, altar or
  shrine. Without one, each keeps its existing outdoor fallback.
- **Tending oxen:** pens hold a small herd. An ox goes with a gatherer (+50% load) and
  gives milk while cared for. Neglected oxen won't carry and eventually break out. A herd
  left without fodder loses an ox to the pot.
- **Exploring and searching:** scouts walk to unknown land. A search party combs a kind of
  place for a kind of find.

### 8.3 Goods wear (built)

Tools, cloth and pots belong to individual households or the commons and wear
with use. Their coverage of the workers who need them multiplies the work they serve, so
making them is upkeep charged to that work's need.

---

## 9. Choosing work: the society model

*The derivations — channel values, the price formula's terms and their fit, keep and civic
— are society.md's (§4–§8, and §10 for the needs); this section keeps the behaviour only:
what a person, a Steward or a career does under them. Where the two files overlap, society.md
is the model and this is the rule.*

### 9.1 Nine needs (built)

Food, shelter, warmth, health, safety, order, knowledge, comfort and spirit. Each has a
**demand** (what the tribe needs, in its own unit), a **supply** (what hands, goods and
buildings provide) and a **coverage** = supply ÷ demand.

- **Food** has two coverages: **now** (the stores and today's yield against today's
  eating and a reserve, never more than the stores hold), and **the horizon** (the stores
  carried day by day from now through the next lean season: spoiling, the yield to come in,
  the eating out, and no more kept than the stores have room for, the rest rotting; the lowest
  day's coverage). A harvest past the stores' room does not carry the winter: granaries do.
  The reserve guards against a day's chance (a failed hunt, a meal and a birth on a lean day),
  not the season, which is the horizon's: two days of eating for a band of twenty, less as the
  people grow, by √(20 ÷ people), since many hands' intake varies less from day to day (a
  town of 460 keeps about 0.4 of a day). A reserve of two days at any size held a town's stores
  full all winter, so 170 of its people foraged in the snow with the winter already stored.
- **Benefit** of a coverage C is 1 − (1 − C)² below 1, and 1 at or above it: the first hand
  on a need matters most, and a covered need is worth nothing more.
- **A shortfall acts in two ways only:** a smooth penalty through the channels the need
  feeds (below), and, past a floor (coverage about 0.6), a rising chance of a hardship
  (famine, an epidemic, strife, a raid that breaks in).
- **Six channels:** mortality, growth (births, departures, migrants), labour (sick days,
  work speed), consumption, losses (raids, fire, rot, forgotten methods) and contentment
  (mood).
- **Scale.** Some needs grow faster than people:
  - Order's disputes start past about 50 people. An informal keeper's reach shrinks past
    about 150; an institution's doesn't.
  - Sickness rises with density and crowding.
  - Safety rises with the tribe's wealth.
  - The walk to work lengthens as the worked land spreads.

### 9.2 The price of a hand (built)

A need's **price** is what one more hand there gains the tribe:

**price = the need's value × the people it affects × the rise in benefit one more hand gives**

It falls to zero as the need is covered. The value of a need is the sum of the values of
the channels it feeds, weighted by how much it moves each one. Food's price sums its two
windows (now and horizon), each with its own channels, so food is not counted twice. The
Council's policies set the channel values.

### 9.3 Each person's choice (built)

A person choosing work weighs every job by

**worth = price × their own productivity at it × (keep + (1 − keep) × civic) + taste − cost**

- **Productivity:** their skill, method, tools and career at that work.
- **Keep:** the share of the work's worth their family keeps (§12). **Civic:** how much
  they care for the commons' gain. Civic is high in a band and falls as the tribe outgrows
  face-to-face size; order and devout traits raise it.
- **Taste:** their calling, traits, friends and kin at the same work, and the family's
  trade.
- **Cost:** the walk, the risk to life (§9.6), and fatigue for heavy work.
- **Materials (built):** a material is priced by what it makes. A hand pulling flax is worth
  the cloth its fibre lets the makers make: what one more piece of cloth gains, reckoned as if
  the fibre were in hand, per fibre a piece takes, while the pieces still wanted need more
  fibre than is in store and coming in. So an empty store of the material no longer shuts the
  good out: it sends hands to the material.
- **The walk (built):** walking costs time and food. A gatherer walks there and back once a
  load, a field hand or a builder once a stint; work at home or in the village walks nothing.
  The share of a trip spent at the work itself, set against the mean of those already at that
  work (whose walk the measured rate already holds), scales the person's productivity there,
  and the food the walk burns counts whole, as the time to gather it again. So the same price
  pays the one living by the trees more than the one across the village, and as the near
  places are worked out the mean trip lengthens, the measured rate falls and work nearer home
  wins. Distances are from round the person's home to the nearest place within the Steward's
  reach, reckoned once a tick per patch of land.
- **Unpriced choices:** leisure (rest, crafts and rites taken up idly) and a family's own
  projects. A low keep or civic lets these win.
- **A soft choice:** people mostly take their best work, not always. The chance of a job
  falls off with how far its worth is below the person's best. The draw comes from the
  world's seeded chance, so it is the same every time.

### 9.4 The Steward (built; the later postures designed)

A Steward is one person with one round to spend. The office's power over work never changes:
it names work for a hand that would not have chosen it, and it holds a standing aim the tribe
works toward. What changes is how far one person's attention reaches against the number of
hands and the number of things already accounted for — and, later, whether the player hands
that office part of the Council's layer (§17.1). The society model does the
accounting (§9.3), and what it accounts for grows with the tribe: **civic**, the share of an
idle hand the Steward may place, falls as the tribe outgrows face-to-face size; **keep**, the
share of a hand's worth its family keeps, rises with each level of settlement (§12.1), so a
household's own work pays it; a **career** holds its trade while it pays its holder best
(§9.5); the **market** prices what families make for one another (§12.7); and **law and
records** hold what a memory cannot (§11.1). The office is pressed from both sides at once:
more hands to reach, and fewer hands that need reaching.

**Two ways to spend the office's attention on work.**
- A **placement** is exact and short: one person, one round, one named job — gather food, cut
  wood, build this site, keep this watch, perform the rites, rest. It overrides the person's
  own choice until the job ends or is changed, and it is shown as what it is: the person's
  sheet names who set their work.
- A **brief** is blunt and standing: the reserve to keep back, which need to lift when
  several go unmet at once, which public work is wanted next, which specialist places are
  kept filled, which crews must be exact (a wall, a gate, a hunt, an outpost's first fire),
  and which settlement's need ranks first. Everyone then chooses their own work within it.

An office may hold only so many live directives at once — a placement, a standing aim, and,
where it holds a mandate, each policy choice (§17.1) alike counting one — and the share of
the round's idle hands it may place is civic. Institutions add to that count — a code that
can be read, records that outlast a head, a council that may be asked — but the tribe adds
hands faster than institutions add directives. So the office's hand on the tribe's work, the placements it
makes per grown-up per round, falls from nearly all of them to a handful as the tribe grows,
and the reach it keeps is spent on the brief. **That fall is the whole of what changes by
itself.** The one thing still switched is who holds the widest lever — a mandate, below — and
that is the player's decision, not something the tribe's size does to the office.

**At any size, the office places a hand where the price is late, blind or absent:**
- **Late:** the price is read a round or a day at a time, while a raid at dawn, a flood
  rising, a birth, or a beast in the open is now.
- **Blind:** what no price sees — the danger one family remembers and another does not
  (§14.8), a walk nobody has worn yet, the season past the horizon window, what a person
  knows of their own ground and their own kin.
- **Absent:** work that pays nothing in any need — a burial, a watch, an open gate, a rite.

**The three postures.** They describe one office at three ages; the levels say where each is
usually right, not where anything flips.
- **Band: the office is the price.** Nearly every idle hand is placed every round (the share
  is civic, high in a band), one after another, each where price × that person's productivity
  is greatest. The brief is not written, because it is the same for everyone and obvious. The
  Steward also calls an idle person to a chore that needs someone now, and lays out the next
  improvement (§13.3). (built)
- **Camp and village: the brief is written.** One person can no longer know every hand's
  circumstances, so the office stops placing routine hands and holds the brief instead; the
  society model allocates ordinary work within it, and placements go to the late, the blind
  and the absent, and to the crews that must be exact. A placed person is still counted
  before the next is placed, so an early placement changes what the next one is worth.
  (designed)
- **Town, city and outposts: the brief is an institution.** The office's day is mostly the
  brief, the commons' purse and the settlements ranked against each other: which capacity to
  buy next (walls, roads, granaries, a market — by expected public gain, §12.3, §13.3), what
  a settlement short of something must be sent, and what to tell the Council the tribe lacks.
  Families, careers and the market do the producing. Policy stays the Council's layer
  (§17.1); at this posture, once the Council can grant and record one, the player may hand
  the office part of that layer as a **mandate** — a named list of policies, granted and
  revoked by the player, and written down so that it outlives the Steward who holds it. So
  the progression finishes here: in a band the office places nearly every hand itself, at a
  village it sets the aim, and at a town it may also set the policy — while the player's
  main lever shifts from each person's job to the mandate that holds the office (§17.3).
  Within that mandate the office chooses as the chieftain would: by the binding constraint,
  at the cost any Council choice costs. A choice under a mandate spends one of the office's
  directives, so an office that runs policy runs less of the rest. (designed)

**A brief or a mandate outlives a head only if it can be read** (designed). A Steward strong
in lore sets the reserve and the order of needs nearer what the binding constraint asks; a
weaker one leaves work for the price to correct. An uncodified brief dies with its holder as
any method does (§11.1), and the tribe falls back on the price alone until the next Steward
writes one. A mandate works the same way: written — a code, a charter, the elders' record —
it binds the next Steward, and unwritten it lapses with the head and the Council holds its own
policies again.

**A mandate is a capability of the office, not a placement wearing its coat.** It moves a
value every hand is priced by, through the same named operation the player uses, so it buys no
choice the tribe has not unlocked, no cheaper mood for the change and no shorter settling day.
Three limits keep it from being a second government: the office cannot widen its own mandate;
it cannot undo a choice — its own or the chieftain's — before that settling day is out; and
each choice is recorded with who made it, so what the office did is read off the Council's own
panel rather than guessed. What
the office does bring is its own reading of the binding constraint and its own lean, so a
martial Steward drifts a tribe martial and a devout one devout (§11.7). That drift is what a
mandate costs: the office aims the tribe by what it can see, and the player pays for not
having aimed it.

**The hand-off runs both ways, and the test is the same.** A shortage the price already sees
needs no placement: people move to food by themselves. What pulls the office back down to
placements is a price that has just gone late, blind or absent — an unknown beast becoming
common talk, a crew that must be exact, a settlement to be founded, a reserve the horizon
cannot see — and what lets it go again is the price doing its work. The posture is therefore
a description of an office's day, never a state the game enters: no population is a
threshold, and a tribe that grows from a band into a village in one generation passes through
the change without a step in it.

**Toward a town that works indoors (designed, in this order).** A grown town still sends
most hands into the open, walking far, because the prices that would bring them in were
missing; the office can step back only once they are there:
1. *The walk is priced* (§9.3, built): a person's own trip, in time and food, enters their
   choice, so a near workshop beats a far bush whenever the prices allow.
2. *Inputs are priced by what they make* (built): fibre (flax at the fields) is worth the cloth
   it makes, so a good in want is never shut out by an empty store of its material; a weavers'
   hall weaves fibre and a tannery sews hides, the makers go to a workshop whose material is in
   store, and a workshop is raised only for the makers its material can keep. Wool from flocks
   waits for a flock animal and its fold.
3. *The winter is stored* (built): the autumn rush fills the stores for the horizon, spoilage
   counted, so a healthy winter is lived on them, the hands at the winter workshop (§12).
4. *The office steps back*: civic falls with the level, and the Steward's placements go to
   the late, the blind and the absent and the crews that must be exact, with the brief as plain
   data (the reserve, the need to lift first); the mandate (§17.1) waits.

**How we would know it works** (to check once the later postures are built): placements per
grown-up per round fall as the tribe grows while coverage holds — no need sits below its
floor that the price could have met — and output per head does not fall as the office's hand
is withdrawn (§12.6). A second, quieter measure: the share of placements that changed the
person's own choice, which is the office's real influence, and should stay near all of them.
A third, once a mandate exists: the culture values should drift toward the lean of whoever
holds the widest lever, so that a tribe run by its Steward ends unlike the same tribe run by
its chieftain — and that difference should be visible in the end structures the emergence
report compares, not argued about.

The Steward hands out no work in the night hours, decides routine matters if allowed (a
standing answer is a brief item like any other), and lays out improvements (§13.3). Chores
that need someone now (herding the oxen, a burial) go to whoever is idle or at an idle act
before anyone at work. **The offices:** the Steward and the War Chief share one slot at
first; the Tribal Code or the Council of Elders opens a second.

### 9.5 Careers (built)

A calling grows from the work a person does. When the tribe has the know-how for a trade
(the spear, pottery, a pen) and people to spare, the one most drawn to it takes it up:
woodcutter, hunter, shaman, artisan, warrior, farmer and more. A career holder works their
trade faster and goes to it by themselves while it pays them best.

### 9.6 Weighing an errand (built)

Every errand that takes someone away is weighed before they go and while it lasts:
- **Cost:** the walk there, the work, and the walk back to the nearest warmth.
- **Risk:** the cold over that time (the night and an announced blizzard counted), and
  beasts and dens known near the place.
- **Outcome:** what it is for. Need raises the risk people accept: with the food stores
  nearly empty they go further for food.

- **Remembered danger:** the danger their family remembers of the place, much less where
  others are working (§14.8). An errand that can wait is not run alone into a place feared
  enough; needed gathering is only made dearer.

Rules that follow from it:
- Places a person can't come back from are left out.
- A person turns back at the point of no return.
- Nobody goes near a hunting sabre-tooth, nor runs to tend someone in danger.
- Nobody crosses a flooded river.

---

## 10. Population

### 10.1 Births (built)

- A child is born every 45 seconds for a small band, faster as there are more grown people
  (one more for every 8). Births happen only:
  - while there are free beds (tapering past 4 in 5 taken);
  - while the stores hold a reserve that grows with the people;
  - while the food horizon is secure.
- Births run at half rate in winter and slower when the mood is low. Each birth costs food
  and lifts the mood.
- The parent is a grown person where there is a bed, drawn first from families whose own
  home has room, and the child joins the parent's family and wears its colour (§5).

### 10.2 Newcomers (built)

- Wanderers ask to stay at a camp that eats well, is in good heart and has beds free (a
  decision for the player or the Steward).
- Families from an allied or vassal clan move to us while we have beds to spare.
- A beaten clan may be taken into the tribe (§16).
- Newcomers bring modest skills and their own traits and ways.

### 10.3 Departures (built)

A family whose head or most of whose grown-ups are in despair asks to leave, and leaves
together; one member alone in despair founds a branch instead if there is room (§5). The
chieftain is asked. A faithful group may leave in a schism, and a big tribe in low spirits
for long may rise against its leaders (strife) (§17.2).

### 10.4 Moving between our settlements (built)

When a settlement is crowded (4 in 5 beds taken) and another of ours has room and a fire,
someone moves across, one at a time, by day. No new outpost is founded while one of ours
still has room.

---

## 11. Knowledge, skills and culture

### 11.1 Methods (techs) (built)

- A method is found by **practice**: insight grows while people do the related work
  (felling and hunting toward stone tools, nights by the fire toward friction fire, rites
  toward totems).
- It is found sooner under **necessity**: methods that relax the constraint now binding
  the tribe come faster.
- Landmarks and finds can seed an idea. Lore can finish one early. A neighbour clan can
  teach one. The person who practised most is its **inventor**.
- **Knowledge lives in people.** A method found is known at first by those near its
  inventor (a method taught by a clan, by those at home). It spreads like news (§14.9): from
  those who know it to those near them, readily between kin and friends, slowly between
  strangers, never from a rival. Children learn it at the fire. Someone who doesn't know a
  method works it at half rate.
- **Oral loss:** a method dies with its last keeper, unless it has been codified
  (megalithic totems, the Tribal Code).
- **Eras:** the methods known set the tribe's age (three, and the ladder past bronze).
  Each new age brings a culture-defining dilemma and a new building style.

### 11.2 Inventions (built)

Everyday inventions (medicine, tools, daily goods, foods from a culture) come from
tribe-wide practice of particular work once their prerequisites are met. They act as
**techniques** (a permanent factor) or **products** (the know-how to make a good that
wears).

### 11.3 Skills (built)

- Work gives experience in its skill, and a trade done all day climbs fastest. A level
  takes more experience than the last.
- Past a rank's band a skill waits, full, for the next rank's trial (§11.5).

### 11.4 Skills fade when unused (built)

- After a grace period without use (six game days), a skill slowly loses experience, more
  slowly at high levels. When the experience is gone, it drops a level. Lore fades slower
  than the rest. A weapon's mastery fades the same way.
- **The floor:** it never falls below the lowest level of the rank the person holds, nor
  below 80% of the highest level it ever reached. A weapon once mastered stays mastered.
- **What never fades:** ranks and the tribe's methods. Grown-ups only: a child's skills
  wait for them.
- A specialist keeps rising in their trade while their other skills settle at their floors.
  Measured over three 120-day games: a grown-up's mean level 1.27 → 0.80 with fading,
  and their best skill stands further above their second (0.92 → 1.26 levels).

### 11.5 Ranks (built; storyteller layer)

Past level 4, skills rise in ranks won by deeds: Proven (levels 5–7) and Master (8–10).
The trials are deeds such as slaying a wolf, sealing a treaty or teaching a pupil.

Ranks open things:
- **Proven crafters:** upgrades, renovations and bronze.
- **A Proven forager:** calves.
- **A Blooded warrior:** a war party and the War Chief.
- **A lore Master:** keeps secrets from dying out.
- **A Master trader:** treaties that last longer.

A rank once won is kept.

### 11.6 Weapons (built)

- Everyone starts with a club. The tribe invents the spear, the hafted axe, the sling and
  the bow.
- Each person has a knack for each weapon from birth: the bold lean to clubs, spears and
  axes, the cautious to slings and bows.
- Mastery of a weapon rises with blows, kills, hunts and sparring, faster with a knack.
  Higher mastery hits harder, quicker and more often critically.
- People carry the weapon they are best with, unless told otherwise.

### 11.7 Culture (built)

- Four values drift with what the tribe does: martial/peaceful, spiritual/practical,
  settled/roaming and ranked/communal. The Council's standing policies drift them daily.
- At ±35 a value adopts a permanent **tradition** with a bonus.
- Culture shapes newborns' temperaments.
- A **culture pack** (a historical or legendary people) adds its own inventions, foods,
  finds, people, events and tales through the same rules.

---

## 12. Wealth: purses, homes and goods

### 12.1 Pay (built)

Each work round, a hand's work is valued at what it brings in at the trade prices. The
worker's household keeps a share, **keep**, and the rest goes as tribute to the **public
purse**. Keep is set by level (a band 0, a camp 0.1, a village 0.3, a town and city 0.6)
and moved by the Council's tribute policy. The household is the family, and its purse is
shared by its members (§5).

### 12.2 What a purse buys (built)

1. **A home of its own.** When a home is raised, the household that will live in it pays
   its share and owns it. A household whose home is full and whose purse holds 1.5× the
   cost enlarges it by itself.
2. **Workshops and taverns** that pay back over their life. Makers who use another
   family's workshop pay its owner a fee.
3. **Goods:** tools, cloth and pots, owned and worn by use.

### 12.3 Public goods (built)

Walls, roads, granaries, the council ring and temples are paid from the public purse by
their payback against their cost. Safety's price rises as rival bands grow, and the walk's
price as the town spreads, so walls and roads come when they pay.

### 12.4 Prices (built)

- **Public needs** are priced by the model (§9.2).
- **Private goods** are priced by trade: the price rises when more is wanted than offered,
  and falls the other way, within bounds.

### 12.5 Inequality (built)

- Purses spread apart with keep. The Gini of purses is measured over families, and per
  member.
- **Envy:** once households keep a share, a grown-up's spirits fall the further their
  family's purse is below the mean, the tribe's mood falls with the Gini, and order is
  needed more (watched work matters more where some have much). Envy is what makes a poor
  family despair and leave (§10.3).
- A rich family may fund a shrine with its name on it (a dilemma), and a large tribe whose
  purses are far apart grumbles to the Council (a dispute).
- Disputes over land arise once the plough is known and purses have grown apart.

### 12.6 Wealth and the standard of living (built)

- **Wealth** is what the tribe has: its stores and goods at the trade prices, its buildings
  at their cost, its treasures, and its knowledge (each method's worth times the share of
  the people who know it). **Output** is what comes in a day at the same prices, per head.
- **Comfort's good** is made by crafts. Each level wants more of it per head, and it is used
  up day by day.
- **The standard of living** is how well the everyday needs are covered on average (food
  today, beds, comfort, spirit, health, order). It sways the tribe's mood.

### 12.7 The marketplace (built)

- **Trade is measured.** Every good that changes hands for money is trade: a piece the
  stores hand out to a household that pays for it, a piece sold over a stall, a maker's fee
  to a workshop, a tavern's drink. Its worth a day, smoothed over three days, is the
  **turnover** (`marketplace.gd`, `sim.mkt`). A band, whose households keep nothing, has none.
- **A market is laid out when there is trade enough.** The planner lays out *market stalls*
  on the plaza once the turnover passes a set amount a day (the condition `trade_above`).
  As it grows, the market grows with it: a *market square* round a well, then, in the second
  era, a *grand market* round a market hall. Each stage is an upgrade made in place on the
  same footprint. A tribe has one market. It grows rather than another being laid out. The
  plan prices a market like any building, by how short its need is. Each stage carries so
  much trade a day (20, 60 and 200), and the price is comfort's value times how far the
  turnover has outgrown what the market carries: none while it carries it all, so a market
  grows only when business outgrows it. The player can also lay one out from the build menu.
- **Makers sell over its stalls.** A maker with no workshop of their own takes a free stall
  by day (a market has 3, 6 or 10). There they work a little faster than at home, since no
  time is lost hawking from door to door (×1.15, ×1.2, ×1.25). Each piece they make is sold
  there and then to the household that wants it most and can pay: whoever owns least of it
  (a tool to those at the work it serves first), not of the maker's own family. The buyer
  pays what the stores would charge (its price times the share households keep), and pays
  it to the maker's family. A tenth of it is the market's dues, to the public purse. A piece
  nobody wants or can pay for goes to the stores, as from home. At nightfall the stalls
  close and their keepers go home.
- **Presentation:** the market is drawn at its stage (3, 6 or 10 stalls) and its standing. A
  few of the stallholders are drawn beside their stalls (at most 1, 2 or 3; the rest are
  inside, as at a workshop). A few shoppers stroll from stall to stall (at most 2, 2 or 3),
  more as the turnover grows and none at night. They are not people of the simulation: who
  buys is decided by the rule above. People are drawn larger than life, so a full market would
  hide its own stalls. A few figures stand for the rest. The building's panel
  shows the stalls taken, the trade a day and what sold the day before.
  `soc.summary().marketplace` gives the same to a game master.

---

## 13. Settlements and buildings

### 13.1 Levels (built)

One ladder for each settlement and the tribe, climbed in order by people, beds and the
methods in use. The one source for every size and gate is `config/society.json` `levels`:
`reach` is what the game asks for at that level (below); `N` is the model's population
size, what the calculator's share table (society.md §6) is solved for — two readings of
the same rows, not two numbers.

| Level | Reached with |
|---|---|
| Band | (the start) |
| Camp | 35 people |
| Village | 16 beds, a field and a fire |
| Town | 150 people, a longhouse, a granary and a shrine |
| City | 500 people, a temple, a stone wall and a trading post |

Each level has a **binding constraint**, the ceiling the tribe grows to until the next
level's methods relax it:

| Level | Binding constraint |
|---|---|
| Band | wild food within reach |
| Camp | the winter and its stores |
| Village | the walk, as fields spread; sickness where beds lag |
| Town | order past about 150, and safety |
| City | the land in reach again, and the winter at scale |

A settlement takes a name of its own when it first rises past a band.

### 13.2 What buildings do (built)

A building is one of two things, never both:
- a **capacity**: beds in homes, the stores' room, a fire's warm places;
- a **multiplier**: a wall multiplies each guard, a temple each shaman, a workshop each
  maker.

What a building does for the people around it is its role (warmth, gathering drop-off,
haven, sleep), and rules ask for the role, never for a building type.

### 13.3 What gets built (built)

- **Improvements** (homes, granaries, fields, shrines, pens, warehouses, a smokehouse) are
  laid out by price: what the need least covered calls for, while it pays. What the Steward's
  brief wants is laid out first, and the price orders the rest (§9.4). One site at a time,
  paid from the stores, keeping some wood back.
- **Buildings that lend an effect** while one of ours stands (a healer's house: the hurt and
  the sick mend faster; a bathhouse: mood; a scribes' house: insight and lore; a mill: the
  fields' yield; a bakery: hunger grows slower; barracks: defence; an archery range: attack and
  the hunt; a smokehouse, a trading post) count once per kind, and are lost with the building.
  The planner prices one by the need each effect serves, the effect's size and how short that
  need is (health: the share of the people sick or hurt; food ahead: food security; knowledge:
  the methods not yet known); one standing, a second is worth nothing.
- **Workshops** (potters' yard, weavers' hall, carpenter's shop and smithy for tools, tannery
  for clothes) are a household's venture: raised when the makers at their good would pay it
  back, the makers working there faster and paying the family a share. Each works its good
  from a material (cloth: a weavers' hall from fibre, a tannery from hides), and a workshop is
  raised only for the makers that material can keep at work: what comes in a day and the store
  spread over the payback days. A maker goes to a workshop with room whose material is in
  store, else works at a stall or at home from the good's own material.
- **Placement:** zones (homes, fields, the plaza) on rings round the fire or a grid of
  streets, with fields toward open land. Homes are laid out clear of the spring flood.
- **Outdated kinds** are no longer raised and are put out once others serve what they
  served.
- **The player** may also place buildings, walls and roads; renovate (the new age's
  style), upgrade (a hut into a large hut, a shrine into a temple) or demolish (half the
  wood back).
- **Walls** are chains of pieces with gates. Stone walls give those inside +6 defence and
  can't burn. A broken piece is a gap until repaired.

### 13.4 Shelter (built)

A home holds as many sleepers as it houses. Those who don't fit sleep by the fire on a
bedroll. Those under a longhouse's roof grow closer night by night.

### 13.5 Outposts (built)

- **Founding:** an outpost is founded on the frontier by a settle Task Contract: the
  chieftain picks a leader, who plans the crew, the march and the building (§18), and the
  crew raises the first fire and homes. The overpopulation dilemma offers one. No new
  outpost is founded while one of ours still has beds to spare.
- When a home stands outside a defended village or outpost, the planner tries to extend the enclosure from a nearby wall piece. An existing gate connects the two quarters, or the settlement pays to open one in that piece. The new walls and outer gate cost timber or stone by length and need builders. The planner waits while local walls are unfinished or breached, or when the new line would cross water or buildings.
- At an outpost, builders try home sites close to the fire, within the settlement contract’s palisade radius. When those sites are occupied, obstructed or flood-prone, they use the ordinary settlement layout.
- **Life there:** an outpost's people live, eat, sleep and work there, around its own fire. People move across when one settlement is crowded and another has room
  (§10.4). News crosses only with someone passing (§14.9).
- **Merging:** two of our settlements on the same land that come close, or whose built-up
  ground meets, become one. The village always stays; of two outposts, the one with more
  people. The other's families make the one that stays their home, and its buildings count
  toward it.

---

## 14. Danger and fighting

### 14.1 Beasts (built)

- **Wolf packs** come out at night, mostly in autumn and winter. They pick off stragglers
  away from fires and groups, and leave after a kill or at dawn.
- **Sabre-tooths** live in dens and raid the village every few days. A sabre-tooth hunts
  by stealth: it looks for someone alone (no grown-up near them, not by a fire, not
  indoors), creeps up on them unseen and springs from close, its first blow harder. With
  nobody at hand it holds them down: they can neither run nor strike back, and its bites
  kill them in a few seconds unless someone comes to grips with it first. While
  it creeps, nobody knows it is there (no alarm, nobody steers clear, nobody is sent
  against it) unless a lookout has spotted it. It lets someone be once they are no longer
  alone, slinks off when two or more come while it mauls someone, and after a kill goes
  home sated. Struck, it turns on whoever is near.
- Predators ignore people asleep indoors and won't follow anyone into a fire's light.

### 14.2 How many answer a threat (built)

A threat is worth a number of hands: its health times the blows it deals, against the
same for those sent. A wolf pack is worth a couple, a war band a handful.

**Who goes:** the best by arms, health, temperament, trade and kinship to whoever is
attacked, and by the walk. Children, the hurt and the sick keep away. A threat met once
is not met again by every person it strikes.

### 14.3 Reactions (built)

When something happens near people, they drop their work, answer it, and go back to the
work after. The responses are cover, aid, flee, fight fires and defend.

**What each event calls for:**
- **An attack:** the squad it is worth answers, at most three in the first rush.
- **An earthquake:** everyone runs into the open.
- **A wildfire:** grown-ups beat out the flames; children flee.
- **A wound from nature:** neighbours dress it.
- **The fire mountain trembles:** everyone on its slopes flees.

### 14.4 A blow (built)

- Attack against defence, with the weapon's reach, speed and critical chance, and
  mastery.
- **Self-defence:** someone hit fights back within a couple of seconds. They flee below
  22% health, except the belligerent. Children and scouts always flee.

### 14.5 Hunting dangerous beasts (built)

Against a sabre-tooth:
- **The approach:** a band musters out of reach and charges together when all are there.
- **The fight** is a battle (§14.7): the beast is a side of its own, ringed by up to six,
  struck harder from its flanks; the badly hurt step back while the others keep it busy,
  and the beast fights until its nerve breaks.
- **Archers** shoot from range.
- **Nobody fights one alone unless a match for it:** someone alone runs to the others and
  calls for help.

### 14.6 War (built)

**A rival band's doctrine follows its age:**
- **First age:** a rush on the camp.
- **Second age:** a planned raid. The band musters out of sight while a scout watches us,
  turns back if we are ready, and otherwise strikes at dawn.
- **Third age:** a feint at an outlying field or pen, then the stores.

**Our side:**
- **Spotting the band:** a band is seen by anyone near it, by its tracks, or from a
  lookout tower.
- **When it is seen:** the children hide. The War Chief draws up the hands it is worth
  between it and the village, with a reserve at the stores from the second age.
- **Countering:** chasing down its scout makes the band come blind. Killing a raider who
  carries food takes the food back.
- **What raiders go for:** what lies outside the wall first (fields, pens, outlying
  buildings), before they break in.
- **The end of the fight:** a band leaves together, beaten or with its spoils.

### 14.7 Battle (built)

After contact a fight is a battle, not a blob of duels:
- sides made of groups, with formations, cohesion, morale and a commander;
- flanks and fronts, rotation of the tired, rallies and breaks;
- withdrawal at a cost;
- a chronicle of the battle in chapters.

Position, formation and cohesion decide effectiveness and casualties, which move morale,
which moves the commanders' decisions and the outcome. Banners mark leaders, the tide
bar shows each side's morale and numbers, and the chronicle records the turning points.

**Built, phase 6.** The wounded go down instead of dying, are carried out by a friend,
bleed out if left, and are finished by the victors if their side lost; this is behind a
switch, off by default and on with the skirmish and heroic presets. Wolf packs are fought
as battles. Since then, so is the tiger once a band has closed with it (§14.5). See
the [battle phases](battle.md#9-phases).

### 14.8 Remembered danger: how the people adapt (built)

Without this, the tenth person a saber-tooth takes at the berry patch changes nothing that
the first did not: people keep going out alone to the same places, and the tribe never
deals with the beast. The same holds for a clan that raids the same fields again and again.
The rules below make experience change behaviour. No rule says "walk in pairs" or "hunt the
tiger"; those follow from danger remembered, weighed and priced like everything else.

1. **The tribe remembers where people were hurt.** Each time a beast or a raider strikes one
   of ours, the spot is marked as dangerous; a death marks it much more. The mark belongs to
   its kind of danger (a beast of a kind, a named clan's raiders) and to the beast that did
   it, if one. Marks near each other merge. A mark fades by half every few game days, so a
   place is feared for a while after an attack and forgotten if nothing more happens there.
   Each family remembers what it has seen or been told (§14.9): the family of the one struck
   and the families of those who saw it know at once, the others when the news reaches them.
   What is
   learned also spreads beyond the spot: out in the wild, away from the village, a share of
   every mark counts everywhere, because the tribe learns what a kind of danger does (a
   saber-tooth takes those alone in the wild), not only where it did it.
2. **What is remembered is known; what is hidden is not.** People weigh danger only from
   what they could know: the marks, and a beast or band in plain sight. A saber-tooth
   creeping up unseen does not enter anyone's reckoning until it springs (§14.1).
3. **Weighing an errand counts the danger, and company lowers it.** Choosing where to work,
   a person adds the danger their family remembers of the place to the trip's cost, as if the place
   were further away. The danger counts much less where others are already working within
   call (company), and less for one in need (what the tribe lacks is fetched at more risk).
   For an errand that can wait, such as scouting, a place beyond a limit is too dangerous to
   go to alone at all. Work the tribe needs, such as fetching food or firewood, is never
   refused for remembered danger: the feared places are the last it goes to, and with others
   when it can. So after attacks people stop
   wandering alone into the feared places and cluster with others where they do go; and
   since a stalker goes only for someone alone, clustering is what keeps them safe.
   What the tribe decides together (rules 4 and 5) reads what is common talk: what the
   families of most of the grown-ups have heard.
4. **Safety gets a price from the losses.** Danger remembered round the village lowers the
   tribe's safety coverage. Watchtowers and walls are priced by safety's shortfall
   (§9), so mounting losses make them worth building.
5. **A beast that kills is hunted down.** A beast's own marks are the losses it is expected
   to cause if left alone. Averting them is worth the value of the lives at stake; the
   hunt costs the hands it takes for the trip (the squad the tribe would send against it,
   §14.2) at what a hand is worth elsewhere right now. When the losses averted outweigh the
   cost, a hunting party of at least three (led by the War Chief if the tribe has one) goes
   after the beast, wherever it is, as long as it can
   be tracked (not while it creeps unseen: after a kill it goes home and can be followed).
   A hunt sets out by day, and only with those whose trip there is safe from the cold and
   the flood (§9.6).
   The party follows a wounded beast that flees, for half a day, rather than letting it go.
   The squad musters and charges as a band (§14.5). A beast that has hurt nobody is left
   alone; a man-eater is hunted.
6. **Raids, the same way.** Marks left by a clan's raiders make people wary of the fields
   and paths where they struck and raise the price of towers and walls. Striking back at
   the clan stays a choice of the chief (war, §14.6), not of this rule.
7. **Lasting habits (built).** Losses that keep coming make the tribe wary, and enough
   wariness becomes a habit that outlasts the memory.
   - **Wariness:** each kind of danger (beasts, raids) has its own. Each death adds one, but
     only once it is common talk (§14.9), so one family's grief alone makes no habit; wounds
     add nothing.
     Wariness fades much more slowly than the marks: by half every two game years.
   - **A habit:** when a kind's wariness reaches three deaths, the tribe takes up its habit, with
     a celebration and a line in the chronicle like any tradition. It is kept for good,
     even after the wariness fades.
   - **Never Walk Alone** (from beasts): out in the wild, being alone always carries some
     danger, fresh marks or none, so people keep seeking company there.
   - **Watchful Fields** (from raids): safety round the village never counts as fully
     covered again, so watchtowers and walls keep their price.
   - In 10 seeded games of 30 days (nearly four game years) one tribe took up a habit
     (Watchful Fields): two or three deaths to beasts in a game, spread out and fading,
     rarely make one. A habit marks a tribe hit again and again.

**How we know it works:** a beast's first kill cannot be foreseen, so the measure is what
comes after it: the kills a beast makes after its first, and how many beasts are hunted
down. In 20 seeded games of 12 days, with and without the memory and otherwise the same:
all the saber-tooths' kills 39 → 36, tigers slain 57 → 70 (17 hunting parties, 9 of their
beasts slain), all deaths 49 → 39, famine in 7 games → 4; the people at the end 243 → 233
(fewer births: safety costs hands). Repeat kills by the same beast were rare either way (4
of 39 → 4 of 36): nearly every kill is a beast's first. (An earlier count of 15 → 11 pooled
beasts of different games that shared an id.) The metrics' adaptation report keeps these
numbers in view on every run (repeat share, news's time to common talk, hunts and beasts slain
after one), with bands, so a change that breaks them is flagged. A game master can read
the remembered danger (where, of what, how strong, the hunts called) and add or clear marks.

### 14.9 Gossip: how news and ideas spread (built)

The tribe has no one mind. What it knows, each family knows for itself, from what its
members saw and what they were told, and news travels from family to family by word of
mouth, along the ties between people. This is the carrier for anything a family can learn
from another: where people were attacked (§14.8) is the first kind of news, a good name or
ill fame (rule 8) the second; others (a rich find) can ride the same rules later.

1. **A family is the unit that knows.** What one member saw or heard, the whole family
   knows, since they share a hearth. People of different families must meet to share it.
2. **Witnesses know at once.** The family of the one it happened to, and the families of
   everyone close enough to see it, know it from that moment.
3. **News passes when people meet:** working near each other, eating at the same fire,
   and above all talking (§6.3). Each meeting gives a chance for each piece of news one of
   them has and the other lacks to pass, per second of the meeting: talk most, meals next,
   working side by side least. A conversation is a private channel: while two talk, news
   passes between them alone, and nobody near overhears it. Measured against no
   conversations (20 seeded games of 12 days): births fall (in steward games 47 → 32),
   because fame and trust travel further; deaths 35 → 47 on those seeds but level on 20
   others (49, 49), within the games' spread. In camp (off work at home: eating, idle, at an idle act) each
   person talks every second with someone else in camp, picked at random: this is where
   those who work apart hear each other. (A **small-world assumption**: camp talk ignores
   hearth proximity, so news and methods go homogeneous at any size; if knowledge pockets
   across families should ever matter, weight it by hearth proximity — measurable as
   gossip's time-to-common-talk rising with size.) People of an outpost live, eat and work there, so
   its news reaches the village only with someone who passes, and the other way round.
4. **Trust follows the ties.** The chance grows with the bond between the two: kin and
   close friends tell each other almost everything, strangers some of it, and rivals
   nothing. So news runs fast through a tight-knit tribe and slowly through a split one, and
   a family that keeps to itself hears late.
5. **News lasts as long as what it tells.** A family forgets a danger when the danger has
   faded from memory (§14.8); stale news isn't passed on.
6. **What is common talk.** Choices the tribe makes together read what most families have
   heard (the families of at least half the grown-ups it concerns: those whose home is the
   settlement nearest where it happened), not what one family knows.
7. **Ideas ride the same rule.** A method the tribe has learned passes from those who know it
   to those who don't by the same meeting and the same trust (strangers side by side are the
   measure; a rival teaches nothing), and a branch family takes what its house knew.
8. **A good name and ill fame.** What someone did is news too. A notable deed (slaying a
   beast, a saber-tooth most; repelling a raid; an invention; a masterpiece; opening an age;
   an alliance) makes every family that hears of it think better of the doer: its grown-ups'
   bond with the doer rises, by more for a rarer deed. A quarrel makes those who hear of it
   think a little worse of both. Hearsay is no meeting: it shifts regard quietly and only
   between the rival line and the friend line, so it makes nobody a friend or a rival by
   itself and deepens no friendship (being friends has its weight: grief, running to help,
   working together). Uncapped, talk spread fame so fast that whole villages became
   "friends" with every hero they had never met, and births halved. Fame is forgotten after a few days, like old news. Since trust
   follows bonds, a hero becomes a channel news flows through, and a quarreller hears late.
   In 20 seeded games of 12 days (about 13 deeds a game): the average bond 7.4 → 11.4, friend
   pairs 115 → 134, rival pairs 22 → 17.

**How we know it works:** after an attack, the share of grown-ups whose family knows of it
should rise over hours to most of the tribe, faster where bonds are many and strong; a
family's own choices should change only once it has heard. In 20 seeded games of 12 days,
in the village half the grown-ups had heard of an attack a median of 35 s after it (a third
of a day), three quarters after 56 s, all but the last few after a day and a half; at an
outpost the news of its own attacks spread as fast, but it never reached the village without
someone passing. Against a memory the whole tribe shared at once: the same deaths (39) and
tiger kills (36), fewer hunting parties (8 against 17, a man-eater must first be common
talk), and more people at the end (258 against 233: families that have not heard don't shy
away from work). A family that hasn't heard doesn't fear the place, a rival never hears from a
rival, and a close friend near them hears within seconds (test_gossip). A game master can see
who has heard what (gossip and danger summaries) and tell a family something.

---

## 15. Nature and hardships

### 15.1 Seasons (built)

- **Spring:** fast berries.
- **Summer:** food spoils faster.
- **Autumn:** the harvest, and signs of the coming winter.
- **Winter:** no berries or crops, half the herds migrate, people eat 25% more, the cold
  can kill, and fires burn wood.
- **Each winter is one of four kinds** (hard white, wolf, lean, mild). The kind is set
  when autumn's signs are read, and the signs are right about three times in four.

### 15.2 Weather (built)

- **Spring:** rain and late frosts.
- **Summer:** drought and blight.
- **Autumn:** thunderstorms.
- **Winter:** announced blizzards, which slow work and travel, shrink sight and freeze
  anyone far from a fire.

### 15.3 Forces of nature (built; with hardships on)

- **Lightning:** splits or fires trees, sometimes a building, rarely a person. A strike
  near people can teach the tribe fire.
- **Wildfire:** spreads tree to tree, faster in drought, and leaves charred land where
  berries sprout. House fires spread between buildings packed close together.
- **Spring floods:** after a warning, riverside buildings and people are hurt and plants
  washed out; anyone caught standing in the risen water drops their errand and wades out to
  dry ground. Silt then enriches the fields near the river.
- **The fire mountain:** tremors, then lava within its reach, then a day of ashfall (slower
  growth, shorter sight, more fever), then fertile fields. It leaves obsidian on its
  slopes.
- **Eclipses:** a dilemma for the chieftain.
- **Earthquakes:** a building or two collapse, people beside them are hurt, and a new stone
  outcrop is bared.

### 15.4 Famine (built)

The tribe is warned when the stores fall below about a day's food, and again when people
starve. Famine becomes possible once food's coverage now is below its floor.

### 15.5 Pacing (built; storyteller layer)

- With the director on, each hardship raises a tension that eases day by day. A new
  hardship waits while the tribe is still reeling.
- A tribe in distress gets a breath, and sometimes a gift.
- **Too quiet:** when tension stays low for days and the tribe is not in distress, something
  stirs (the clan that hates us most sends its war band, or a hungry wolf pack comes down
  from the hills), then nothing more for a while.
- **A breath between dilemmas:** after one pauses the game, the next waits some game hours,
  unless it is urgent (waiting would change its options). Day one is exempt.
- With the director off, every hardship comes at its own chance.

### 15.6 The opening (built; storyteller layer)

A new game starts with an elder who remembers a remedy from long ago, and on the first day
someone falls ill with a fever: one early pause that teaches a tradeoff. Searching for the
remembered remedy is one answer.

---

## 16. Rival clans

- **Each clan is a society (built).** Once a day it places its hands by the same model as
  the tribe, on its own land and at its own level. It stores food, grows while fed, goes
  hungry past what its land feeds, learns methods by necessity (and faster those its
  neighbours know), and develops its village (homes, era buildings, walls with gates).
- **Relations (built)** run from −100 to 100: blood feud, hostile, wary, friendly, allied.
  - **Drift:** they drift back toward the clan's temperament.
  - **What lowers them:** trespass, building near them, attacks.
  - **The ledger:** each clan keeps a dated ledger of what passed between us, and the
    older entries fade.
  - **Chiefs:** a chief reigns a few weeks of game time. The successor has another temper
    and inherits the ledger.
- **First contact (built):** offer gifts, show strength or keep your distance.
- **Raids (built)** come when they pay. A band weighs the food it would carry home, valued
  by the clan's hunger, against the raiders it would lose to the defenders we would send.
  - **What it strikes:** our village or a running outpost.
  - **Demands:** a demand for food often comes first.
  - **Coalitions:** another hostile clan may join a band that would lose alone.
  - **The nemesis:** one clan makes us its enemy and grows bolder with each age.
- **Envoys and treaties (built).** An envoy walks to the clan, and a parley follows: goods
  exchange, peace, hunting rights, alliance, tribute and terms.
  - **What the envoy brings:** lore persuades everyone; martial clans respect combat; the
    devout are welcomed by the spiritual.
  - **Breaking a treaty:** costs heavily and is remembered.
- **Trade (built).** Caravans come from friendly clans, and trade trips go to them, at
  prices set by what each side wants and by relations. The trader's skill improves the
  terms. Watching traders sometimes teaches a little.
- **Knowledge (built):** a clan can teach a method at a parley, at a cost.
- **Alliances and vassals (built):**
  - **Allies** never raid us, share wisdom, fight beside our war parties and may call us
    to war.
  - **A clan beaten at home may submit** as a vassal and pay food.
  - **A beaten clan may be absorbed** into the tribe (designed: keeping its families). The
    clan's history remains, but the clan no longer acts.

---

## 17. The player and the game master

### 17.1 The Council's policies (built)

Standing policies:
- **From the start:** way of life, the forest, the hunt, the spirits honoured, what to
  seek, and the stance toward clans.
- **Past a band:** tribute.
- **As institutions are found:** land, courts, labour and markets.

**How they act:**
- Each choice moves parameters only: channel values, keep, culture drift and work leans.
- A change costs a little mood and takes a day to take hold.
- **A policy is not the Steward's brief.** A policy sets the values, the rights and the keep
  under which every hand is priced; the office's brief (§9.4) sets the targets within them and
  cannot move a value. So the late game has two distinct knobs: what work is worth, and what
  the tribe is aiming at.
- Elders whose temperament likes or dislikes a choice argue for and against it.

**Saying it is not choosing it.** Without a mandate an office, like any elder, may argue for
one choice over another — and that costs nothing and changes nothing. Authority needs the
mandate below.

**A mandate for the office (designed).** Once a council can grant and record one — a Council
of Elders, a code — the player may hand the office *some* of the policies above: a named
list, never the whole board. The Council makes the grant lawful and records it; the list
itself is the player's to choose. Each policy says whether a mandate may cover it, and the
ones that settle rights over land, labour or the keep (tribute first among them) are not
offered by default. Within the list the office chooses as the chieftain would: the same
operation, the same mood cost, the same settling day, and one of its directives spent (§9.4).
Its choice is what the binding constraint points at, coloured by its own lean (§11.7), which
is how a mandate can quietly change what the tribe becomes.

What follows from the choice is the choice's, not the hand's: a strike, a quarrel over
fields or a grumble to the Council arises from the tribute or the land policy whoever set it
(§17.2). What is the office's is the record: the Council's panel and the chronicle say the
Steward chose it under the elders' mandate, so the player can read what the office has done
rather than discover it.

**Delegation is not abdication.** Any policy can still be set by hand, mandate or none; the
choice takes the ordinary mood and settling day, and it stands. The office may set the same
policy again under its mandate, still by the binding constraint — but not before the settling
day is out (§9.4), so an override holds at least that long. A player who keeps taking one
policy back pays a little mood each time to argue with the office; revoking the mandate
costs nothing, rolls nothing back, and is the cheaper answer. An unwritten mandate lapses
with the Steward (§9.4).

### 17.2 Dilemmas raised by the state (built)

They arise from conditions, not from a timer or a size:
- **A strike:** households keep little and care little for the commons.
- **A dispute over fields:** the plough is known and purses have grown apart.
- **A rich family's offer:** to raise a shrine with its name on it.
- **A succession:** an office lost to a death or a departure. The blood inherits, the
  elders choose the ablest, or the seat stays empty.
- **A schism:** a large tribe is short of spirit and a prophet arises.
- **Unrest:** a town of 100 or more stays in low spirits for a day.
- **Overpopulation:** the stores run short.
- **The autumn council:** how to meet the coming winter.
- **The festivals:** a great feast, a small gathering or none.
- **An eclipse**, and **a spring flood** coming.
- **An era's dawn:** naming what the tribe lacks most.
- **The chosen:** a child born with the totem's mark once devotion runs high; the chieftain
  picks which mythic bloodline wakes.
- **Discontent:** a family that wants to leave.
- **Newcomers:** asking to stay.
- **A family's split** (a big house) and **a disputed heir** (two claims close together),
  routine matters a Steward settles by the rule (§5), and **a match across a feud**
  (a routine matter: a Steward forbids it).
- **The clans:** first contact, a demand for food, an ally's call to war, a beaten clan's
  submission (§16).
- **The first day's fever** (§15.6) and **the last stand** (§18).

### 17.3 Direct orders (built)

- **Work orders:** select people, send them to gather, build, attack or move, and set them
  to explore or search.
- **Assignments:** appoint the Steward and the War Chief; name a person's weapon.
- **Missions:** send envoys and traders.
- **Building:** place buildings, walls, gates and roads.

An order lasts until changed and overrides the person's own choice.

**Three grains of control, kept together.** A specific order is exact and short-lived (the
list above). The **Steward's brief** (§9.4) is standing and blunt: the reserve to keep, the
need to lift, the public work wanted next, the settlement that ranks first, the places kept
filled. A **Council policy** (§17.1) is slowest and widest: it sets the values, the rights and
the keep under which everyone else chooses. Nothing is lost as the tribe grows — all three
levers stay — but the later game is played mostly with the second and third, because the first
is one person's attention and there are more people than that.

**Who holds which lever.** The player writes the brief, or lets the Steward keep it by the
binding constraint (what a hands-off player and the automated mode do, §17.5). At the later
posture the player may also grant that office a mandate over some policies (§17.1) — and a
mandate is not a fourth grain of control, it says who holds the widest one. Granting it
and revoking it (both free), and taking a single choice back (an ordinary change), are
named operations too (§17.4), so a game master can set a tribe's priorities, hand them to
its Steward, or take one back, without touching a single person's job.

### 17.4 A game master (built, extended as systems are added)

Everything the player can do is a named operation with plain arguments: story actions,
reactions, dilemmas, policies and the mandate that holds them, orders, the Steward's brief and
spawns. Everything a game master needs to read is a plain summary: the society, the families,
the clans, the hazards, the culture, the remembered danger and who has heard what — and who
set whose work, and who set which policy.
Input from outside is checked: unknown ids are refused, numbers are clamped, and nothing
bypasses the rules.

### 17.5 The automated mode (built)

The tribe can run with nobody in the chieftain's seat. A switch in the top bar turns it on
and off at any time (and `--auto` starts a game with it on); it is saved with the game.

- **Nothing waits.** A dilemma, a contract's emergency or an envoy at a clan's fire no
  longer pauses the game. The mode answers at the next moment by a policy, the same rules
  the balance runs' game masters follow:
  - **A dilemma:** its routine answer if it has one (what a Steward would do), else its
    first option that can be taken.
  - **A contract's emergency:** the first thing the contract may be told to do.
  - **An envoy:** offers peace; the clan's chief answers by the clan's own rules, and only
    an acceptance is sealed. The envoy comes home either way.
  - **The Steward's choice of what to build:** the first.
- **Once a day:** an empty office gets the ablest who may take it (the Steward by lore, the
  War Chief by combat), the policy's standing rules run, and every few days, when no
  contract runs, a settlement or a research contract is sealed with the offline persona's
  plan.
- **The Steward lays out improvements** while the mode is on; the player's own setting comes
  back when it is turned off.
- **The brief writes itself by the binding constraint:** the need least covered calls for the
  lifting, the reserve is the one the tribe's births and winter ask for, and the public work is
  the one the planner prices highest (§9.4). A brief the player wrote comes back when the
  mode is turned off, as the improvement setting does.
- **A mandate, if the game was given one:** a delegation is the player's, so the mode neither
  grants nor revokes it. Where the office holds one it fills it by the binding constraint and
  its own lean (§17.1); where it holds none, the policy's standing rules run as before and the
  office only argues for a choice.
- **Achievements** show as banners, not as dialogs that wait.
- **Endings:** a victory is told and the chronicle goes on. At a defeat (or when the tribe
  is taken in by another) the ending is shown for a few seconds and a new chronicle begins
  on the same land (a random map with a new seed), still automated and remembering the last.
- **What the player does by hand** (orders, building, the Council's policies) still works
  while the mode is on: the mode only answers what would otherwise wait.
- The choices are made inside the game's tick, so an automated game is the same game for
  the same seed.

---

## 18. The storyteller layer (built; switchable off)

Systems kept for drama, all off together with one switch:
- **Task Contracts:** settle, research and war, planned by a leader's persona and carried
  out with zero LLM calls until an abort condition wakes the leader.
- **Emergency command:** time slows in an attack, and the player gives orders.
- **The director's pacing and gifts.**
- **The council's challenges.**
- **The rank trials.**
- **Victory paths:** each a set of conditions, all to be met.
  - **Conquest:** every neighbouring clan made a vassal.
  - **Unity:** alliance with every clan, and a Council Ring.
  - **Wisdom:** every method known, and a Grand Altar.
  - **The City:** a settlement grown into a city, a thousand kept alive through a whole
    winter, a Grand Altar, and most of the way to every settlement paved.
- **The end of the chronicle:** the defeat when the last person falls; and the last stand,
  when only a few are left, a dilemma: fight on, join a clan that would take us in (the
  merged ending, not a defeat; "we join our friends"), or bow to our enemy. A saga tells the chronicle's story.
- **Heritage:** the next game remembers the last chronicle that ended: a landmark at the
  old camp named for its most renowned person, the elders' words, and a clan the old tribe
  joined starting friendlier.
- **Achievements:** the tribe's firsts (a method, a tier, a treasure, a feat of arms) are
  recorded with their story and celebrated.
- **The scenario's scripted events.**

The society's core rules never depend on them. With them off, every hardship comes at its
own chance.

---

## 19. Things that always hold

- **The world:** no stock is ever negative; no one is in two places; a dead person never
  acts; an office and its title agree; every job is of a known kind.
- **The office:** a Steward places no more hands in a round than civic allows, and holds no
  more live directives than its reach; a person's sheet names whoever last set their work.
  A mandate names the policies it covers and only those; every policy set under one is
  recorded with who set it; and a policy the player sets by hand holds at least until the
  settling day is out, even where the office holds a mandate over it.
- **The books:** the food ledger balances.
- **Families:** every person belongs to exactly one family; a living person's living spouse
  is married to them.
- **Determinism:** the same seed and decisions give the same history at any speed, frame
  rate or core count.

---

## 20. Open decisions

| # | Question | Where |
|---|---|---|
| D1 | How long a game year stands for in history once the tribe outgrows a band | vision_plan.md |
| D2 | The Steward's directives: one attention count per office, or one budget per kind of decision (placement, reserve, improvement, settlement, policy)? Is the brief visible and editable from a band, or only once it is written (camp up)? | §9.4, §17.3 |
| D3 | Does the brief reach an outpost as fast as word travels (§14.9), so a far settlement lives on an older aim — or does an office hold its settlements at one aim the moment it sets it? | §9.4, §13.5 |
| D4 | A mandate's default board: which policies may a Steward hold by default, and may it ever hold the keep or tribute — the most distributional lever — or only the work leans and the stance toward outsiders? And is a mandate the Steward's alone, or may a second office hold one (a War Chief over the stance toward clans)? | §9.4, §17.1 |
| F2 | Feuds between families as their own state, or the sum of their members' bonds | families.md §8 |
| S1 | **Scale:** how coarsely people may be simulated when nothing is happening to them (update rate by relevance, then group simulation of routine work), keeping every person an individual | to be designed |
| B1 | The battle design's later phases | battle.md |
