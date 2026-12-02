extends RefCounted
## How a fight goes once two sides meet (sim.battle; config/battle.json; the design is
## docs/battle.md, and this is its phase 1: the model).
##
## A battle forms when fighters of two hostile sides come within engage_r of each other. A
## side is a coalition (ours, a clan's war band, a clan). Each side is cut into persistent
## groups (group_max at most): a fighter stays in their group until a join, a merge or the
## group's end moves them, never because of where they stand. A group has a cohesion (how
## well it keeps together, from the pressures on it) and a morale (whether it stands); a
## fighter has a nerve (their group's morale, their temper, their wounds) and steps back
## when it fails; a group breaks below morale.break_at, runs to its anchor and may rally
## there; a side's resolve is worked out from its breaks and its fallen, and a side whose
## resolve fails leaves the field in order if it has a commander.
##
## The narrow interface (docs/battle.md §3): only this script changes battle state, in
## update() (the tick order of §3.9: joins, the queued events, membership, cohesion and
## nerve, the groups' states, sides leaving, battles merging and ending, moments out). The
## sim's fight code reports blows and falls (on_blow, on_fall) and asks the battle how to
## move a fighter that is not simply fighting (drive_unit, drive_pred) and what a blow is
## worth (blow_mult); everyone else reads summary() and the signals.

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const Config = preload("res://scripts/config.gd")

var C: Dictionary = Config.load_cfg("battle")
var sim
var battles: Array = [] # the battles under way: see _new_battle()
var fighters := {} # entity id -> {"b": battle id, "g": group id, "st": "in" | "back" | "routed", "u": true for one of ours}
var guard := {} # entity id -> sim time until which only being struck brings them into a battle (rejoin_guard)
var queue: Array = [] # what happened in the fight code since the last update: {"k": "blow" | "fall", "id", "from"}
var on := true # (off: no battle forms, and every fight is the old one; the lab's control)
var next_battle := 1
var next_group := 1
var _geo_t := 0.0 # the next look at the groups' shape and the battles' reach (group_secs)

func _init(s) -> void:
	sim = s

# ------------------------------------------------------------ the fight code's side
## Whether `e` (a person or a clan warrior) is in a battle.
func has(e) -> bool: return fighters.has(e.id)

## A fighter's state in their battle ("in", "back", "routed"), "" outside one.
func state_of(e) -> String: return String(fighters[e.id]["st"]) if fighters.has(e.id) else ""

## A blow that landed: who was struck, and from where (the group's pressure from the sides).
func on_blow(attacker, target) -> void:
	if fighters.has(target.id): queue.append({"k": "blow", "id": target.id, "from": attacker.pos})

## Someone in a battle fell (kill_unit, damage_pred). `by` may be null.
func on_fall(e, by) -> void:
	if fighters.has(e.id): queue.append({"k": "fall", "id": e.id, "by": by.id if by else -1})

## What a blow on `target` is worth beyond the ordinary blow: the free blow on someone running.
func blow_mult(_attacker, target) -> float:
	if fighters.has(target.id) and fighters[target.id]["st"] == "routed": return float(C["morale"]["free_blow"])
	return 1.0

## Whether `attacker` may go after `target`: not after one running from a battle past
## pursuit.pursue_r from where the battle began (at0, fixed), so a rout ends in an escape.
func may_strike(_attacker, target) -> bool:
	if not fighters.has(target.id) or fighters[target.id]["st"] != "routed": return true
	var b := _battle(int(fighters[target.id]["b"]))
	return b.is_empty() or target.pos.distance_to(b["at0"]) < float(C["pursuit"]["pursue_r"])

## How much further `target` counts as for `attacker` choosing whom to go for: one who has
## stepped back from the fight is gone for only when nobody still in it is near (back_cost).
func aim_cost(_attacker, target) -> float:
	return float(C["fighter"]["back_cost"]) if fighters.has(target.id) and fighters[target.id]["st"] == "back" else 0.0

## Whether there is room for `attacker` at `target`: at most max_on_one of a battle go for one
## foe at once (the rest wait their turn or take another). Phase 2 makes this the places round it.
func room(attacker, target) -> bool:
	if not fighters.has(attacker.id) or not fighters.has(target.id): return true
	var bid := int(fighters[target.id]["b"])
	if int(fighters[attacker.id]["b"]) != bid: return true
	var n := 0
	for g in _battle(bid)["groups"]:
		for id in g["members"]:
			if id == attacker.id: continue
			var e = _ent(id)
			if e == null: continue
			if (e is E.Predator and e.prey_id == target.id) or (e is E.Unit and e.job.get("type", "") == "attack" and int(e.job.get("target_id", -1)) == target.id):
				n += 1
	return n < int(C["max_on_one"])

## One of ours in a battle, before their job runs: true while the battle moves them
## (stepping back, running, rallying, leaving the field), false to let them fight.
func drive_unit(u: E.Unit, dt: float) -> bool:
	if not fighters.has(u.id): return false
	return _drive(u, dt, sim.unit_speed(u))

## A clan warrior in a battle, before its own rules: as drive_unit.
func drive_pred(p: E.Predator, dt: float) -> bool:
	if not fighters.has(p.id): return false
	return _drive(p, dt, p.spd)

func _drive(e, dt: float, spd: float) -> bool:
	var f: Dictionary = fighters[e.id]
	var g := _group(int(f["b"]), int(f["g"]))
	if g.is_empty(): return false
	var tx: Dictionary = C["texts"]
	match String(f["st"]):
		"back":
			_go(e, f.get("back_at", e.pos), dt, spd * 0.8)
			if e is E.Unit: e.act = tx["act_back"]
			return true
		"routed":
			var arrived := _go(e, _anchor(g, e), dt, spd * float(C["pursuit"]["rout_speed"]))
			if e is E.Unit: e.act = tx["act_rally"] if arrived else tx["act_rout"]
			return true
	if g["state"] == "withdrawing":
		if _foe_within(e, int(f["b"]), float(C["reach"])) != null: return false # (caught: it fights where it stands)
		_go(e, _anchor(g, e), dt, spd * float(C["withdraw"]["speed"]))
		if e is E.Unit: e.act = tx["act_leave"]
		return true
	return false

## Walks e toward `at`; true once there.
func _go(e, at: Vector2, dt: float, spd: float) -> bool:
	if e.pos.distance_to(at) < 10.0:
		e.path = []
		return true
	if e.path.is_empty() or (e.path[e.path.size() - 1] as Vector2).distance_to(at) > 14.0: sim.set_dest(e, at)
	sim.step_move(e, dt, spd)
	return false

# ------------------------------------------------------------ who fights whom
## The coalition `e` fights for: "ours", "band:<id>" for a clan's war band (clans marching in
## one band are one side), "clan:<id>" for a clan's people on their own.
func coalition(e) -> String:
	if e is E.Unit: return "ours"
	var bid: int = sim.war.band_of(e.id)
	return "band:%d" % bid if bid >= 0 else "clan:" + String(e.clan)

## Whether two coalitions fight each other. Symmetric by definition: it depends only on the
## pair. Ours against any clan's: yes (only raiders and guards are fighters); clan against
## clan: not while no clan is at war with another (rivals.gd has no such war yet).
func hostile(a: String, b: String) -> bool:
	if a == b: return false
	return a == "ours" or b == "ours"

## Whether `e` is fighting now, and so may start or join a battle.
func fighting(e) -> bool:
	var struck := false
	if e is E.Unit:
		if e.dead or e.role == "child" or sim.in_hut(e): return false
		struck = sim.time - e.last_hit_t < float(C["hit_secs"])
		if guard.has(e.id) and sim.time < float(guard[e.id]) and not struck: return false
		return e.job.get("type", "") == "attack" or struck
	if e.dead or e.fled or e.fleeing or e.clan == "" or not e.kind in C["fighters"]["predator_kinds"]: return false
	struck = sim.time - e.hit_t < float(C["hit_secs"])
	if guard.has(e.id) and sim.time < float(guard[e.id]) and not struck: return false
	return (e.band_id < 0 and (e.raid or e.guard)) or struck

# ------------------------------------------------------------ the tick
func update(dt: float) -> void:
	if not on:
		queue = []
		return
	if battles.is_empty() and queue.is_empty() and not _any_fighting_predator(): return
	_joins()
	_apply_events()
	var geo := false
	_geo_t -= dt
	if _geo_t <= 0.0:
		_geo_t = float(C["group_secs"])
		geo = true
	for b in battles.duplicate():
		if geo and _over(b): # (first: who is left standing when it ends is who won)
			_end(b)
			continue
		_membership(b, geo)
		for g in b["groups"]: _cohesion(b, g, dt, geo)
		for g in b["groups"]: _morale(b, g, dt)
		for g in b["groups"]: _nerve(b, g)
		for g in b["groups"].duplicate(): _group_state(b, g, dt)
		for sd in b["sides"]: _side(b, sd)
	if geo: _merge_battles()
	for id in guard.keys(): # (spent guards)
		if sim.time >= float(guard[id]): guard.erase(id)

func _any_fighting_predator() -> bool:
	for p in sim.predators:
		if p.clan != "" and not p.dead and not p.fleeing and (p.raid or p.guard): return true
	return false

## Step 2: new fighters within engage_r of a hostile fighter start a battle or join one.
func _joins() -> void:
	var er := float(C["engage_r"])
	for p in sim.predators:
		if not fighting(p): continue
		var near: Array = sim.units_near(p.pos, er).filter(func(u): return fighting(u) and D.same_side(u.pos, p.pos))
		near.sort_custom(func(a, b): return a.id < b.id)
		for u in near:
			if not hostile(coalition(u), coalition(p)): continue
			var bu: int = int(fighters[u.id]["b"]) if fighters.has(u.id) else -1
			var bp: int = int(fighters[p.id]["b"]) if fighters.has(p.id) else -1
			if bu < 0 and bp < 0:
				var b := _new_battle(u.pos.lerp(p.pos, 0.5))
				_join(b, u)
				_join(b, p)
				_begins(b)
			elif bu < 0: _join(_battle(bp), u)
			elif bp < 0: _join(_battle(bu), p)

func _new_battle(at: Vector2) -> Dictionary:
	var b := {"id": next_battle, "t0": sim.time, "at": at, "at0": at, "sides": [], "groups": [], "log": [], "fought": []}
	next_battle += 1
	battles.append(b)
	return b

func _join(b: Dictionary, e) -> void:
	var key: String = coalition(e)
	var sd := _side_of(b, key)
	if sd.is_empty():
		sd = {"key": key, "clan": "" if e is E.Unit else String(e.clan), "commander": -1, "lost_t": -1.0, "had_office": false,
			"B": 0.0, "F": 0, "n0": 0, "anchor": _side_anchor(e, b), "leaving": false}
		b["sides"].append(sd)
	if not e.id in b["fought"]: # (everyone who ever fought in it, once: one who comes back is not counted again)
		b["fought"].append(e.id)
		sd["n0"] = int(sd["n0"]) + 1
	var g := {}
	var best := float(C["join_r"])
	for o in b["groups"]: # (the nearest formed group of its side with room)
		if o["side"] != key or o["state"] != "formed" or o["members"].size() >= int(C["group_max"]): continue
		var d: float = (o["centre"] as Vector2).distance_to(e.pos)
		if d < best:
			best = d
			g = o
	if g.is_empty():
		g = {"id": next_group, "side": key, "members": [], "leader": -1, "size": 0, "cohesion": float(C["cohesion"]["max"]),
			"morale": float(C["morale"]["start"]), "state": "formed", "objective": "", "rallies": 0,
			"pending": [], "losses": [], "broke_why": "", "centre": e.pos, "c_prev": e.pos, "n": Vector2.RIGHT, "n_prev": Vector2.RIGHT,
			"lead_t": sim.time, "hits": [], "out_t": 0.0, "aura": 0.0, "safe_t": 0.0, "clear_t": 0.0, "mult": 1.0, "target_c": float(C["cohesion"]["max"])}
		next_group += 1
		b["groups"].append(g)
	g["members"].append(e.id)
	g["size"] = maxi(int(g["size"]), g["members"].size())
	fighters[e.id] = {"b": b["id"], "g": g["id"], "st": "in", "u": e is E.Unit}
	guard.erase(e.id)
	_lead(b, g)
	_command(b, sd)

## Our anchor: the nearest fire to where the battle began (the village's otherwise). A clan's:
## its band's staging point, else a point anchor_dist on its way home (its village if nearer).
func _side_anchor(e, b: Dictionary) -> Vector2:
	if e is E.Unit:
		var f: E.Structure = sim.nearest_serving("warmth", b["at0"])
		return f.pos if f else D.VILLAGE
	var bid: int = sim.war.band_of(e.id)
	if bid >= 0: return sim.war.band(bid)["stage"]
	var home: Vector2 = e.den if e.den != null else e.pos
	var at0: Vector2 = b["at0"]
	if home.distance_to(at0) <= float(C["rally"]["anchor_dist"]): return home
	return at0 + (home - at0).normalized() * float(C["rally"]["anchor_dist"]) # (on the way home, out of the fight)

## Step 3: what happened in the fight code, in the order it happened.
func _apply_events() -> void:
	var evs := queue
	queue = []
	for ev in evs:
		if not fighters.has(int(ev["id"])): continue
		var f: Dictionary = fighters[int(ev["id"])]
		var b := _battle(int(f["b"]))
		var g := _group(int(f["b"]), int(f["g"]))
		if b.is_empty() or g.is_empty(): continue
		if ev["k"] == "blow":
			g["hits"].append([sim.time, ev["from"]])
			continue
		_fall(b, g, int(ev["id"]))

func _fall(b: Dictionary, g: Dictionary, id: int) -> void:
	var sd := _side_of(b, g["side"])
	sd["F"] = int(sd["F"]) + 1
	_loss(g, "fall", float(C["morale"]["fall_share"]) / maxf(1.0, float(g["size"]))) # (a death in a band of four costs more than in a band of eight)
	var e = _ent(id)
	if id == int(sd["commander"]):
		_loss(g, "commander_fall", float(C["morale"]["commander_fall"]))
		for o in b["groups"]:
			if o != g and o["side"] == sd["key"]: _loss(o, "commander_fall_other", float(C["morale"]["commander_fall_other"]))
		sd["commander"] = -1
		sd["lost_t"] = sim.time
		_moment(b, "leader_falls", {"name": _name(e)}, e)
	elif id == int(g["leader"]) and sim.time - float(g["lead_t"]) >= float(C["morale"]["lead_secs"]): # (one who has led a while: a new leader is not yet theirs)
		_loss(g, "leader_fall", float(C["morale"]["leader_fall"]))
		_moment(b, "leader_falls", {"name": _name(e)}, e)
	_out(id, false)

## Step 4: who is still in it, leaders, the commander, and the small groups folded in.
func _membership(b: Dictionary, geo: bool) -> void:
	for g in b["groups"]:
		for id in g["members"].duplicate():
			var e = _ent(id)
			if e == null or e.dead or (e is E.Predator and (e.fled or (e.fleeing and fighters[id]["st"] != "routed"))):
				_out(id, false)
			elif geo and fighters[id]["st"] == "in" and g["state"] == "formed" and _foe_within(e, int(b["id"]), float(C["leave_r"])) == null:
				_out(id, false) # (wandered off: nobody to fight near them)
			elif geo and e is E.Unit and fighters[id]["st"] == "in" and g["state"] == "formed":
				var foe = _free_foe(e, b) # (in the fight: the nearest foe with room, as a warrior picks its prey)
				if not foe is E.Predator: pass
				elif e.job.get("type", "") != "attack":
					sim.set_aside(e)
					sim.assign_attack(e, foe, e.job_key)
				elif int(e.job.get("target_id", -1)) != foe.id:
					var cur = sim.pred_by_id(int(e.job.get("target_id", -1)))
					if cur == null or cur.pos.distance_to(e.pos) > foe.pos.distance_to(e.pos) + float(C["retarget_gain"]):
						e.job["target_id"] = foe.id
						sim.jobs_changed(e)
		if g["leader"] < 0 or not fighters.has(int(g["leader"])): _lead(b, g)
	for sd in b["sides"]: _command(b, sd)
	if geo:
		for g in b["groups"]: # (one left alone joins the nearest formed group of its side)
			if g["state"] != "formed" or g["members"].size() >= int(C["min_group"]) or g["members"].is_empty(): continue
			var into := {}
			var best := float(C["join_r"])
			for o in b["groups"]:
				if o == g or o["side"] != g["side"] or o["state"] != "formed" or o["members"].size() + g["members"].size() > int(C["group_max"]): continue
				var d: float = (o["centre"] as Vector2).distance_to(g["centre"])
				if d < best:
					best = d
					into = o
			if not into.is_empty(): _merge_groups(b, into, g)
	b["groups"] = b["groups"].filter(func(g): return not g["members"].is_empty() or g["state"] == "broken")

## The group leader: the side's commander if in the group, else the best by command score.
func _lead(b: Dictionary, g: Dictionary) -> void:
	var was := int(g["leader"])
	_pick_leader(b, g)
	if int(g["leader"]) != was: g["lead_t"] = sim.time

func _pick_leader(b: Dictionary, g: Dictionary) -> void:
	var sd := _side_of(b, g["side"])
	var best := -1
	var bs := -INF
	for id in g["members"]:
		if id == int(sd.get("commander", -1)):
			g["leader"] = id
			return
		var e = _ent(id)
		if e == null: continue
		var s := command_score(e)
		if s > bs or (s == bs and id < best):
			bs = s
			best = id
	g["leader"] = best

## A side's commander: our War Chief when in the battle, a band's leader; when one falls, the
## best of the group leaders after succession_secs (twice that for a side that never had one).
func _command(b: Dictionary, sd: Dictionary) -> void:
	var cur: int = int(sd["commander"])
	if cur >= 0 and fighters.has(cur): return
	var office := -1
	for g in b["groups"]:
		if g["side"] != sd["key"]: continue
		for id in g["members"]:
			var e = _ent(id)
			if e and ((e is E.Unit and e.title == "War Chief") or (e is E.Predator and e.leader)): office = id
	if office >= 0:
		sd["commander"] = office
		sd["had_office"] = true
		for g in b["groups"]:
			if office in g["members"] and int(g["leader"]) != office:
				g["leader"] = office
				g["lead_t"] = sim.time
		return
	if float(sd["lost_t"]) < 0.0: return # (never had one: no commander)
	var wait := float(C["command"]["succession_secs"]) * (1.0 if sd["had_office"] else 2.0)
	if sim.time - float(sd["lost_t"]) < wait: return
	var best := -1
	var bs := -INF
	for g in b["groups"]:
		if g["side"] != sd["key"] or int(g["leader"]) < 0 or g["state"] == "broken": continue
		var s := command_score(_ent(int(g["leader"])))
		if s > bs or (s == bs and int(g["leader"]) < best):
			bs = s
			best = int(g["leader"])
	if best >= 0:
		sd["commander"] = best
		sd["lost_t"] = -1.0
		_moment(b, "commander", {"name": _name(_ent(best))}, _ent(best))

## How fit `e` is to lead (config command): the combat skill, the War Chief's office and
## battles fought for ours; a band's leader and its strength for a clan's.
func command_score(e) -> float:
	if e == null: return -INF
	var c: Dictionary = C["command"]
	if e is E.Unit:
		return float(c["combat"]) * e.lv("combat") + (float(c["office"]) if e.title == "War Chief" else 0.0) + float(c["battles"]) * e.battles
	return (float(c["leader"]) if e.leader else 0.0) + float(c["atk"]) * e.atk

func _merge_groups(b: Dictionary, into: Dictionary, g: Dictionary) -> void:
	var a := _count_in(into)
	var n := _count_in(g)
	if a + n > 0:
		into["morale"] = (float(into["morale"]) * a + float(g["morale"]) * n) / float(a + n)
		into["cohesion"] = (float(into["cohesion"]) * a + float(g["cohesion"]) * n) / float(a + n)
	into["rallies"] = maxi(int(into["rallies"]), int(g["rallies"]))
	for id in g["members"]:
		into["members"].append(id)
		fighters[id]["g"] = into["id"]
	into["size"] = maxi(int(into["size"]), into["members"].size())
	g["members"] = []
	_lead(b, into)

## Step 5a: the group's shape (every group_secs) and its cohesion (every tick).
func _cohesion(b: Dictionary, g: Dictionary, dt: float, geo: bool) -> void:
	var cc: Dictionary = C["cohesion"]
	if g["state"] == "broken" or g["members"].is_empty(): return
	if geo:
		var standing: Array = g["members"].filter(func(id): return fighters[id]["st"] != "routed")
		if standing.is_empty(): standing = g["members"]
		var c := Vector2.ZERO
		var walk := INF
		for id in standing:
			var e = _ent(id)
			c += e.pos
			walk = minf(walk, sim.unit_speed(e) if e is E.Unit else float(e.spd))
		c /= float(standing.size())
		var gs := float(C["group_secs"])
		g["c_prev"] = g["centre"]
		g["centre"] = c
		g["n_prev"] = g["n"]
		var foe := _nearest_foe_group(b, g)
		if not foe.is_empty() and (foe["centre"] as Vector2).distance_to(c) > 1.0: g["n"] = ((foe["centre"] as Vector2) - c).normalized()
		var pr := 0.0
		var speed: float = (c - (g["c_prev"] as Vector2)).length() / gs
		pr += float(cc["moving"]) * clampf(speed / maxf(1.0, walk), 0.0, 1.0)
		pr += float(cc["turning"]) * clampf(absf((g["n_prev"] as Vector2).angle_to(g["n"])) / gs / (PI / 2.0), 0.0, 1.0)
		var t0: float = sim.time - float(cc["press_secs"])
		g["hits"] = g["hits"].filter(func(h): return float(h[0]) >= t0)
		var quarters := {}
		for h in g["hits"]:
			var a: float = (g["n"] as Vector2).angle_to((h[1] as Vector2) - c)
			quarters[posmod(roundi(a / (PI / 2.0)), 4)] = true
		pr += clampf(float(cc["sides"]) * maxf(0.0, quarters.size() - 1.0), 0.0, 1.0)
		var rad := 20.0
		for id in standing: rad = maxf(rad, (_ent(id).pos as Vector2).distance_to(c) + 20.0)
		var inside := 0
		for e in _foes(b, g["side"]):
			if e.pos.distance_to(c) < rad and (e.pos - c).normalized().dot(g["n"]) < 0.0: inside += 1
		pr += clampf(float(cc["penetrated"]) * inside, 0.0, 1.0)
		pr += clampf(float(cc["thinned"]) * (1.0 - float(_count_in(g)) / maxf(1.0, float(g["size"]))), 0.0, 1.0)
		g["target_c"] = clampf(1.0 - pr, 0.0, float(cc["max"]))
		g["mult"] = _place_mult(b, g)
	var rate := float(cc["ease"])
	var ld = _ent(int(g["leader"]))
	var sd := _side_of(b, g["side"])
	var cm = _ent(int(sd["commander"]))
	if (ld and ld.pos.distance_to(g["centre"]) < float(cc["led_r"])) or (cm and cm.pos.distance_to(g["centre"]) < float(cc["led_r"])): rate *= float(cc["led_ease"])
	g["cohesion"] = move_toward(float(g["cohesion"]), float(g["target_c"]), rate * dt)

## How much a group's morale losses count where it stands: near its hearth, behind a wall.
func _place_mult(b: Dictionary, g: Dictionary) -> float:
	var m: Dictionary = C["morale"]
	var c: Vector2 = g["centre"]
	var k := 1.0
	var sd := _side_of(b, g["side"])
	if g["side"] == "ours":
		var f: E.Structure = sim.nearest_serving("warmth", c)
		if f and f.pos.distance_to(c) < float(m["hearth_r"]): k *= float(m["hearth_morale"])
		if sim.wall_def(c) > 0.0: k *= float(m["wall_morale"])
	elif sim.rivals.clans.has(sd["clan"]) and (sim.rivals.clans[sd["clan"]]["pos"] as Vector2).distance_to(c) < float(m["hearth_r"]):
		k *= float(m["hearth_morale"])
	return k

## Step 5b: morale, its losses paid in order at most max_drop_s a second (shocks at once).
func _morale(b: Dictionary, g: Dictionary, dt: float) -> void:
	var m: Dictionary = C["morale"]
	if g["state"] == "broken" or g["members"].is_empty(): return
	var n_in := _count_in(g)
	var foes := 0
	for e in _foes(b, g["side"]):
		if e.pos.distance_to(g["centre"]) < float(m["local_r"]): foes += 1
	if n_in > 0 and foes >= 2 * n_in:
		g["out_t"] = float(g["out_t"]) + dt
		if float(g["out_t"]) >= float(m["outnumber_secs"]): _loss(g, "outnumbered", float(m["outnumber"]) * dt)
	else: g["out_t"] = 0.0
	if float(n_in) < float(g["members"].size()) * float(m["spent_below"]): _loss(g, "spent", float(m["spent"]) * dt) # (most of it stepped back hurt or wavering: it is wasting away)
	var sd := _side_of(b, g["side"])
	var near_lead := false
	for id in [int(g["leader"]), int(sd["commander"])]:
		var e = _ent(id)
		if e and fighters.has(id) and fighters[id]["st"] == "in" and e.pos.distance_to(g["centre"]) < float(m["aura_r"]): near_lead = true
	if near_lead and float(g["aura"]) < float(m["aura_cap"]):
		var gain := minf(float(m["aura"]) * dt, float(m["aura_cap"]) - float(g["aura"]))
		g["aura"] = float(g["aura"]) + gain
		g["morale"] = minf(1.0, float(g["morale"]) + gain)
	var budget := float(m["max_drop_s"]) * dt
	while budget > 0.0 and not g["pending"].is_empty():
		var p: Array = g["pending"][0]
		var pay := minf(budget, float(p[1]))
		_pay(g, String(p[0]), pay)
		budget -= pay
		p[1] = float(p[1]) - pay
		if float(p[1]) <= 1e-6: g["pending"].pop_front()
	var t0: float = sim.time - float(C["why_secs"])
	g["losses"] = g["losses"].filter(func(l): return float(l[0]) >= t0)

## A morale loss to a group: scaled by where it stands and how ragged it is; a shock is paid
## at once, the rest queued under its cause. A broken group takes none.
func _loss(g: Dictionary, cause: String, amount: float) -> void:
	if g["state"] == "broken" or amount <= 0.0: return
	var k := float(g["mult"]) * (1.0 + float(C["cohesion"]["loose_morale"]) * (1.0 - float(g["cohesion"])))
	if cause in C["morale"]["shocks"]:
		_pay(g, cause, amount * k)
		return
	var pend: Array = g["pending"]
	if not pend.is_empty() and pend[pend.size() - 1][0] == cause: pend[pend.size() - 1][1] = float(pend[pend.size() - 1][1]) + amount * k
	else: pend.append([cause, amount * k])

func _pay(g: Dictionary, cause: String, amount: float) -> void:
	var was := float(g["morale"])
	g["morale"] = maxf(0.0, was - amount)
	g["losses"].append([sim.time, cause, was - float(g["morale"])])

## Step 5c: each fighter's nerve: step back when it fails or they are badly hurt, come back
## when both are a margin above.
func _nerve(_b: Dictionary, g: Dictionary) -> void:
	if g["state"] == "broken": return
	var fc: Dictionary = C["fighter"]
	var wb := float(C["morale"]["waver_below"])
	var fb := float(fc["fall_back_below"])
	var gap := float(fc["back_gap"])
	for id in g["members"]:
		var f: Dictionary = fighters[id]
		if f["st"] == "routed": continue
		var e = _ent(id)
		var hp: float = e.hp / maxf(1.0, e.max_hp)
		var nerve := float(g["morale"]) - float(C["morale"]["hurt_nerve"]) * (1.0 - hp)
		if e is E.Unit:
			for t in fc["temper"]:
				if e.has_trait(t): nerve += float(fc["temper"][t])
		if f["st"] == "in" and (nerve < wb or hp < fb):
			f["st"] = "back" # (a few steps behind where the group faces, fixed as they step back)
			f["back_at"] = e.pos - (g["n"] as Vector2) * float(fc["back_dist"]) + (g["n"] as Vector2).orthogonal() * float((id % 5) - 2) * 10.0
		elif f["st"] == "back" and nerve >= wb + gap and hp >= fb + gap: f["st"] = "in"

## Step 6: a group breaks, runs, rallies, leaves the field, or is gone.
func _group_state(b: Dictionary, g: Dictionary, dt: float) -> void:
	var m: Dictionary = C["morale"]
	var rc: Dictionary = C["rally"]
	match String(g["state"]):
		"formed", "withdrawing":
			var pressed: bool = not g["hits"].is_empty()
			if float(g["morale"]) < float(m["break_at"]) or (g["state"] == "withdrawing" and float(g["cohesion"]) < float(C["cohesion"]["hold_min"]) and pressed):
				_break(b, g)
			elif g["state"] == "withdrawing":
				if _foe_near_group(b, g, float(C["leave_r"])): g["clear_t"] = 0.0
				else:
					g["clear_t"] = float(g["clear_t"]) + dt
					if float(g["clear_t"]) >= float(C["disengage_secs"]): _gone(b, g, true)
		"broken":
			if int(g["rallies"]) >= int(rc["rally_max"]):
				_gone(b, g, false)
				return
			var anchor := _anchor(g, null)
			var foe = _nearest_foe_to(b, g["side"], anchor)
			if foe and foe.pos.distance_to(anchor) < float(rc["overrun_r"]):
				_gone(b, g, false)
				return
			if foe and foe.pos.distance_to(anchor) < float(rc["safe_r"]): g["safe_t"] = 0.0
			else: g["safe_t"] = float(g["safe_t"]) + dt
			if float(g["safe_t"]) >= float(rc["safe_secs"]):
				var sd := _side_of(b, g["side"])
				var cm = _ent(int(sd["commander"]))
				var k := 2.0 if g["side"] == "ours" or (cm and cm.pos.distance_to(anchor) < float(m["aura_r"])) else 1.0
				g["morale"] = minf(1.0, float(g["morale"]) + float(rc["regen"]) * k * dt)
				var at := float(rc["rally_at"]) + float(rc["rally_step"]) * int(g["rallies"])
				if float(g["morale"]) >= at:
					g["state"] = "formed"
					g["rallies"] = int(g["rallies"]) + 1
					g["morale"] = at
					g["cohesion"] = 0.0
					g["pending"] = []
					g["hits"] = []
					g["aura"] = 0.0
					g["centre"] = anchor
					_moment(b, "rallies", {"who": _group_name(b, g), "side": g["side"], "group": g["id"]}, null, anchor)
	if g["state"] == "formed": # (the routed of a rallied group come back one by one)
		for id in g["members"]:
			var f: Dictionary = fighters[id]
			if f["st"] != "routed": continue
			var e = _ent(id)
			var anchor := _anchor(g, e)
			if e.pos.distance_to(anchor) < float(rc["rally_r"]):
				var foe = _nearest_foe_to(b, g["side"], e.pos)
				if foe == null or foe.pos.distance_to(e.pos) >= float(rc["safe_r"]): f["st"] = "in"

func _break(b: Dictionary, g: Dictionary) -> void:
	var sd := _side_of(b, g["side"])
	var own_cmd: bool = int(sd["commander"]) in g["members"]
	sd["B"] = float(sd["B"]) + 1.0 + (float(C["resolve"]["commander_extra"]) if own_cmd else 0.0)
	g["broke_why"] = _why(g)
	g["state"] = "broken"
	g["pending"] = []
	g["safe_t"] = 0.0
	for id in g["members"]: fighters[id]["st"] = "routed"
	for o in b["groups"]:
		if o != g and o["side"] == g["side"] and o["state"] in ["formed", "withdrawing"] and (o["centre"] as Vector2).distance_to(g["centre"]) < float(C["morale"]["neighbour_r"]):
			_loss(o, "neighbour_break", float(C["morale"]["neighbour_break"]))
	_moment(b, "breaks", {"who": _group_name(b, g), "why": g["broke_why"], "side": g["side"], "group": g["id"]}, null, g["centre"])

## Why a group broke: the cause with the largest morale it cost over why_secs (ties: the
## order of the causes as they were first paid).
func _why(g: Dictionary) -> String:
	var tot := {}
	for l in g["losses"]:
		var c: String = l[1]
		if c == "commander_fall_other": c = "commander_fall"
		tot[c] = float(tot.get(c, 0.0)) + float(l[2])
	var best := "losses"
	var bv := -1.0
	for c in tot:
		var key: String = "losses" if c == "fall" else c
		if float(tot[c]) > bv:
			bv = float(tot[c])
			best = key
	return best

## The group leaves the battle: beaten (members go home, or to the fire) or disengaged.
func _gone(b: Dictionary, g: Dictionary, disengaged: bool) -> void:
	g["state"] = "gone"
	if not disengaged: _moment(b, "leaves", {"who": _group_name(b, g)}, null, g["centre"])
	for id in g["members"].duplicate(): _out(id, true)
	g["members"] = []
	b["groups"].erase(g)

## A fighter leaves the battle. `guarded`: beaten or disengaged, so only an attack brings them
## back in for rejoin_guard. A clan warrior goes home; one of ours is let go of the fight.
func _out(id: int, guarded: bool) -> void:
	if not fighters.has(id): return
	var f: Dictionary = fighters[id]
	var g := _group(int(f["b"]), int(f["g"]))
	if not g.is_empty(): g["members"].erase(id)
	fighters.erase(id)
	if guarded: guard[id] = sim.time + float(C["rejoin_guard"])
	var e = _ent(id)
	if e == null or e.dead: return
	if e is E.Predator:
		if guarded: e.fleeing = true
	elif guarded and e.job.get("type", "") == "attack":
		e.path = []
		sim.end_errand(e)

## Step 6b: a side whose resolve has failed leaves the field in order, if it has a commander.
func _side(b: Dictionary, sd: Dictionary) -> void:
	if sd["leaving"] or int(sd["commander"]) < 0: return
	if resolve(sd) >= float(C["resolve"]["give_up"]): return
	sd["leaving"] = true
	for g in b["groups"]:
		if g["side"] == sd["key"] and g["state"] == "formed":
			g["state"] = "withdrawing"
			g["objective"] = "leave"
			g["clear_t"] = 0.0
	_moment(b, "leaves", {"who": _side_name(sd)}, null, _side_centre(b, sd))

## A side's resolve in a battle (docs/battle.md §3.2): worked out from its counters, never stored.
func resolve(sd: Dictionary) -> float:
	var r: Dictionary = C["resolve"]
	return clampf(float(r["start"]) - float(r["per_break"]) * float(sd["B"]) - float(r["loss"]) * float(sd["F"]) / maxf(1.0, float(sd["n0"])), 0.0, 1.0)

## Step 8: battles whose fights touch, with a side in common, become one (the older keeps its id).
func _merge_battles() -> void:
	var i := 0
	while i < battles.size():
		var j := i + 1
		while j < battles.size():
			if _touch(battles[i], battles[j]):
				_merge_into(battles[i], battles[j])
				battles.remove_at(j)
			else: j += 1
		i += 1

func _touch(a: Dictionary, b: Dictionary) -> bool:
	var shared := false
	for sa in a["sides"]:
		if not _side_of(b, sa["key"]).is_empty(): shared = true
	if not shared: return false
	var r := float(C["merge_r"])
	for x in _all(a):
		for y in _all(b):
			if hostile(coalition(x), coalition(y)) and x.pos.distance_to(y.pos) < r: return true
	return false

func _merge_into(a: Dictionary, b: Dictionary) -> void:
	for sb in b["sides"]:
		var sa := _side_of(a, sb["key"])
		if sa.is_empty():
			a["sides"].append(sb)
			continue
		sa["B"] = float(sa["B"]) + float(sb["B"])
		sa["F"] = int(sa["F"]) + int(sb["F"])
		sa["n0"] = int(sa["n0"]) + int(sb["n0"])
		if int(sa["commander"]) < 0 or command_score(_ent(int(sb["commander"]))) > command_score(_ent(int(sa["commander"]))): sa["commander"] = sb["commander"]
	for g in b["groups"]:
		a["groups"].append(g)
		for id in g["members"]: fighters[id]["b"] = a["id"]
	for id in b["fought"]:
		if not id in a["fought"]: a["fought"].append(id)
	a["log"].append_array(b["log"])
	a["log"].sort_custom(func(x, y): return float(x["t"]) < float(y["t"]))
	_moment(a, "merged", {})

## A battle is over when no two fighters of hostile sides in it are within leave_r.
func _over(b: Dictionary) -> bool:
	var r := float(C["leave_r"])
	var es := _all(b)
	for i in es.size():
		for j in range(i + 1, es.size()):
			if hostile(coalition(es[i]), coalition(es[j])) and es[i].pos.distance_to(es[j].pos) < r: return false
	return true

func _end(b: Dictionary) -> void:
	var standing := {}
	for g in b["groups"]:
		if g["state"] in ["formed", "withdrawing"] and _count_in(g) > 0: standing[g["side"]] = true # (a side stands while someone of it still fights)
	var win := winner(b, standing)
	var how: String = C["texts"]["even"]
	if win == "ours": how = C["texts"]["won"]
	elif win != "": how = C["texts"]["lost"]
	for g in b["groups"]:
		for id in g["members"].duplicate(): _out(id, false)
	for id in b["fought"]:
		var u: E.Unit = sim.unit_by_id(id)
		if u: u.battles += 1
	_moment(b, "ends", {"how": tr(how)})
	battles.erase(b)
	var rep := report(b)
	rep["standing"] = standing.keys()
	rep["winner"] = win
	sim.battle_ended.emit(rep)

## Who won a battle as it ends: the side whose resolve (its breaks and its fallen) is higher
## than every other's by win_margin; "" for neither. Who happens to be on their feet at the last
## moment does not decide it.
func winner(b: Dictionary, _standing: Dictionary) -> String:
	var best := ""
	var br := -1.0
	var second := -1.0
	for sd in b["sides"]:
		var r := resolve(sd)
		if r > br:
			second = br
			br = r
			best = sd["key"]
		elif r > second: second = r
	return best if br - second >= float(C["win_margin"]) else ""

## The battle as it ended: for the chronicle, a game master and the tests.
func report(b: Dictionary) -> Dictionary:
	var sides: Array = []
	for sd in b["sides"]:
		sides.append({"side": sd["key"], "fallen": sd["F"], "fought": sd["n0"], "breaks": sd["B"], "resolve": snappedf(resolve(sd), 0.01)})
	var whys: Array = []
	for m in b["log"]:
		if m["kind"] == "breaks": whys.append(m.get("why", ""))
	return {"id": b["id"], "secs": snappedf(sim.time - float(b["t0"]), 0.1), "sides": sides, "moments": b["log"].map(func(m): return m["kind"]), "broke_why": whys}

# ------------------------------------------------------------ moments
func _begins(b: Dictionary) -> void:
	var them := ""
	for sd in b["sides"]:
		if sd["key"] != "ours": them = _side_name(sd)
	var at: Vector2 = b["at"]
	_moment(b, "begins", {"ours": tr(C["texts"]["our_men"]), "them": them}, null, at)
	sim.battle_started.emit({"id": b["id"], "at": [roundi(at.x), roundi(at.y)]})

func _moment(b: Dictionary, kind: String, vars: Dictionary, who = null, at = null) -> void:
	var where: Vector2 = at if at != null else (who.pos if who != null else b["at"])
	var m := {"t": sim.time, "kind": kind, "battle": b["id"], "at": [roundi(where.x), roundi(where.y)]}
	for k in vars: m[k] = vars[k]
	b["log"].append(m)
	var tx: Dictionary = C["texts"]
	if tx.has(kind):
		var line: String = sim.story.text(tx[kind], vars)
		sim.add_log(line, "combat")
	if kind == "breaks": sim.popup(where + Vector2(0, -34), tr(tx["popup_break"]), Color("#ff9b7a"), true)
	elif kind == "rallies": sim.popup(where + Vector2(0, -34), tr(tx["popup_rally"]), Color("#ffe08a"), true)
	sim.battle_moment.emit(m)

func _side_name(sd: Dictionary) -> String:
	if sd["key"] == "ours": return tr(C["texts"]["our_men"])
	var c: Dictionary = sim.rivals.clans.get(sd["clan"], {})
	return sim.story.text(C["texts"]["their_men"], {"clan_name": tr(String(c.get("name", "?")))})

func _group_name(b: Dictionary, g: Dictionary) -> String: return _side_name(_side_of(b, g["side"]))

func _name(e) -> String: return tr(e.name) if e != null else "?"

# ------------------------------------------------------------ queries
func _battle(id: int) -> Dictionary:
	for b in battles:
		if int(b["id"]) == id: return b
	return {}

func _group(bid: int, gid: int) -> Dictionary:
	var b := _battle(bid)
	if b.is_empty(): return {}
	for g in b["groups"]:
		if int(g["id"]) == gid: return g
	return {}

func _side_of(b: Dictionary, key: String) -> Dictionary:
	for sd in b["sides"]:
		if sd["key"] == key: return sd
	return {}

func _ent(id: int):
	if id < 0: return null
	if fighters.has(id) and not bool(fighters[id]["u"]): return sim.pred_by_id(id)
	var u: E.Unit = sim.unit_by_id(id)
	if u: return u
	return sim.pred_by_id(id)

## Everyone in a battle, in group then member order.
func _all(b: Dictionary) -> Array:
	var out: Array = []
	for g in b["groups"]:
		for id in g["members"]:
			var e = _ent(id)
			if e: out.append(e)
	return out

## The fighters of b hostile to `key` who are fighting (not running, not stepped back).
func _foes(b: Dictionary, key: String) -> Array:
	var out: Array = []
	for g in b["groups"]:
		if not hostile(key, g["side"]) or g["state"] == "broken": continue
		for id in g["members"]:
			if fighters[id]["st"] != "in": continue
			var e = _ent(id)
			if e: out.append(e)
	return out

func _foe_within(e, bid: int, r: float):
	var b := _battle(bid)
	if b.is_empty(): return null
	var key: String = coalition(e)
	for g in b["groups"]:
		if not hostile(key, g["side"]): continue
		for id in g["members"]:
			var o = _ent(id)
			if o and o.pos.distance_to(e.pos) < r: return o
	return null

## The nearest foe of e's in their battle within engage_r with room for e, else null.
func free_foe(e):
	if not fighters.has(e.id): return null
	return _free_foe(e, _battle(int(fighters[e.id]["b"])))

func _free_foe(e, b: Dictionary):
	var best = null
	var bd := float(C["engage_r"])
	var key := coalition(e)
	for g in b["groups"]:
		if not hostile(key, g["side"]) or g["state"] == "broken": continue
		for id in g["members"]:
			if fighters[id]["st"] == "routed": continue
			var o = _ent(id)
			if o == null: continue
			var d: float = o.pos.distance_to(e.pos) + aim_cost(e, o)
			if d < bd and room(e, o):
				bd = d
				best = o
	return best

func _nearest_foe_to(b: Dictionary, key: String, at: Vector2):
	var best = null
	var bd := INF
	for e in _foes(b, key):
		var d: float = e.pos.distance_to(at)
		if d < bd:
			bd = d
			best = e
	return best

func _foe_near_group(b: Dictionary, g: Dictionary, r: float) -> bool:
	for id in g["members"]:
		var e = _ent(id)
		if e and _foe_within(e, int(b["id"]), r) != null: return true
	return false

func _nearest_foe_group(b: Dictionary, g: Dictionary) -> Dictionary:
	var best := {}
	var bd := INF
	for o in b["groups"]:
		if not hostile(g["side"], o["side"]) or o["state"] == "broken" or o["members"].is_empty(): continue
		var d: float = (o["centre"] as Vector2).distance_to(g["centre"])
		if d < bd:
			bd = d
			best = o
	return best

func _count_in(g: Dictionary) -> int:
	var n := 0
	for id in g["members"]:
		if fighters.has(id) and fighters[id]["st"] == "in": n += 1
	return n

## Where a group runs to or leaves for: its side's anchor (a clan's warrior leaving: home).
func _anchor(g: Dictionary, e) -> Vector2:
	for b in battles:
		var sd := _side_of(b, g["side"])
		if not sd.is_empty() and g in b["groups"]:
			if g["state"] == "withdrawing" and e is E.Predator and e.den != null: return e.den
			return sd["anchor"]
	return D.VILLAGE

func _side_centre(b: Dictionary, sd: Dictionary) -> Vector2:
	var c := Vector2.ZERO
	var n := 0
	for g in b["groups"]:
		if g["side"] == sd["key"]:
			c += g["centre"]
			n += 1
	return c / float(n) if n > 0 else b["at"]

# ------------------------------------------------------------ for a game master
## Every battle: its sides (commander, resolve, fallen), groups (state, morale, cohesion,
## members, why it broke) and its last moments.
func summary() -> Dictionary:
	var out: Array = []
	for b in battles:
		var sides: Array = []
		for sd in b["sides"]:
			var gs: Array = []
			for g in b["groups"]:
				if g["side"] != sd["key"]: continue
				gs.append({"id": g["id"], "state": g["state"], "objective": g["objective"], "morale": snappedf(float(g["morale"]), 0.01),
					"cohesion": snappedf(float(g["cohesion"]), 0.01), "members": g["members"].size(), "in": _count_in(g),
					"leader": g["leader"], "rallies": g["rallies"], "broke_why": g["broke_why"]})
			sides.append({"side": sd["key"], "commander": sd["commander"], "resolve": snappedf(resolve(sd), 0.01), "fallen": sd["F"],
				"fought": sd["n0"], "breaks": sd["B"], "leaving": sd["leaving"], "groups": gs})
		var at: Vector2 = b["at0"]
		out.append({"id": b["id"], "secs": snappedf(sim.time - float(b["t0"]), 0.1), "at": [roundi(at.x), roundi(at.y)], "sides": sides,
			"moments": b["log"].slice(maxi(0, b["log"].size() - 6))})
	return {"battles": out}
