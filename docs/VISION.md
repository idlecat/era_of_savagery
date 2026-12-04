# Vision: a society that evolves from a band to a city

Written 2026-11-28. This is the north star of the project. It replaces PRD.md (the
original idea: an RTS with LLM Task Contracts and hero progression; in git history) as
the statement of what the game is. [vision_plan.md](vision_plan.md) is how the code gets
there and what is still open; [society.md](society.md) is the model.

## 1. The goal

**A simulation of a human society's evolution, which the player steers.** A band of
foragers grows, through camps, villages and towns, into an advanced city. The simulation
is built from **simple rules that mirror the real world** (people need food, warmth and
safety; work takes time and walking; tools wear; land gives less to each extra hand;
strangers trust less than kin). The complexity is meant to **emerge** from those rules:
the division of labour, wealth and inequality, institutions, conflict and the climb from
one level to the next. None of it is scripted.

The player is not a general moving units. They are the **will of the society**: they set
policies, decide dilemmas, found settlements and choose how to meet a threat. These
levers change the rules' parameters, never the outcome directly.

## 2. Pillars

1. **Simple rules from the real world.** Every rule should be explainable in one sentence
   about how people live ("a family works where its work is worth most to it", "a
   stranger's dispute needs a keeper"). A rule that exists only to produce a result
   (a timer, a rubber band, a threshold picked to make a moment happen) is a defect.
2. **One rule for every actor.** Our families, the clans beyond the river and our distant
   settlements live by the same model. They may run at different resolutions (agents up
   close, aggregates far away), but the rule is the same. See the invisible hand in
   [society.md](society.md) §8.
3. **Fix the price, not the symptom.** When the society does something wrong, the value
   or price behind the choice is wrong. A special case for one building or one job hides
   that.
4. **Progress is a change of method.** A level (band, camp, village, town, city and
   beyond) is the set of methods in use and the one constraint that binds first
   ([society.md](society.md) §7). Methods (tools, pottery, the Code, money, writing)
   change the model's parameters and nothing else. Growth stops at a ceiling, never at a
   timer.
5. **The player's levers are parameters.** Policies set things like the share a family
   keeps, how land is held and what is worth more. Dilemmas arise from conflicts the
   state produces (a strike, a land dispute, a schism, a succession), not from fixed
   triggers.
6. **Rules are data, and every lever is open.** The configuration-over-code and
   game-master principles of CLAUDE.md hold: any change the player can make is a named
   operation with JSON arguments, and every state is readable as a summary. An LLM game
   master may later drive the same levers. The sim stays deterministic and LLM-free.
7. **Emergence is measured.** We test that different policies and places grow
   *different* societies, and that the shapes look like history's (§4). Hitting a target
   table is not the test.

## 3. What a unit is, and what a day is

- **A person is one life; a family is many** (built, [families.md](families.md)). Each
  person chooses their own work, by their skills, calling, taste and ties. The family is
  the household: it owns the purse, the goods and the homes, and outlives each of its
  members. A family begins with one person, grows as children are born into it, splits
  when it outgrows its homes, is led by a head who is succeeded at a death, and ends when
  its last member dies or leaves, its purse passing to kin. Nobody ages. Two people of
  different families may marry, which allies their families; nobody moves and nothing
  merges (families.md §4.8).

- **The day's rhythm is drawn, the society's course is slow.** Meals, nights, seasons
  and the walk make the world readable and give the rules their costs. How long a game
  year stands for once the tribe has outgrown a band is an open decision
  ([vision_plan.md](vision_plan.md) §6, D1).

## 4. How we know it works

- **Divergence.** Under different policy sets, lands and seeds, the societies differ in
  structure: hands per need, inequality, institutions held, size, how they meet war. If
  every game ends up the same town, the rules are too narrow or a hidden script decides.
- **Stylized facts.** The shapes match history even where the numbers are faster
  (a gameplay curve, [society.md](society.md) §1): food's share of the hands falls only
  as methods arrive; order gets costly past face-to-face size (about 50 and 150 people);
  growth presses against the land until a method lifts the ceiling; richer places draw
  raiders; inequality grows with private keep and is checked by institutions.
- **Playability guards, not targets.** make_it_fun.md's G1 bands (near-misses, famine) and
  the balance canary stay: they guard that a game is neither trivially safe nor a death
  march. They bound the experience; they don't say what shape the society must take.
- **Naturalness.** People still act like people at a thousand (the naturalness report of
  `tools/metrics.gd`).
- **Readable.** A player can see why the society is where it is: the binding constraint,
  the prices and who is rich are on the screen. In a playtest, can someone point to a
  change in a person's work, explain what prompted it and predict what a Council
  decision might change? See the [winter playtest](make_it_fun.md#winter-playtest).

## 5. What stays of the original idea

The PRD built a lot that still serves the goal: the deterministic sim, the needs and
everyday life, weighing risk, nature and seasons, practice-based knowledge, the Council's
policies and the dilemma format. Its hero and RTS features (Task Contracts, emergency
command, ranks with trials, the director's pacing, challenges, victory paths) become an
optional **storyteller layer** on top of the sim: kept working, not extended, and
switchable off for a pure simulation. [vision_plan.md](vision_plan.md) §2 sorts every
system.
