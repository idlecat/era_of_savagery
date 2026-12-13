# Families: a person is one life, a family is many (design, 2026-12-01)

**All seven steps built (2026-12-02/03)** (§6): families of one, born into, branches,
made visible, the docs, skills that fade, marriage and alliances (confirmed 2026-12-03).
The design was decided as D2 on 2026-12-01; §6 notes where the build differs from it.
This design gives several people shared property while each continues to choose work.
The [vision](VISION.md) describes the current unit and the [roadmap](vision_plan.md)
tracks the decision as D2.

## 1. The change in one line

**A family starts with one person and can grow or die out; a person lives until something
kills them.** Today each person *is* a family line, so a family can't grow, shrink, split,
inherit or end. It only has the one life. After the change, the person is the agent that
walks, works, fights and talks. The family is what owns, inherits and is remembered.

What stays as it is:
- **No ageing, no old age, no household of two.** (Marriage is a bond between two people of
  different families, each staying in their own: §4.8.) A person grows up from a child (`folk.CHILD_DAYS`)
  and then lives until they die by violence, sickness, cold, famine or a disaster, or until
  they leave. So nothing depends on how long a game year is (vision_plan D1 stays open and
  separate).
- **Births are limited as they are now** (`rules.json births`: food, free beds, the season,
  the mood). Only who the child belongs to changes.
- **One rule for everyone, the invisible hand** (`society.md` §8, §15). Each person still
  chooses their work by price × their own productivity, through their own taste. What they
  keep goes to their family's purse, not their own.

## 2. Why

- **Stories that outlive a person.** A family that grows rich and large, one down to its
  last member, one wiped out by a raid or a fever, a branch that breaks away after a quarrel,
  a house that inherits a workshop and its enemies. VISION.md §2.5 already wants dilemmas
  from the state ("a succession, a land dispute"), and these give them a subject.
- **Inequality with a body.** Today wealth can only be one person's. With families, size
  and wealth feed each other: a family with a home has room for children, its children
  work, and its purse grows. Wealth spreading or concentrating across generations is one
  of the stylized facts (VISION.md §4: inequality grows with keep).
- **Scale** (`docs/turn_model.md`, and the scale plan to come). A family is the natural slow
  tier: its purse, standing, splits and succession change a few times a day, not 20 times a
  second. The person stays the fast tier, for work and danger.

## 3. What there is today

| Today, on the person (`E.Unit`) | Read by |
|---|---|
| `purse` (households stage 2) | society.gd `_pay`, choice, the Gini, the sheet; 34 uses |
| `goods` (tools, cloth, pots: stage 4) | society.gd `tool_mult`, crafts; 15 uses |
| a home owned: `E.Structure.household` = a person's id (stage 3), and `home_id` | society.gd `home_owned`, `inherit`, `household_builds`, sim's beds; ventures and workshops too |
| `career`, `calling` | careers.gd; 35 uses |
| `bonds` (person to person, −100..100), and kin through `parent_id` | life.gd (`kin_of`, grief, meals), society.gd (kin in choices), sim.gd (succession of offices), threat.gd (kin of whoever is attacked) |
| `gone` (the family left: dead + buried, but not a death) | life.gd's `discontent` |

- **Births:** `sim._update_births()` picks a grown person at random, where there is a bed,
  as the parent (`folk.make_child()`). The child is a new family line, linked by
  `parent_id`.
- **Newcomers:** `folk.add_family(n, from)` adds `n` grown lines: wanderers, people from an
  allied clan, or a game master's newcomers.
- **Inheritance already exists for buildings:** `society.inherit()` passes a dead owner's
  home to kin who live in it, else to kin without a home, else to another family living
  there, else to the commons.

## 4. The model

### 4.1 The family (`E.Family`, a new inner class in `entities.gd`)

| Field | What |
|---|---|
| `id` | from `sim.next_id`, like every entity: never reused |
| `name` | the family's name, from its founder ("Aru's kin" in the chronicle: a translated pattern, `config/families.json`) |
| `founder_id`, `head_id` | the person who founded it; the person who speaks for it now (§4.4) |
| `members` | ids of the living members, in the order they joined |
| `purse`, `goods` | moved from the person |
| `brought` | the ledger: member id → what they have brought into the purse (§4.5) |
| `ties` | family id → the tie between the two families: marriages between them and an alliance's strength (§4.8) |
| `origin` | `"founder"`, `"born"` (a branch split off), `"newcomer"`, `"clan:<id>"` |
| `parent_family` | the family it split from (-1 none): kin between branches |
| `founded_t`, `ended_t`, `end_cause` | when it began; when and why it ended (`""` while it lives) |
| `standing` | worked out from the purse, the members, homes and offices; what `building_look()` and the chronicle read |
| `history` | short records, like `u.memory`: founded, split, a death, an office won, an inheritance |

- `sim.families: Array` (saved, like `units`), with `family_by_id()` and its table
  (`_cache…`, rebuilt like `unit_by_id()`). A family that has ended stays in the list, like
  a dead person, for the chronicle and the heritage.
- `E.Structure.household` holds a **family id** instead of a person's.

### 4.2 The person

- They keep everything that is theirs as a person: hp, needs, skills, ranks, arms and
  knacks, traits, memory, morale and fatigue, `career` and `calling`, and personal `bonds`.
  A friend or a rival is a person.
- New: `family_id`. `parent_id` stays (who bore them; that is how branches stay kin).
- **Kin** becomes "of the same family, or of a parent or child branch" (`life.kin_of()`).
  Grief, defending kin, an office passing to the late holder's kin, and kin choosing to work
  together all read it.

### 4.3 How families begin, grow and end

- **Begin.** The founders each found a family of one. Newcomers come in three ways (§9):
  - **A wanderer** arrives alone and founds a family of one.
  - **Clan migrants** (`folk._clan_families()`, from an ally or a vassal) come alone or a few
    at a time, each a family of their own unless they arrive as kin: `add_family(n, from,
    together)`, where `together` makes them one family.
  - **An absorbed clan** (`rivals.absorb()`) keeps its own families: its people join as a
    few families (`families.json absorb`: size, number), each with its origin
    `"clan:<id>"` and a first history line naming the clan.

  Nobody joins an existing family just by arriving. Membership comes only by birth, or by
  an explicit act (`join_family`: adoption, a game master's verb).

  A split founds a branch (below).
- **Grow.** **A child is born into a family**: the parent is still a grown person where
  there is a bed, but chosen first from families whose own home has room. So families with
  homes grow, families without wait for space in a common hut, and growth follows wealth (a
  weight in `families.json`, so it can be tuned down).
- **Split.** Without splits a few families would end up holding everyone. A grown member
  founds a branch when their family's home is full and none is coming. The chance rises
  with crowding and with a bad bond to the head; a strong bond holds them back. The branch
  takes a share of the purse (what the ledger says they brought, at most `split.most`) and
  no home: it buys one like any family
  (stage 3). It is a chronicle line, and at some sizes a dilemma ("Toma wants a hearth of
  their own"), but the rule runs without the player. Conditions and numbers live in
  `families.json`.
- **Members die; the family goes on.** When the head dies, another member becomes head
  (§4.4). Homes, ventures and the purse stay where they are: they are the family's.
- **End.** When the last member dies or leaves, the family ends. Its homes and ventures go
  to the parent branch or a child branch (today's `inherit()` order), else to the commons;
  the purse goes the same way, else to the public purse. The chronicle line is "The house
  of X is no more", with the cause. `end_cause`: `"died out"`, `"left"`, `"merged"` (taken
  in by another family: §8).

### 4.4 Who speaks for a family

The head decides what is the family's to decide: buying, enlarging or leaving a home,
founding a venture, answering a split. Everyone else still chooses their own work.
- **The next head**, by rule (no ages to go by): the member with the highest
  standing-in-the-family score (skills' levels, ranks, offices held), ties broken by who
  joined first. Data in `families.json`.
- **When the heir is unclear,** for example two members within a margin, or a branch with
  an office at stake, it's a family dispute. That's a dilemma source for later (VISION.md
  §2.5), not phase 1.

### 4.5 Money, homes and goods: the households stages, per family

- **One purse, with a ledger of who brought what.** Everything a family owns is shared:
  its purse, goods, homes and ventures. A person owns nothing of their own beyond what they
  carry. `_pay` puts each member's kept share into the family purse and adds it to their line
  in the family's ledger (`E.Family.brought`: member id → what they have brought in, less
  what was spent on them alone). The ledger buys nothing. It is what a split takes its
  share by ("what you brought", not an equal cut), what a dispute is about (a hard worker
  in a family of idlers), and what the sheet shows. Owning things personally would add
  conflict inside a family at the cost of a second economy beside the family's. The
  ledger gives the conflict without that economy; personal ownership can come later if
  the stories need it. The share kept (`keep`) and civic are unchanged.
- **Choice.** A person's payoff (`society.md` §15.3) is unchanged: price × their
  productivity × (keep + (1 − keep) × civic) − risk. What changes is who gains from it: the
  family. Nothing in the formula reads the purse, so with families of one the game is the
  same.
- **Homes.** A family owns its home. A family whose home is full and whose purse holds
  `margin` × the cost enlarges it (stage 3's rule, read per family). The beds a family owns
  are where its children can be born.
- **Goods** (tools, cloth, pots) are the family's. They are used by the members who work
  with them and wear out as they are used.
- **The Gini** is measured over families, and also per member (wealth per head), since
  both shapes matter. `soc.summary().households` reports both.

### 4.6 Learning a trade in the family

When a child comes of age, they take a share of their parent's `calling` (`families.json
calling_share`). A potter's child leans toward pottery but still chooses by price. This is
the "masters and apprentices" item of vision_plan phase 1, with no new rule for one case.

### 4.6a What a family knows (built: gossip.gd, docs/simulation.md §14.9)

The family is the unit that knows. What one member saw or heard, the whole family knows,
since they share a hearth; people of different families must meet to share it. News is an
id with the families that know it (`sim.gossip`): witnesses' families know at once, and the
others hear it when their members meet someone whose family knows (a chat most, a meal, work
side by side, camp talk at home), at a chance scaled by the trust between the two (kin
wholly, else their bond; rivals never). A branch takes what its house knew
(`gossip.inherit()` in `split()`). What the tribe decides together reads common talk: news
the families of half the grown-ups of the settlement concerned know. The first kind of
news is remembered danger (§14.8): each family fears the places it has heard of. Methods
the tribe has learned spread from person to person by the same meeting-and-trust rule.

### 4.7 Leaving

Today one person in despair can leave the tribe (`life.gd discontent`), and that is a whole
family line going. Now a family leaves when its head is in despair, or when most of its
members are. That's a bigger loss and a sharper dilemma. A single member in despair founds
a branch instead (§4.3) if there's room, or leaves alone.

### 4.8 Marriage: a bond between two people that ties two families (built, step 7)

Three kinds of tie, kept apart:

| Tie | Between | What it is |
|---|---|---|
| **Friendship, rivalry** | two people | today's `u.bonds`, −100..100 |
| **Marriage** | two people of different families | a personal bond that lasts (`u.spouse`), with consequences for both families |
| **Alliance** | two families | `E.Family.ties`: made by marriages, gifts or a game master; worn down by quarrels, a death one caused the other, a betrayal |

- **No merger, no move.** Each spouse stays in their own family, with its purse and
  history. Two families with different wealth, standing and interests stay two families.
- **How it comes about.** Two grown people of different families, unmarried, whose bond
  stays above `marriage.bond` for `marriage.days`. Both family heads must not be hostile:
  the alliance between the families is above `marriage.ally_min`. A chance per day, from
  `families.json`. With the storyteller on, a match that crosses a feud is a dilemma.
- **What it does.**
  - The spouses count as kin for each other: grief, defending them, working together.
  - The alliance between the two families gains `marriage.ally`.
  - When one spouse dies, the other grieves as for kin, and the alliance fades slowly.
- **What an alliance does.**
  - Its families' members bond faster with each other.
  - They come to each other's defence like kin, at a lower weight (`threat.gd score`).
  - The allied family is the heir of last resort when a family ends, after its own
    branches.
  - The households' trade and civic choices could later read it (a family helping its
    allies before strangers), but not in the first cut.
- **Not in the first cut:** children of a marriage (a child is still born into one parent's
  family), divorce, and inheritance between spouses.
- **This reverses the 2026-11-18 decision "no mates, no couples"** for a bond between two
  people. It has no romance, no courtship scenes and no household of two. It is your
  decision to keep or drop (§9).

### 4.9 Skills fade when they go unused

Nobody ages, so in an old town everyone would end at the top level of everything
(`rules.json skills.max_lv` 10). Unused skills fade slowly, and mastery lasts:

- **Proficiency fades; knowledge and rank stay.** A skill's level (`skills[s].lv`, and a
  weapon's `arms[w].lv`) is proficiency. It is what the rate of work, the blows and the
  Steward read. A rank won by a trial (`ranks.gd`: knowledge, a title) is never lost, and the
  tribe's methods (`evo`) are the tribe's, not the person's.
- **The rule** (`rules.json skills.fade`): each skill records when it was last practised
  (`skills[s].t`, set by `gain_xp`). After `grace` days unused, its XP falls by `rate`
  per day, divided by (1 + `hold` × level), so a high level fades slower. When the XP is
  gone, the level drops by one, with its XP full.
- **The floor.** A level never drops below `max(the floor of the person's rank band
  (ranks.cap's band), floor(peak × retain))`, where `peak` is the highest level the skill
  has reached (`skills[s].peak`). A master who turns to the guard for years keeps most of
  their craft: with `retain` 0.8, a level-10 smith settles at 8, never at 1.
- **Per skill.** `fade` can be set per skill (`forage`, `craft`, `combat`, `lore`) and for
  weapons, so lore can fade slower than combat. These are starting numbers to tune, not
  claims about realism.
- **When it runs.** Once a game day per person, the same pass as the split check (§7).
  Losing a level never makes anyone hold a rank, so `ranks.levelled()` isn't needed. The
  work rates read the level at the moment, as they do now.
- **What it should produce.** Specialists: a person who settles into a trade keeps rising
  in it while their other skills settle at their floors. Measured as the spread of the
  levels (how many people hold top levels in 1, 2 or 3+ skills) in a 120-day city game,
  with fading on and off.

## 5. What it changes elsewhere

- **The society model** (`society.md` §15.1: "one person is one household, no separate
  household entity") changes to "a household is a family". The prices, the needs and the
  choice rule are unchanged.
- **Rules that count "family lines"** (`rules.json births.per_lines`, the "lines" in texts)
  count grown people, with the same numbers. They were people all along.
- **Offices** (`sim.offices_lost`, the `succession` dilemma): "the late holder's kin" becomes
  the late holder's family. The family's standing rises with an office held.
- **Rival clans:** their people are `E.Predator`s and have no families. An absorbed clan's
  people join as newcomer families (§4.3).
- **Saves:** `E.Family` is saved by reflection like every entity (lowercase fields; the
  table is `_cache…`). Old saves have no families, so loading one founds a family of one
  per person, with the person's purse, goods and homes.
- **For a game master:**
  - `families.summary()`: families, size, purse, standing, head, branches, ended;
  - story actions: `found_family`, `join_family` (adoption), `marry` and `ally` (§4.8), the
    split `family_split`;
  - a condition: `family` (size, standing, ended);
  - all with types in `story.ACTION_TYPES` / `COND_TYPES`.
- **The HUD:** the person's sheet names their family, its head and its members. A families
  list sits beside the Settlements panel. The chronicle names houses.
- **Drawing:** a home's look already reads its owner's standing (`building_look()`); now
  that is the family's. Clothes could take a family colour (each person's `color` drawn from
  their family's), so a big family can be seen in the crowd.

## 6. Order of work

Each step leaves the game working. Each runs the suite, the replays (where the game should be
unchanged) and the metrics (where it should move).

1. **Families of one.** `E.Family`; every person founds one, births included; the purse,
   goods and homes move to the family; `kin_of` reads families; old saves are converted;
   `families.summary()`. **The games must be the same**: with families of one, every rule
   reads the same numbers. Check with `tools/replay.gd --dump`: the state differs only by
   the new fields, and the replays play the same games.
   *Built 2026-12-02* (`scripts/families.gd`, `sim.fam`; `test_families`). As built:
   - A family's id is its founder's id (a fresh `sim.uid()` only if that is taken), not a
     new id from `next_id`. Taking ids from `next_id` would have moved every later person's
     id, and with them the tie-breaks and the knacks hashed from ids. So `household`
     values from before stay valid, and so does every tie-break by id.
   - Families are founded by `fam.ensure()` in the order of `sim.units`, at the start of
     every tick and before any question about a person.
   - `members` keeps everyone who ever belonged, in the order they joined, and
     `living_members()` filters them, instead of removing the dead.
   - `soc.owner_of(s)` returns the family; `soc.owner_head(s)` returns the person who
     stands for it on screen. Rules that pick a buyer still walk people and read their
     family's purse (`purse_of`); the spread, the mean worth and sharing out walk
     `fam.households()`, each family once.
   - A good is shared by the members who want it (`users()`); the ledger `brought` is
     written by pay, patronage, workshop fees and goods bought for one member.
   - `history` is written by the later steps (founding, splits, heads, joins, ends,
     inheritances, marriages); what is undecided is showing it (A4). `ties` is left for
     marriage (step 7).
     An ended family's purse is still lost, as a dead person's was: step 2 passes it on.
   - Old saves: `save_game.LEGACY` keeps a person's `purse` and `goods` on load for
     `fam.convert_old()`.
   - Replays (5 games, 3 days): apart from the new and moved fields, every field matches
     the old build. Purses and goods are identical value for value. The one exception
     is `battle._geo_t` in the town game, and the old build's town replay gives 0.0 or
     0.2 there depending on whether it runs alone or after the other games. So that
     difference was already there, not one this step made.
2. **Born into a family.** Births add a member (parent first from families with room at
   home); children take a share of the calling; heads and succession; the end of a family
   and its inheritance. The games change. Metrics: growth, the Gini over families and per
   head, famine, the balance canary.
   *Built 2026-12-02* (`families.gd`: `join`, `pick_parent`, `next_head`/`succession`,
   `heir_of`, `on_come_of_age`; `config/families.json`; `test_families`). As built:
   - The parent is drawn from those who could be parents before (grown, with a bed at
     their settlement), with weight `births.room` (3) when their family's own home has a
     free bed.
   - One who founds a family of their own stays in the old family's `members` list but
     is no longer in it: `living_members()` and `alive()` check `u.family_id`.
   - The head's score is skill levels, an office and a career, from `families.json`.
     Succession is written to `history` and doesn't go to the chronicle.
   - An ended family's purse goes to the family of its members' first living kin, else to
     the public purse. Its homes pass by the inheritance rule that already existed. The
     chronicle tells the end of a house of two or more.
   - Envy now compares the purse per grown member with the tribe's per grown-up.
     `soc.gini_per_head()` and `summary().households.families` were added, and
     `tools/metrics.gd` prints a families line in its society report.
   - No apprentice is taken from the master's own family.
   - Measured, 6 seeds × 30 days, old build (step 1) against this one. Steward: 45.3
     people at the end on average against 44.5, deaths 1.2 against 1.0, famine 33% in
     both. Households policy: 52.0 against 45.0. That gap is mostly one seed: seed 1 ended
     at 74 people before and 47 now; without it, 47.6 against 45.0. Deaths 2.0 against
     2.3, famine 0% in both.
   - At day 30, steward: 19 households of 2.4 people, the largest holding 18% of the
     people, Gini 0.10 over families and 0.10 per head. Households policy: 16 households
     of 2.8, the largest 19%, Gini 0.32 over families and 0.25 per head. Families that
     earn more also grow larger, so their wealth is spread over more heads.
   - The balance canary had already drifted before this step: 8 metrics moved on the
     step-1 build, 7 on this one, nearly the same ones. The baseline is refreshed.
   - Without splits (step 3), every birth goes into an existing family. The largest
     family's share is what step 3 has to hold down in a 120-day game.
3. **Splits and leaving.** Branches by crowding and bonds; a family leaves together.
   Metrics: the number of families over a 120-day city game, the largest family's share.
   That share should stay well below half; if it doesn't, tune the split.
   *Built 2026-12-02* (`families.splits()`/`split()`, `most_in_despair()`;
   `config/families.json split`; `life.gd`; `test_families`). As built:
   - A split is checked once a game day. A family of at least 3 living members, more of
     them than beds in its own homes (2 if it has none), with no home of its own being
     built or enlarged, may lose the grown member on worst terms with its head, never the
     head or an office holder. The chance is 0.15 a day × the members over the beds (at
     most 4) × (1 − 0.8 × bond / 100).
   - The branch takes what the ledger says the member brought, at most half the purse,
     and their young children. Its `origin` is `"born"` and it records its parent family.
   - One member alone in despair founds a branch, without a dilemma. If the despairing
     one is the head, or most of the grown-ups despair, the `discontent` dilemma names the
     head, and "Let them go" now sends the whole family (`{"depart": "family"}`).
     `{"depart": true}` still sends only those named.
   - Found by the measuring: with every departure taking its family, the schism's
     followers took theirs too, and 71 people left a game instead of 16. The schism keeps
     `true`, and after the fix it is 16 again.
   - Measured, 4 seeds × 120 days against step 2. Steward: 119 households of 2.3 at the
     end instead of 56 of 4.7; the largest holds 11% of the people instead of 17%; Gini
     0.41 over families (0.40) and 0.31 per head (0.38); 266 people at the end against
     251, famine 50% in both. Households policy: 66 households of 2.5 instead of 20 of
     9.5; the largest 13% instead of 26%; Gini 0.55 over families (0.40) and 0.28 per head
     (0.22); 166 people at the end against 184, deaths 11.0 against 9.5, 16 left in both.
     The seeds spread ±30 people, so the size moves are within the noise. The spread over
     families rises because a new branch starts poor.
   - The canary moved 3 metrics in 8-day games (empty-store hours and interrupts); the
     baseline is refreshed.
4. **The player and the game master.** The HUD's family view, chronicle names, story
   actions and conditions, the `split` and `heir` dilemmas in the shared format, and family
   colours.
   *Built 2026-12-02* (`families.gd`, `story.gd`, `hud.gd open_families()`/`_family_line()`,
   `config/dilemmas.json family_split`/`family_heir`, `families.json ask`/`colours`;
   `test_family_verbs`). As built:
   - Colours: `E.Family.color`. A founder's family takes the founder's colour; `join()`
     dresses whoever joins in it, so a child wears its house's colour from birth (the
     colour drawn at birth is still drawn, so the game's random numbers are unchanged); a
     branch takes a shade of its parent's, hue and brightness turned by its id, and its
     founder wears it. The cloth by a family's door reads the family's colour. Saves from
     steps 1–3 give each family its founder's colour on loading.
   - `family_split`: when the day's split falls on a house of at least `ask.split_min` (4)
     living members, the chieftain is asked instead (let them go; give them a start, for
     food; bid them stay, a bond with the head for their spirits). `family_heir`: when a
     new head is chosen at a death in a house of at least `ask.heir_min` (3), and another
     grown member's score is within `head.dispute_margin` (2) of theirs, the rule's heir
     already speaks for it and the chieftain may keep them, name the rival, or let the
     house divide. At most one question every `ask.every_days` (5) days. Both are routine
     matters: a Steward keeps the rule (option 0). Without a Steward, the metrics'
     policies that pick "first" keep the rule too; those that pick "last" let the house
     divide or keep the member home.
   - Story actions (`who`, never `all`): `family_split` (`split(u)`), `found_family`
     (`split(u, false)`: taking nothing), `join_family` (`adopt()`: a history line and a
     chronicle line), `family_head` (`set_head()`). One alone in their family stays as they
     are. Condition `family`: `living`, `ended`, `largest`, `share`, `branches`, each "at
     least". `summary()` adds `asking`; `row_of()` and `ranked()` serve the HUD.
   - Measured, 4 seeds × 60 days with a Steward: 10 to 16 splits a game, and one split
     question in all four games together; no heir question. Splits come mostly at three
     members, before a house grows big, and with no ageing a head seldom dies. At the first
     thresholds tried (6, 4, 1) there were none at all. Asking at three members would ask
     at nearly every split; how often the player should hear of a house dividing is
     open to tuning (`ask`). The balance canary did not move.
   - A family whose last member is taken into another (adoption) ends as `"merged"`, not
     told in the chronicle.
   - The HUD: the sheet's family line (the house with its colour, how many live, who speaks
     for it, the house it branched from; the members are on the Kin line already), a
     Families button beside Settlements (the houses, largest first, at most 40, each with
     Show), the home line and the building panel in the family's colour, and the chronicle
     names the house a child is born into. `--demo=town --families [--select=branch]`.
5. **Docs.** VISION.md §3, vision_plan D2, `society.md` §15.1, CLAUDE.md's `life` and
   `folk` descriptions.
   *Done 2026-12-03*: VISION.md §3 (a person is one life, a family many), vision_plan.md
   D2 and gap 8, society.md (N counts people; §15.1 a household is a family; the purse
   is the family's), CLAUDE.md (`life`, `folk`, `fam`).
6. **Skills fade** (§4.9): independent of steps 1–5 and can come at any point. Metrics: the
   spread of levels in a 120-day city game, on and off; the balance canary (a band's
   12-day games should barely move: little goes unused for long).
   *Built 2026-12-03* (`sim.fade_skills()`/`fade_one()`, `arms.fade()`;
   `rules.json skills.fade`; `test_skills_fade`). As built:
   - Once a game day from the tick (not from the families' pass: it doesn't need them),
     for each living grown-up. `gain_xp` and `arms.practice` stamp `t` even at a full band
     (practice is practice, whether or not it adds XP). `peak` is kept lazily: each pass
     first raises it to the level, and nothing but fading lowers a level, so it is exact.
     A skill never practised in this game starts its grace at the first pass.
   - The rank floor is the lowest level of the rank held (`ranks.min_lv(ranks.rank())`):
     ranks are read from the level, so the floor is what keeps them. A weapon once at
     `master_lv` never falls below it (its feat and log aren't told twice).
   - A level lost is quiet (no popup, no log): the sheet's level is the news.
   - Numbers: grace 6 days, rate 20 XP a day / (1 + 0.25 × level), retain 0.8; lore
     and weapons fade at 12.
   - Measured (3 seeds × 120 days on The Ford with a Steward, fading off → on, at day 121):
     the mean skill level of a grown-up 1.27 → 0.80, the gap between a person's best skill
     and their second 0.92 → 1.26 levels, people with two or more skills at level 5+ 8 → 5
     (of ~170–200 grown-ups a game). So fading does make specialists. But the premise of
     §4.9 doesn't hold yet: even with no fading, nobody ends near the top in everything.
     In a 120-day game only a handful reach level 5 at all, and almost nobody reaches 8,
     because most grown-ups are new (born or arrived in the last month or two) and
     routine XP stops at level 4 until a trial. Fading matters more as games run longer.
     The balance canary did not move (8 days: within the grace, little fades).
7. **Marriage and alliances** (§4.8), after step 3. Metrics: how many families are allied,
   and whether allied families end less often.
   *Built 2026-12-03* (`families.gd` marriages/marry/divorce/why_not_wed/spouse_of/couples,
   tie/set_tie/add_tie/allied/allies_of/alliances/drift_ties/on_quarrel, `heir_of`;
   `E.Unit.spouse_id`, `E.Family.ties`; `life.gd` kin/kin_of and the bonds' pass;
   `threat.gd score`; `story.gd` actions `marry`/`divorce`/`ally`; `config/families.json`
   marriage, alliance; `dilemmas.json family_marriage`; `hud.gd`; `test_marriage`). As built:
   - A match: two unmarried grown-ups of different families, not kin nor children of the
     same parent (siblings in different branches), whose bond has stood at 60 (close
     friends) for 3 days (`fam.courting`), wed with 0.15 a day; each pair once a day, in
     the order of the people. A widow or widower may marry again: `spouse_of(u)` is the
     spouse while both live, and `u.spouse_id` keeps the dead one for the sheet.
   - Across a feud (alliance −30 or under): with the storyteller on, the `family_marriage`
     dilemma (bless; bless with a feast, food 20, alliance +25; forbid, which cools the
     pair's bond so they aren't asked again at once), routine: forbid. With it off, no
     match. That keeps the rule the same for a Steward and for the storyteller off.
   - The alliance is one number per pair of families, the same both ways (−100..100), not
     per head; it starts at 0 for any two. A wedding adds 30; each game day it drifts 2
     toward 25 × the living marriages between them, so a marriage holds an alliance at about
     25 and a death lets it fade in a couple of weeks, and a feud cools the same way. A
     quarrel between members of the two families costs 5.
   - What alliances do: bonds at work grow 1.5× between members of allied families (allied:
     20 or more), defence (`threat.json score.ally` 0.2, after kin and friends' 0.4), and
     the purse of a family that ends goes to the most allied family after its members' kin
     (a spouse isn't an heir). Homes still pass by the old rule.
   - The condition `allied` of the design became two keys of the `family` condition,
     `married` and `allied`, so no new condition key was needed.
   - Not built: children of a marriage, divorce of their own accord, inheritance between
     spouses, a death one family caused the other (our people don't kill each other).
   - Measured (3 seeds × 120 days on The Ford with a Steward, at day 121): 6, 8 and 6
     weddings a game (5–8 living couples among 160–260 people, 84–111 living families), 5–7
     pairs of houses allied. No match ever crossed a feud: quarrels are rare (§14.9 found
     few chats), so no alliance fell to −30 and the dilemma was never asked. Families ever
     allied ended 0 of 30, the others 8 of 266 (3%): too few ends to say alliances keep a
     house alive, and the allied are mostly old houses that had time to make friends. The
     balance canary did not move. Knobs if weddings should be commoner: marriage.bond,
     marriage.chance.

## 7. Cost

At 5,000 people, families stay few: most have several members, and splits keep their
number at a few hundred to a couple of thousand. Family work is rare: a pay round per
member (as now), a split, marriage and skill-fading check once a game day, succession at a death, inheritance at an
end. No family rule runs per tick per person. `family_by_id()` is a table.

## 8. Still open

1. **Branch feuds:** a family's quarrel with another as its own state, or only the members'
   bonds summed? *Settled by step 7:* a feud is an alliance below zero (`E.Family.ties`),
   worn down by quarrels between the two families' members; no separate feud state.
2. **Should children's names carry the family name** ("Toma of Aru's kin") in the sheet and
   chronicle? It's presentation only, and the translation checks apply.
3. **Owning things personally** within a family (§4.5): not in this design; the ledger
   stands in for it. Revisit if splits and disputes need more than "what you brought".

## 9. Decisions within the proposal (2026-12-01)

| Question | Decision |
|---|---|
| Ageing, natural death | None; death only by harm, sickness, cold, famine, disaster, or leaving |
| Wanderers | Each founds a family of one |
| Clan migrants | Separate families of one, unless they arrive as kin (one family) |
| An absorbed clan | Keeps its own families (a few, with their clan origin) |
| Joining an existing family | Only by birth or an explicit act (adoption, a game master) |
| What a family owns | Everything (purse, goods, homes, ventures), shared; a ledger of who brought what (§4.5) |
| Marriage | A lasting bond between two people of different families that makes or strengthens an alliance between the families; no merger, nobody moves (§4.8). Reverses "no mates" of 2026-11-18: **confirmed by the user 2026-12-03** |
| Friendship / marriage / alliance | Kept apart: people, people with family consequences, families |
| Skills | Fade slowly when unused, slower at high levels, never below a floor set by rank and peak; ranks and methods never fade (§4.9) |
