## Remembered danger: how the people adapt to what keeps striking them (sim.danger,
## config/danger.json, docs/simulation.md §14.8).
##
## The tribe marks where a beast or a clan's raiders struck one of ours (`note()`, from
## sim.blow_on_unit and sim.kill_unit); a death marks the spot much more. A mark belongs to its
## kind of danger ("beast:tiger", "raid:<clan>") and to the beast that struck, if one; marks
## near each other merge, and each fades by half every `half_days` game days. Each mark is a
## piece of news (gossip.gd): the family of the one struck and the families of those who saw it
## know it at once, the others when word reaches them; a person weighs what their family
## knows, and what the tribe decides together (safety's price, the hunt) reads common talk.
##
## It is read three ways, each through the rules the game already has:
## - weighing an errand (weigh.gd): `risk_at()` of a place, much less with company
##   (`company()`), is a cost like a longer walk, and past `refuse_at` alone the place is not
##   gone to (why "danger");
## - safety's price (society.gd): `coverage()`, the danger remembered round the village
##   against `home_k`, lowers safety coverage, so towers and walls are worth building;
## - the hunt (`cull()`, with the War Chief's dispatch): a beast's own marks are the losses it
##   is expected to cause; when averting them is worth more than the squad's time at what a
##   hand is worth elsewhere, the squad goes after it, while it can be tracked (not hidden).
##
## Lasting habits (rule 7): deaths that are common talk build the tribe's wariness of their kind
## (wary(), fading by half every habits.half_days); past a habit's adopt_at it takes hold for good
## (adopt_habit()): its wild_floor makes being alone in the wild always count some danger, its
## cover_cap keeps safety round the village from counting as fully covered.
##
## `summary()`, `add()`, `clear()` and `adopt_habit()` for a game master.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const Config = preload("res://scripts/config.gd")

var C: Dictionary = Config.load_cfg("danger")
var sim
var marks: Array = [] # {at: Vector2, kind: String, beast: int (-1 none), w: float (at t), t: float, news: String (gossip id; "" known to all)}
var hunts: Array = [] # {beast, t, hands, worth, cost, slain}: the last hunts called, for a game master and the tests
var kills: Dictionary = {} # beast id -> how many of ours it has killed (repeat_kills(): the kills after a beast's first)
var hunts_n: int = 0 # hunting parties sent, all game
var hunted_slain: int = 0 # beasts slain after a hunt was called on them, all game
var wariness: Dictionary = {} # "beast" / "raid" -> {w (at t), t}: losses that were common talk, fading by habits.half_days (wary())
var habits: Dictionary = {} # habit id -> the day it took hold (config habits.list; kept for good)

func _init(s) -> void:
	sim = s

func on() -> bool: return bool(C.get("on", true))

## The kind of danger a striker is: "beast:<kind>" for a beast, "raid:<clan>" for a clan's
## warrior, "" for anything else.
func kind_of(by) -> String:
	if not by is E.Predator: return ""
	if by.clan == "": return "beast:" + String(by.kind)
	return "raid:" + String(by.clan)

## A mark's weight now (it fades by half every half_days).
func weight(m: Dictionary) -> float:
	return float(m["w"]) * pow(0.5, (sim.time - float(m["t"])) / (float(C["half_days"]) * D.DAY_LEN))

## Mark `at` for `what` ("struck", "killed": config weights) done by `by` (the striker) to
## `victim`: their family and the families of those who saw it know at once (gossip.gd).
func note(what: String, at: Vector2, by, victim = null) -> void:
	if not on(): return
	var kind := kind_of(by)
	if kind == "": return
	if what == "killed" and by.clan == "": kills[by.id] = int(kills.get(by.id, 0)) + 1
	add(kind, at, float(C["weights"].get(what, 0.0)), by.id if by.clan == "" else -1, sim.gossip.witnesses(at, [victim] if victim is E.Unit else []), 1.0 if what == "killed" else 0.0)

## Add `w` of danger of `kind` at `at` (merged with a mark of the same kind and beast within
## merge_r), known at once by the families of `who` (null: by every family, as a game master's
## mark is): news for those who live nearest (gossip.gd concerns()). `loss`: the lives it tells
## of, for wariness (wary_step(); a death 1, a wound 0; default w). The operation a game master
## uses too (w is clamped to the config's max).
func add(kind: String, at: Vector2, w: float, beast := -1, who = null, loss := -1.0) -> void:
	if loss < 0.0: loss = w # (a game master's mark tells of a loss of its weight)
	if w <= 0.0 or kind == "": return
	var mr := float(C["merge_r"])
	for m in marks:
		if m["kind"] == kind and int(m["beast"]) == beast and (m["at"] as Vector2).distance_to(at) < mr:
			var now := weight(m)
			m["at"] = ((m["at"] as Vector2) * now + at * w) / (now + w) # (the mark moves toward the newer harm)
			m["w"] = minf(now + w, float(C["max_w"]))
			m["t"] = sim.time
			m["pending"] = float(m.get("pending", 0.0)) + loss # (lives not yet counted to wariness: wary_step())
			if who is Array and m.get("news", "") != "": sim.gossip.post(m["news"], "danger", who, [], at) # (those who saw this one know it now)
			return
	var id := ""
	if who is Array:
		id = sim.gossip.next_id("danger")
		sim.gossip.post(id, "danger", who, [], at)
	marks.append({"at": at, "kind": kind, "beast": beast, "w": minf(w, float(C["max_w"])), "t": sim.time, "news": id, "pending": loss})
	prune()

## Forget marks of `kind` ("" every kind) within `r` of `at` (r < 0: everywhere).
func clear(kind := "", at := Vector2.ZERO, r := -1.0) -> void:
	_keep(marks.filter(func(m): return not ((kind == "" or m["kind"] == kind) and (r < 0.0 or (m["at"] as Vector2).distance_to(at) < r))))

## Forget the faded marks, and the weakest past max_marks (their news with them).
func prune() -> void:
	var lo := float(C["min_w"])
	var kept: Array = marks.filter(func(m): return weight(m) >= lo)
	if kept.size() > int(C["max_marks"]):
		kept.sort_custom(func(a, b): return weight(a) > weight(b))
		kept.resize(int(C["max_marks"]))
	_keep(kept)

func _keep(kept: Array) -> void:
	for m in marks:
		if not m in kept and m.get("news", "") != "": sim.gossip.forget(m["news"]) # (news lasts as long as what it tells)
	marks = kept

## Whether family `fid` knows mark m: -2 everything (a game master's view), -1 common talk
## (what the tribe decides together), else what that family has heard (gossip.gd).
func known(m: Dictionary, fid: int) -> bool:
	var id: String = m.get("news", "")
	if fid == -2 or id == "": return true
	if fid == -1: return sim.gossip.common(id)
	return sim.gossip.knows(fid, id)

## Whether anything is remembered at all, or a habit makes the wild wary (cheap: weighing
## skips the rest when not).
func any() -> bool:
	return not marks.is_empty() or _habit_max("wild_floor") > 0.0

## The danger remembered at p: every mark's weight, falling to 0 at its kind's reach; and
## out in the wild (beyond wild_r of the village) what the tribe has learned of the dangers
## there wherever they struck: spread.max x (1 - e^(-all the marks' weight / spread.w)), which
## never alone makes a place too dangerous (a saber-tooth takes those alone in the wild), or
## a habit's wild_floor (Never Walk Alone), whichever is more.
## Only the marks family `fid` knows (known(): -2 all of them, -1 common talk).
func risk_at(p: Vector2, fid := -2) -> float:
	var out := 0.0
	var all := 0.0
	for m in marks:
		if not known(m, fid): continue
		var r := _reach(String(m["kind"]))
		var d: float = (m["at"] as Vector2).distance_to(p)
		var w := weight(m)
		all += w
		if d < r: out += w * (1.0 - d / r)
	if p.distance_to(D.VILLAGE) > float(C["wild_r"]): # (out in the wild: what is learned of the kind, or the habit, whichever is more)
		out += maxf(float(C["spread"]["max"]) * (1.0 - exp(-all / float(C["spread"]["w"]))), _habit_max("wild_floor"))
	return out

func _reach(kind: String) -> float:
	return float(C["reach"].get(kind.get_slice(":", 0), C["reach"]["beast"]))

## How many grown-ups (not `but`) are within company_r of p, out of doors: company at work.
func company(p: Vector2, but = null) -> int:
	var n := 0
	var r := float(C["company_r"])
	for o in sim.units_near(p, r):
		if o != but and not o.dead and o.role != "child" and not sim.in_hut(o) and o.pos.distance_to(p) < r: n += 1
	return n

## The danger at p for one who would work there, company counted: risk / (1 + company_k x
## company), times `keep` (weigh.gd keep_mult: their temperament, and need, which makes them
## take more risk for what the tribe lacks).
## What they know of it is what their family has heard (anyone: every mark).
func felt_at(p: Vector2, who = null, keep := 1.0) -> float:
	var r := risk_at(p, sim.gossip.fam_id(who) if who is E.Unit else -2)
	if r <= 0.0: return 0.0
	return keep * r / (1.0 + float(C["company_k"]) * float(company(p, who)))

## Safety coverage against remembered danger round the village: 1 / (1 + home_k x the danger
## remembered within home_r of it, of common talk), and at most a habit's cover_cap. society.gd
## folds it into safety's coverage.
func coverage() -> float:
	var cap := 1.0
	for id in habits: cap = minf(cap, float(habit_def(id).get("cover_cap", 1.0))) # (Watchful Fields: never fully covered again)
	if marks.is_empty(): return cap
	var w := 0.0
	var hr := float(C["home_r"])
	for m in marks:
		if (m["at"] as Vector2).distance_to(D.VILLAGE) < hr and known(m, -1): w += weight(m)
	return minf(cap, 1.0 / (1.0 + float(C["home_k"]) * w))

## The danger remembered of one beast: the sum of its own marks (fid as known()).
func of_beast(id: int, fid := -2) -> float:
	var w := 0.0
	for m in marks:
		if int(m["beast"]) == id and known(m, fid): w += weight(m)
	return w

## The hunt (docs/simulation.md §14.8 rule 5): for every beast with marks of its own that are
## common talk (gossip.gd), the
## losses averted (its danger x loss_per_w lives, at the tribe's value of a life) against
## the squad's time (hands, at least min_hands, x trip_days at what a hand is worth now: the best of the
## Steward's weights); when worth more, the squad is sent after it (War Chief or none). Only a beast
## that can be tracked (not creeping up unseen), not already being fought, not hunted within
## retry_secs; the party follows it as it flees for chase_secs (sim's attack job); never at night, and
## only with those whose trip there weighs safe (weigh.gd: the cold, a flood). Returns those sent.
func cull() -> Array:
	var sent: Array = []
	prune()
	if on(): wary_step()
	if not on() or marks.is_empty() or sim.rest_time(): return sent # (no hunt sets out at night, as no work is handed out)
	var seen := {}
	for m in marks:
		var id := int(m["beast"])
		if id < 0 or seen.has(id): continue
		seen[id] = true
		var p = sim.pred_by_id(id)
		if p == null or p.dead or p.fled or not sim.threat.threatening(p) or sim.hunt.hidden(p): continue
		if not sim.threat.engaged([p]).is_empty(): continue
		if hunts.any(func(h): return int(h["beast"]) == id and sim.time - float(h["t"]) < float(C["hunt"]["retry_secs"])): continue # (a hunt that lost it: not again so soon)
		var worth := float(sim.soc.S["values"]["mortality"]) * of_beast(id, -1) * float(C["hunt"]["loss_per_w"]) # (what is common talk of it)
		if worth <= 0.0: continue
		var pool: Array = sim.living().filter(func(u): return sim.threat.able(u, float(C["hunt"]["min_hp"])) and u.pos.distance_to(D.VILLAGE) < float(C["hunt"]["from_r"]) \
			and sim.weigh.fits(sim.weigh.plan(u, "", "hunt"), p.pos)) # (the trip weighed: no hunt into a deadly cold or across a flood; over a ford otherwise, D.route)
		var squad: Array = sim.threat.squad([p], pool)
		if squad.is_empty(): continue
		if squad.size() < int(C["hunt"]["min_hands"]): # (a hunting party: at least min_hands, the best of the rest by threat.gd's score)
			var sc := {}
			for o in pool: sc[o.id] = sim.threat.score(o, [p])
			var rest: Array = pool.filter(func(o): return not o in squad)
			rest.sort_custom(func(a, b): return float(sc[a.id]) > float(sc[b.id]) or (float(sc[a.id]) == float(sc[b.id]) and a.id < b.id))
			while squad.size() < int(C["hunt"]["min_hands"]) and not rest.is_empty(): squad.append(rest.pop_front())
			if squad.size() < int(C["hunt"]["min_hands"]): continue
		var cost := float(squad.size()) * float(C["hunt"]["trip_days"]) * hand_worth()
		if worth <= cost: continue
		for u in squad:
			sim.set_aside(u)
			sim.assign_attack(u, p, u.job_key)
			u.job["hunt_until"] = sim.time + float(C["hunt"]["chase_secs"]) # (a hunting party tracks it even as it flees, for so long: sim's attack job)
			sim.jobs_changed(u)
			sent.append(u)
		hunts.append({"beast": id, "t": sim.time, "hands": squad.size(), "worth": snappedf(worth, 0.01), "cost": snappedf(cost, 0.01), "slain": false})
		hunts_n += 1
		if hunts.size() > 20: hunts.pop_front()
		sim.add_log(sim.tr(str(C["hunt"]["log"])) % sim.tr(p.name), "combat", squad)
	return sent

# ------------------------------------------------------------ lasting habits (docs/simulation.md §14.8 rule 7)
## A habit's config ({} = none such).
func habit_def(id: String) -> Dictionary:
	for h in C["habits"]["list"]:
		if h["id"] == id: return h
	return {}

## The largest `key` of the habits taken up (0 with none).
func _habit_max(key: String) -> float:
	var v := 0.0
	for id in habits: v = maxf(v, float(habit_def(id).get(key, 0.0)))
	return v

## How wary the tribe is of a kind of danger ("beast", "raid"): the losses that were common
## talk, fading by half every habits.half_days.
func wary(kind: String) -> float:
	if not wariness.has(kind): return 0.0
	var x: Dictionary = wariness[kind]
	return float(x["w"]) * pow(0.5, (sim.time - float(x["t"])) / (float(C["habits"]["half_days"]) * D.DAY_LEN))

## Each vice round (cull): the lives lost (deaths) of every mark that has become common talk since
## are added to its kind's wariness, and a habit whose kind is wary enough takes hold (adopt_habit()).
func wary_step() -> void:
	for m in marks:
		var p := float(m.get("pending", 0.0))
		if p <= 0.0 or not known(m, -1): continue
		var k: String = String(m["kind"]).get_slice(":", 0)
		wariness[k] = {"w": wary(k) + p, "t": sim.time}
		m["pending"] = 0.0
	for h in C["habits"]["list"]:
		if not habits.has(h["id"]) and wary(str(h["from"])) >= float(h["adopt_at"]): adopt_habit(h["id"])

## The tribe takes up a habit for good: celebrated and told like a tradition (evolution.gd
## adopt()). The operation a game master uses too.
func adopt_habit(id: String) -> void:
	var h := habit_def(id)
	if h.is_empty() or habits.has(id): return
	habits[id] = sim.day()
	sim.inv.feat("tradition", sim.tr("Adopted the tradition of %s") % sim.tr(str(h["name"])), null, {"desc": sim.tr(str(h["desc"]))})
	sim.add_log(sim.tr("A new tradition takes hold: %s - %s") % [sim.tr(str(h["name"])), sim.tr(str(h["desc"]))], "story")
	sim.popup(D.VILLAGE + Vector2(0, -90), sim.tr("Tradition: ") + sim.tr(str(h["name"])), Color("#ffd6a0"), true)

## The habits taken up, with their names (for the culture panel and a game master's world view).
func habit_names() -> Array:
	return habits.keys().map(func(id): return sim.tr(str(habit_def(id)["name"])))

## A beast was slain (sim.damage_pred): the hunts called on it are marked slain.
func slain(p: E.Predator) -> void:
	var hit := false
	for h in hunts:
		if int(h["beast"]) == p.id and not h.get("slain", false):
			h["slain"] = true
			hit = true
	if hit: hunted_slain += 1

## The kills beasts made after their first: what remembering could have prevented.
func repeat_kills() -> int:
	var n := 0
	for id in kills: n += maxi(0, int(kills[id]) - 1)
	return n

## What a hand is worth elsewhere now: the best weight of the Steward's choices (soc.weights).
func hand_worth() -> float:
	var best := 0.0
	var w: Dictionary = sim.soc.weights(false)
	for k in w: best = maxf(best, float(w[k]))
	return best

## The remembered danger, for a game master: each mark (where, of what, of which beast, how
## strong now, its news and the share of the grown-ups who have heard it), the coverage round
## the village, the hunts called, and the game's tally: our people killed by beasts, the kills
## after a beast's first (repeat_kills), hunting parties sent and beasts slain after one.
func summary() -> Dictionary:
	var out: Array = []
	for m in marks:
		var id: String = m.get("news", "")
		out.append({"at": [snappedf((m["at"] as Vector2).x, 1.0), snappedf((m["at"] as Vector2).y, 1.0)], "kind": m["kind"], "beast": m["beast"], "w": snappedf(weight(m), 0.01), "news": id, "heard": snappedf(sim.gossip.share(id), 0.01)})
	var by_beast := 0
	for id in kills: by_beast += int(kills[id])
	return {"marks": out, "coverage": snappedf(coverage(), 0.01), "hunts": hunts.duplicate(true),
		"beast_kills": by_beast, "repeat_kills": repeat_kills(), "hunts_called": hunts_n, "hunted_slain": hunted_slain,
		"wariness": {"beast": snappedf(wary("beast"), 0.01), "raid": snappedf(wary("raid"), 0.01)}, "habits": habits.duplicate()}
