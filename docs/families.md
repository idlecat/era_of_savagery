# Families: a person is one life, a family is many (design, 2026-12-01)

Status: **a design to review, nothing built.** It changes VISION.md §3 ("a unit is a
household, a family line: no ageing, no mates") and vision_plan.md decision D2.

## 1. The change in one line

**A family starts with one person and can grow or die out; a person lives until something
kills them.** Today each person *is* a family line, so a family can't grow, shrink, split,
inherit or end. It only has the one life. After the change, the person is the agent that
walks, works, fights and talks. The family is what owns, inherits and is remembered.

What stays as it is:
- **No ageing, no old age, no couples.** A person grows up from a child (`folk.CHILD_DAYS`)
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

- **Begin.** The founders each found a family of one. So do newcomers: `add_family(n,
  from)` becomes *n* families of one, or one family of *n* (`config/families.json`; I
  propose one family each for wanderers and clan migrants, as now, and a whole family for
  an absorbed clan's household). A split founds a branch (below).
- **Grow.** **A child is born into a family**: the parent is still a grown person where
  there is a bed, but chosen first from families whose own home has room. So families with
  homes grow, families without wait for space in a common hut, and growth follows wealth (a
  weight in `families.json`, so it can be tuned down).
- **Split.** Without splits a few families would end up holding everyone. A grown member
  founds a branch when their family's home is full and none is coming. The chance rises
  with crowding and with a bad bond to the head; a strong bond holds them back. The branch
  takes a share of the purse (`split.share`) and no home: it buys one like any family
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

- **Pay.** `_pay` puts each member's kept share into the family purse. The share kept (`keep`)
  and civic are unchanged.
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

### 4.7 Leaving

Today one person in despair can leave the tribe (`life.gd discontent`), and that is a whole
family line going. Now a family leaves when its head is in despair, or when most of its
members are. That's a bigger loss and a sharper dilemma. A single member in despair founds
a branch instead (§4.3) if there's room, or leaves alone.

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
  - story actions: `found_family`, `join_family` (adoption, a marriage between two
    families later), `family_split`;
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
2. **Born into a family.** Births add a member (parent first from families with room at
   home); children take a share of the calling; heads and succession; the end of a family
   and its inheritance. The games change. Metrics: growth, the Gini over families and per
   head, famine, the balance canary.
3. **Splits and leaving.** Branches by crowding and bonds; a family leaves together.
   Metrics: the number of families over a 120-day city game, the largest family's share.
   That share should stay well below half; if it doesn't, tune the split.
4. **The player and the game master.** The HUD's family view, chronicle names, story
   actions and conditions, the `split` and `heir` dilemmas in the shared format, and family
   colours.
5. **Docs.** VISION.md §3, vision_plan D2, `society.md` §15.1, CLAUDE.md's `life` and
   `folk` descriptions.

## 7. Cost

At 5,000 people, families stay few: most have several members, and splits keep their
number at a few hundred to a couple of thousand. Family work is rare: a pay round per
member (as now), a split check once a game day, succession at a death, inheritance at an
end. No family rule runs per tick per person. `family_by_id()` is a table.

## 8. Open questions

1. **Newcomers:** one family each, or whole families? (Proposed: wanderers and clan
   migrants one each, as now; an absorbed clan's people in a few families.)
2. **Marriage** between two families, as an alliance with no couples: joining two families
   into one (`merged`), or only a strong bond between them? Not in the steps above.
3. **Skills without end.** Nobody ages, so in a long game everyone can reach the top level.
   That is true today too (`sim.MAX_LV` caps it), so this isn't new, but larger, older towns
   make it show. Skill fading from disuse is an option, measured before it is decided.
4. **Branch feuds:** a family's quarrel with another as its own state, or only the members'
   bonds summed? (Proposed: the sum at first. A feud state only if the stories need it.)
5. **Should children's names carry the family name** ("Toma of Aru's kin") in the sheet and
   chronicle? It's presentation only, and the translation checks apply.
