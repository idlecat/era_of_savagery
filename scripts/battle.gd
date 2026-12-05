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
	wounds_on = bool(C["wounds"]["on"])

# ------------------------------------------------------------ the fight code's side
## Whether `e` (a person or a clan warrior) is in a battle.
func has(e) -> bool: return fighters.has(e.id)

## A fighter's state in their battle ("in", "back", "routed"), "" outside one.
func state_of(e) -> String: return String(fighters[e.id]["st"]) if fighters.has(e.id) else ""

## A blow that landed: who was struck, from where (the group's pressure from the sides) and how
## hard (`dmg`: its wounds cost the group heart, morale.wounds).
func on_blow(attacker, target, dmg := 0.0) -> void:
	if fighters.has(target.id): queue.append({"k": "blow", "id": target.id, "from": attacker.pos, "dmg": dmg})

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

## Whether there is room for `attacker` at `target` (docs/battle.md §3.4, engagement places):
## round each foe lie equal arcs; an arc is closed while one of the foe's friends stands in it
## within file_w of it, and at most max_on_one are taken at once. One who already holds a place
## at it has room; a long weapon (over_reach) strikes past a friend between without one.
func room(attacker, target) -> bool:
	if not fighters.has(attacker.id) or not fighters.has(target.id): return true
	if int(fighters[attacker.id]["b"]) != int(fighters[target.id]["b"]): return true
	var f: Dictionary = fighters[attacker.id]
	if int(f.get("tgt", -1)) == target.id and int(f.get("place", -1)) >= 0: return true
	if _past_friend(attacker, target): return true
	return _open_place(attacker, target) >= 0

## How many may set on `target` at once: battle.json max_on_one, or a beast's own max_on (a
## band rings a saber-tooth).
func max_on(target) -> int:
	if target is E.Predator and target.clan == "": return int(C["beasts"].get(String(target.kind), {}).get("max_on", C["max_on_one"]))
	return int(C["max_on_one"])

## The number of places round a foe (arcs of file_w at place_r).
func _places() -> int: return maxi(4, floori(TAU * float(C["line"]["place_r"]) / float(C["line"]["file_w"])))

func _arc(from: Vector2, at: Vector2) -> int:
	var k := _places()
	return posmod(roundi((from - at).angle() / (TAU / float(k))), k)

## The free place at `target` nearest the side `attacker` comes from, -1 if none.
func _open_place(attacker, target) -> int:
	var tf: Dictionary = fighters[target.id]
	var b := _battle(int(tf["b"]))
	var k := _places()
	var closed := {}
	var claims := 0
	var reach := float(C["line"]["file_w"]) * 1.5
	for g in b["groups"]:
		for id in g["members"]:
			if id == target.id or id == attacker.id: continue
			var o = _ent(id)
			if o == null: continue
			var of: Dictionary = fighters[id]
			if g["side"] == tf.get("side", "") and of["st"] != "routed" and o.pos.distance_to(target.pos) < reach:
				closed[_arc(o.pos, target.pos)] = true # (a friend of the foe's covers that side of it)
			if int(of.get("tgt", -1)) == target.id and int(of.get("place", -1)) >= 0:
				closed[int(of["place"])] = true
				claims += 1
	if claims >= max_on(target): return -1
	if D.river_dist(target.pos) < D.RIVER_HALF + float(C["line"]["place_r"]) + 10.0: # (the ground: no place stands in deep water, so at a ford a man is met only from the ford: docs/battle.md §3.7)
		for i in k:
			if D.is_water(target.pos + Vector2.from_angle(float(i) * TAU / float(k)) * float(C["line"]["file_w"])): closed[i] = true
	var want := _arc(attacker.pos, target.pos)
	var body := float(C["line"]["body_r"])
	var rr := reach_of(attacker) - 4.0
	for d in range(0, k / 2 + 1):
		for i in [posmod(want + d, k), posmod(want - d, k)]:
			if closed.has(i): continue
			var spot: Vector2 = target.pos + Vector2.from_angle(float(i) * TAU / float(k)) * rr
			if _crowded(spot, body, attacker, target): continue # (bodies take room: no place where another already stands)
			if _screened(attacker.pos, spot, String(tf.get("side", "")), body): continue # (a line is a wall of bodies: no going through it to a place behind)
			return i
	return -1

## Whether the straight way from `a` to `b` passes within `r` of a fighter of side `side` still
## standing (in or stepped back): one cannot walk through a line to get behind it.
func _screened(a: Vector2, b: Vector2, side: String, r: float) -> bool:
	var seg := b - a
	var len2 := seg.length_squared()
	if len2 < 1.0: return false
	for bt in battles:
		for g in bt["groups"]:
			if g["side"] != side or g["state"] == "broken": continue
			for id in g["members"]:
				if fighters[id]["st"] == "routed": continue
				var o = _ent(id)
				if o == null: continue
				var t: float = clampf((o.pos - a).dot(seg) / len2, 0.0, 1.0)
				if t > 0.05 and t < 0.95 and (a + seg * t).distance_to(o.pos) < r: return true
	return false

## Whether a fighter of any side (not `a`, not `t`) stands within `r` of `at`, or has taken a
## place there (one still walking to it holds it as much as one standing in it).
func _crowded(at: Vector2, r: float, a, t) -> bool:
	for u in sim.units_near(at, r):
		if u != a and u != t and fighters.has(u.id) and fighters[u.id]["st"] != "routed": return true
	for p in sim.predators:
		if p != a and p != t and not p.dead and fighters.has(p.id) and fighters[p.id]["st"] != "routed" and p.pos.distance_to(at) < r: return true
	if not fighters.has(a.id): return false
	var b := _battle(int(fighters[a.id]["b"]))
	for g in b["groups"]:
		for id in g["members"]:
			if id == a.id: continue
			var f: Dictionary = fighters[id]
			var pl := int(f.get("place", -1))
			var tg = _ent(int(f.get("tgt", -1))) if pl >= 0 else null
			if tg == null: continue
			var e = _ent(id)
			if e == null: continue
			var spot: Vector2 = tg.pos + Vector2.from_angle(float(pl) * TAU / float(_places())) * (reach_of(e) - 4.0)
			if spot.distance_to(at) < r: return true
	return false

## Whether a friend of `attacker`'s stands between it and `target`, and its weapon reaches past.
func _past_friend(attacker, target) -> bool:
	if reach_of(attacker) < float(C["line"]["over_reach"]): return false
	var f: Dictionary = fighters[attacker.id]
	var g := _group(int(f["b"]), int(f["g"]))
	if g.is_empty(): return false
	var seg: Vector2 = target.pos - attacker.pos
	for id in g["members"]:
		if id == attacker.id or fighters[id]["st"] != "in": continue
		var o = _ent(id)
		var t: float = (o.pos - attacker.pos).dot(seg) / maxf(1.0, seg.length_squared())
		if t > 0.1 and t < 0.95 and (attacker.pos + seg * t).distance_to(o.pos) < float(C["line"]["file_w"]): return true
	return false

## How far `e` strikes (its weapon's reach).
func reach_of(e) -> float:
	if e is E.Unit: return sim.arms.reach(e)
	return float(_weapon(e).get("reach", 24.0))

## The weapon `e` fights with: a person's wielded one, a clan warrior's of its clan's age.
func _weapon(e) -> Dictionary:
	if e is E.Unit: return sim.arms.wielded(e)
	if e.clan == "": return C["beasts"].get(String(e.kind), {"reach": 20.0}) # (a beast's bite: no weapon's tricks)
	var w: Dictionary = sim.arms.def(String(e.weapon))
	return w if not w.is_empty() else sim.arms.def("club")

## What a clan of era `era` fights with (battle.json clan_weapons: the last whose era has come).
func clan_weapon(era: int) -> String:
	var out := "club"
	for row in C["clan_weapons"]:
		if era >= int(row["era"]): out = String(row["weapon"])
	return out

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
	if int(f.get("carry", -1)) >= 0 and _carry(e, f, g, dt, spd): return true # (carrying one of theirs out of the fight)
	match String(f["st"]):
		"down": # (lying wounded: where they fell, or carried)
			e.path = []
			if e is E.Unit:
				e.act = tx["act_down"]
				e.doing = ""
			return true
		"back":
			_go(e, f.get("back_at", e.pos), dt, spd * 0.8)
			if e is E.Unit: e.act = tx["act_back"]
			return true
		"routed":
			var arrived := _go(e, _anchor(g, e), dt, spd * float(C["pursuit"]["rout_speed"]))
			if e is E.Unit: e.act = tx["act_rally"] if arrived else tx["act_rout"]
			return true
	var ranged: bool = e is E.Unit and not sim.arms.ranged(e).is_empty() # (slings and bows: the screen, _missile)
	if g["state"] == "withdrawing":
		if _foe_within(e, int(f["b"]), float(C["reach"])) != null: # (caught: it fights where it stands)
			if ranged: _missile(e, f, g, dt, spd)
			else: _fight(e, f, g, dt, spd)
			return true
		_go(e, _anchor(g, e), dt, spd * float(C["withdraw"]["speed"]))
		if e is E.Unit: e.act = tx["act_leave"]
		return true
	var duel: Dictionary = _battle(int(f["b"])).get("duel", {})
	if not duel.is_empty() and duel.get("side_a", "") != "": # (the lines stand and watch two champions)
		if e.id == int(duel["a"]) or e.id == int(duel["b"]):
			f["tgt"] = int(duel["b"]) if e.id == int(duel["a"]) else int(duel["a"])
			f["place"] = 0
		elif f["side"] == duel["side_a"] or f["side"] == duel["side_b"]:
			f["tgt"] = -1
			f["place"] = -1
			if e is E.Unit:
				e.act = tx["act_watch"]
				e.doing = ""
				e.face = _ent(int(duel["a"])).pos if _ent(int(duel["a"])) != null else null
			return true
	if ranged:
		_missile(e, f, g, dt, spd)
		return true
	_fight(e, f, g, dt, spd)
	return true

## A sling or a bow in a battle (docs/battle.md §3.4, the screen): it stands missile_gap behind
## its own group, shoots the nearest foe within its range that stands clear of everyone of its
## own side (clear_r: no shots into a scrum), and steps back from anyone who comes within its keep
## (hunt.gd's archery: the shot, its harm and its flight).
func _missile(e, f: Dictionary, g: Dictionary, dt: float, spd: float) -> void:
	var b := _battle(int(f["b"]))
	var w: Dictionary = sim.arms.ranged(e)
	var rng := float(w.get("range", 100.0))
	var best = null
	var bd := rng
	for og in b["groups"]:
		if not hostile(g["side"], og["side"]) or og["state"] == "broken": continue
		for id in og["members"]:
			var o = _ent(id)
			if o == null or o.dead or not _target_ok(e, o, b): continue
			var d: float = o.pos.distance_to(e.pos)
			if d >= bd or _near_own(o.pos, g["side"], _clear_r(o)): continue
			bd = d
			best = o
	f["tgt"] = best.id if best != null else -1
	if best == null:
		var back: Vector2 = (g["centre"] as Vector2) - (g["n"] as Vector2) * float(C["line"]["missile_gap"])
		_go(e, back + Vector2.from_angle(float(e.id % 7) * 0.9) * 14.0, dt, spd)
		e.act = "Fighting"
		return
	sim.hunt.shoot(e, best, dt)

## How clear of our own a foe must stand to be shot at: line.clear_r, or a beast's own.
func _clear_r(o) -> float:
	if o is E.Predator and o.clan == "": return float(C["beasts"].get(String(o.kind), {}).get("clear_r", C["line"]["clear_r"]))
	return float(C["line"]["clear_r"])

## Whether anyone of side `side` still in the fight stands within `r` of `at`.
func _near_own(at: Vector2, side: String, r: float) -> bool:
	if r <= 0.0: return false
	for bt in battles:
		for g in bt["groups"]:
			if g["side"] != side or g["state"] == "broken": continue
			for id in g["members"]:
				var o = _ent(id)
				if o != null and fighters[id]["st"] != "routed" and o.pos.distance_to(at) < r: return true
	return false

# ------------------------------------------------------------ the melee (docs/battle.md §3.3-3.4)
## A fighter in the fight, every tick: keep a foe (one with a place free for them; for one in a
## line, one near their slot), go to their place at it (or their slot, with none), strike when
## in reach. One rule for both sides: our people and clan warriors move and strike alike here.
func _fight(e, f: Dictionary, g: Dictionary, dt: float, spd: float) -> void:
	var b := _battle(int(f["b"]))
	var t = _ent(int(f.get("tgt", -1)))
	var dueling: bool = _duellists(b, e, t)
	if t != null and not dueling and not _target_ok(e, t, b): t = null
	if not dueling and (t == null or sim.time >= float(f.get("pick_t", 0.0))):
		f["pick_t"] = sim.time + float(C["group_secs"])
		var nt = _pick(e, f, g, b)
		if nt != t:
			f["place"] = -1
			t = nt
		f["tgt"] = t.id if t != null else -1
		if t != null and int(f["place"]) < 0 and not _past_friend(e, t): f["place"] = _open_place(e, t)
	if e is E.Unit:
		e.act = "Fighting"
		e.doing = "fight"
	var reach := reach_of(e)
	var slot = _slot_pos(e, f, g)
	if t == null:
		f["place"] = -1
		var tac: String = g.get("tactic", "fight")
		if slot != null: _go(e, slot, dt, spd)
		elif tac in ["hold", "reserve", "rear"]: _go(e, (g["post"] as Vector2) + Vector2.from_angle(float(e.id % 7) * 0.9) * 12.0, dt, spd * 0.8) # (at its post)
		elif tac == "flank" and g.has("flank_at"): _go(e, g["flank_at"], dt, spd) # (round to the foe's side)
		elif e.id == int(_side_of(b, g["side"]).get("commander", -1)) and e.pos.distance_to(g["centre"]) > float(C["line"]["file_w"]): _go(e, g["centre"], dt, spd * 0.8) # (the commander keeps among them)
		elif e.pos.distance_to(b["at0"]) > float(C["hold_r"]): _go(e, b["at0"], dt, spd * 0.6) # (nobody to strike: back to hold the field)
		f["run"] = false
		_still(e, f)
		if e is E.Unit:
			e.face = null
			if slot == null: e.doing = ""
		return
	var spot: Vector2 = t.pos
	var d: float = e.pos.distance_to(t.pos)
	var arc_off: int = absi(posmod(_arc(e.pos, t.pos) - int(f["place"]) + _places() / 2, _places()) - _places() / 2)
	if slot != null and t.pos.distance_to(slot) <= reach + float(C["line"]["step_out"]): # (a line strikes from its slots: it steps at most step_out from its slot toward the foe, so the front stays a front)
		var want: Vector2 = t.pos + ((slot as Vector2) - t.pos).normalized() * (reach - 4.0)
		spot = (slot as Vector2) + (want - (slot as Vector2)).limit_length(float(C["line"]["step_out"]))
		if d <= reach - 2.0 and e.pos.distance_to(slot) <= float(C["line"]["step_out"]): spot = e.pos # (in reach from its place: it stands and strikes)
	elif d <= reach - 2.0 and (int(f["place"]) < 0 or arc_off <= 1): spot = e.pos # (in reach, on its side of the foe: it stands and strikes)
	elif int(f["place"]) >= 0: spot = t.pos + Vector2.from_angle(float(f["place"]) * TAU / float(_places())) * (reach - 4.0)
	else: spot = t.pos + (e.pos - t.pos).normalized() * (reach - 4.0)
	var from_pos: Vector2 = e.pos
	_go(e, spot, dt, spd, 2.0) # (close: a melee place is a step, not a stroll)
	_running(e, f, t, from_pos, dt, spd)
	if e is E.Unit: e.face = t.pos
	f["melee"] = true # (it strikes when battle.update resolves the tick's blows, all at once: _resolve_strikes)

## The charge and the set spear's stillness (docs/battle.md §3.4): one who comes into the last
## charge_r of its foe at charge_speed of its walk or more, and keeps that pace to the blow, is
## charging; one who has moved less than set_still for set_secs is set.
func _running(e, f: Dictionary, t, from_pos: Vector2, dt: float, spd: float) -> void:
	var ch: Dictionary = C["charge"]
	var fast: bool = dt > 0.0 and e.pos.distance_to(from_pos) / dt >= float(ch["charge_speed"]) * spd
	var d: float = e.pos.distance_to(t.pos) if t != null else INF
	if d > float(ch["charge_r"]): f["run"] = fast
	elif d > reach_of(e): f["run"] = bool(f.get("run", false)) and fast
	_still(e, f)

func _still(e, f: Dictionary) -> void:
	var ch: Dictionary = C["charge"]
	if not f.has("still_at") or e.pos.distance_to(f["still_at"]) > float(ch["set_still"]):
		f["still_at"] = e.pos
		f["still_t"] = sim.time

## Whether `t` stands set against a charge from `a`: a weapon that braces, in a line, still for
## set_secs, and `a` in front of its group.
func _set_against(t, a) -> bool:
	if not fighters.has(t.id) or not bool(_weapon(t).get("brace", false)): return false
	var tf: Dictionary = fighters[t.id]
	var tg := _group(int(tf["b"]), int(tf["g"]))
	if tg.is_empty() or not bool(_formation(tg).get("slots", false)): return false
	if sim.time - float(tf.get("still_t", sim.time)) < float(C["charge"]["set_secs"]): return false
	return (a.pos - t.pos).normalized().dot(tg["n"]) > cos(deg_to_rad(float(C["charge"]["front_deg"])))

func _target_ok(e, t, b: Dictionary) -> bool:
	if t.dead or not fighters.has(t.id) or int(fighters[t.id]["b"]) != int(b["id"]): return false
	if fighters[t.id]["st"] == "down": return false # (nobody goes for one lying wounded)
	if not hostile(String(fighters[e.id]["side"]), String(fighters[t.id]["side"])): return false
	return may_strike(e, t) and t.pos.distance_to(e.pos) < float(C["engage_r"])

## The foe for `e`: in a line, the nearest to their slot within reach + line.step_out of it (a
## line strikes from its slots); in a swarm, the nearest within engage_r; only one with room for
## them (a free place, or past a friend).
func _pick(e, f: Dictionary, g: Dictionary, b: Dictionary):
	var slot = _slot_pos(e, f, g)
	var from: Vector2 = slot if slot != null else e.pos
	var lim: float = reach_of(e) - 6.0 + float(C["line"]["step_out"]) if slot != null else float(C["engage_r"]) # (a line: what it can strike from a step out of its slot)
	var tac: String = g.get("tactic", "fight")
	if tac in ["hold", "reserve", "rear"] and slot == null: # (a group holding its post fights only what comes to it)
		from = g["post"]
		lim = reach_of(e) + float(C["line"]["slack"]) + float(C["hold_r"])
	elif slot == null and e.id == int(_side_of(b, g["side"]).get("commander", -1)): # (a commander in a crowd keeps to the middle of it and fights what comes at them)
		from = g["centre"]
		lim = reach_of(e) + float(C["line"]["slack"])
	elif tac == "flank" and g.has("flank_at") and e.pos.distance_to(g["flank_at"]) > float(C["command"]["flank_d"]):
		lim = reach_of(e) + float(C["line"]["slack"]) # (on the way round: only what stands in its way)
	var best = _nearest_with_room(e, f, g, b, from, lim, false)
	if best == null and slot != null and tac in ["fight", "commit"]: # (nothing before its slot)
		best = _nearest_with_room(e, f, g, b, from, float(C["line"]["wheel_r"]), int(f.get("slot", -1)) >= int(g.get("front_k", 0))) # (the front rank helps along the front; a rank behind waits its turn, and turns only on one coming round the end)
	return best

## The nearest foe of `e` within `lim` of `from` with room for it; `unfaced`: only one beyond
## reach + step_out of every front slot of its group (the front is meeting the others).
func _nearest_with_room(e, f: Dictionary, g: Dictionary, b: Dictionary, from: Vector2, lim: float, unfaced: bool):
	var best = null
	var bd := lim
	var cur := int(f.get("tgt", -1))
	var front: Array = (g.get("slots", []) as Array).slice(0, int(g.get("front_k", 0))) if unfaced else []
	var faced_r: float = reach_of(e) - 6.0 + float(C["line"]["step_out"])
	for og in b["groups"]:
		if not hostile(g["side"], og["side"]): continue
		for id in og["members"]:
			var o = _ent(id)
			if o == null or not _target_ok(e, o, b): continue
			var d: float = o.pos.distance_to(from)
			if d >= bd: continue
			if unfaced and front.any(func(sp): return o.pos.distance_to(sp) <= faced_r): continue
			if id == cur or room(e, o):
				bd = d
				best = o
	return best

## Step 1 of the tick (docs/battle.md §3.9): the blows declared while everyone moved, struck
## together. Every harm is worked out first from the field as it stands after the moves, then
## all are dealt, so the order the fighters act in a tick decides nothing: one who falls this
## tick still lands the blow they struck in it. Each blow follows the contract of §3.4; its
## consequences are the game's own (sim.blow_on_pred / blow_on_unit / blow_clan_on_clan), then
## the blow time, stamina, the stagger and the flanking blow's cost in morale.
func _resolve_strikes() -> void:
	var plan: Array = [] # [attacker, target, harm, crit, flank, out_of_turn, charging]
	var staggers: Array = []
	var ch: Dictionary = C["charge"]
	for b in battles:
		for g in b["groups"]:
			for id in g["members"]:
				var f: Dictionary = fighters[id]
				if f["st"] != "in" or not f.get("melee", false): continue
				f["melee"] = false
				if g["state"] == "broken" and not f.get("last", false): continue # (a broken group strikes no more, but one making a last stand does)
				var a = _ent(id)
				var t = _ent(int(f.get("tgt", -1)))
				if a == null or a.dead or t == null or t.dead or not fighters.has(t.id) or a.cd > 0.0: continue
				if a.pos.distance_to(t.pos) > reach_of(a) or not (int(f["place"]) >= 0 or _past_friend(a, t) or _duellists(b, a, t)): continue
				var charging: bool = bool(f.get("run", false)) and float(g["cohesion"]) >= float(ch["charge_min"])
				f["run"] = false
				if charging and _set_against(t, a): # (the charge turned round: the spear strikes first, out of turn, and the charger reels)
					var dmg_t := harm(t, a, sim.blow_roll(), false, false) * float(ch["set_mult"])
					var crit_t: bool = t is E.Unit and randf() < 0.05 * t.lv("forage") + sim.arms.crit(t)
					plan.append([t, a, dmg_t, crit_t, false, true, false])
					staggers.append([a, float(ch["stagger_secs"])])
					_moment(b, "spears_hold", {"who": _group_name(b, _group(int(fighters[t.id]["b"]), int(fighters[t.id]["g"]))), "side": fighters[t.id]["side"]}, t)
					continue
				var flank := _flanking(a, t)
				var dmg := harm(a, t, sim.blow_roll(), flank, _in_crush(a, t))
				if charging: dmg *= float(ch["mult"])
				var crit: bool = a is E.Unit and randf() < 0.05 * a.lv("forage") + sim.arms.crit(a)
				plan.append([a, t, dmg, crit, flank, false, charging])
	var st: Dictionary = C["stamina"]
	for p in plan:
		var a = p[0]
		var t = p[1]
		var dmg: float = p[2]
		on_blow(a, t, dmg)
		_cache_blows.append([t.pos, sim.time])
		if p[4] and fighters.has(t.id):
			var tg := _group(int(fighters[t.id]["b"]), int(fighters[t.id]["g"]))
			if not tg.is_empty(): _loss(tg, "flanked", float(C["morale"]["flanked"]))
		var cd0: float = a.cd
		if a is E.Unit:
			sim.blow_on_pred(a, t, dmg, p[3])
			a.cd = sim.arms.cd(a)
		else:
			if t is E.Unit: sim.blow_on_unit(a, t, dmg)
			else: sim.blow_clan_on_clan(a, t, dmg)
			a.cd = float(a.blow_secs)
		var fa: Dictionary = fighters.get(a.id, {})
		if float(fa.get("stamina", 1.0)) < float(st["slow_below"]): a.cd *= float(st["slow_cd"])
		a.cd /= dial("pace") # (pace: blows come quicker)
		if p[5]: a.cd = cd0 # (out of turn: its own next blow keeps its time)
		if not fa.is_empty(): fa["stamina"] = maxf(0.0, float(fa["stamina"]) - float(st["per_blow"]))
		var sg := float(_weapon(a).get("stagger", 0.0))
		if p[6]: sg = maxf(sg, float(C["charge"]["stagger_secs"])) # (a charge's first blow rocks the foe)
		sg /= dial("pace")
		if sg > 0.0: staggers.append([t, sg])
	for s in staggers: # (after every blow time is set: a stagger holds back the next blow, whoever struck first)
		var t = s[0]
		if t.dead or not fighters.has(t.id): continue
		var tf: Dictionary = fighters[t.id]
		if sim.time >= float(tf.get("sg", -1.0)): # (staggers never stack: a guard after each)
			t.cd = maxf(t.cd, float(s[1]))
			tf["sg"] = sim.time + float(s[1]) + float(C["stagger"]["guard"])


## The harm of a blow of `a` on `t` with the roll `roll` (docs/battle.md §3.4): attack x roll x
## armor_mult(D) x press x flank x the free blow, where D = (max(0, body - pierce) + place) x the
## aura, place taking in the cohesion of t's group times its formation's def. With no battle
## factor (no group, a weapon without pierce, no crush, no flank, not running) it is the blow
## every fight already deals.
func harm(a, t, roll: float, flank := false, press := false) -> float:
	var w := _weapon(a)
	var atk: float = sim.unit_atk(a) if a is E.Unit else float(a.atk)
	var parts: Array = sim.unit_def_parts(t) if t is E.Unit else [float(t.def), 0.0, 1.0]
	var place := float(parts[1])
	if fighters.has(t.id):
		var tg := _group(int(fighters[t.id]["b"]), int(fighters[t.id]["g"]))
		if not tg.is_empty(): place += float(tg["cohesion"]) * float(_formation(tg).get("def", 0.0))
	var d := (maxf(0.0, float(parts[0]) - float(w.get("pierce", 0.0))) + place) * float(parts[2])
	var h: float = atk * roll * sim.armor_mult(d) * dial("lethality")
	if press: h *= float(w.get("press", 1.0))
	if flank:
		var tg := _group(int(fighters[t.id]["b"]), int(fighters[t.id]["g"]))
		var coh: float = float(tg["cohesion"]) if not tg.is_empty() else 0.0
		var fr: float = float(_formation(tg).get("flank_resist", 0.0)) if not tg.is_empty() else 0.0
		h *= 1.0 + float(C["line"]["flank"]) * (1.0 - coh * fr)
	if fighters.has(a.id) and fighters[a.id].get("last", false): h *= float(C["last_stand"]["atk"]) # (one making a last stand)
	return h * blow_mult(a, t)

## Whether a blow of `a` comes from behind `t`'s side (docs/battle.md §3.4): the direction it
## comes from, normalised, against where t's group faces, more than 180 - flank_deg off.
func _flanking(a, t) -> bool:
	if not fighters.has(t.id): return false
	var tg := _group(int(fighters[t.id]["b"]), int(fighters[t.id]["g"]))
	if tg.is_empty(): return false
	var dir: Vector2 = (a.pos - t.pos).normalized()
	return dir.dot(tg["n"]) < -cos(deg_to_rad(float(C["line"]["flank_deg"])))

## Whether `a` stands in a crush: at least press_n other fighters (any side but t) within press_r.
func _in_crush(a, t) -> bool:
	var n := 0
	for u in sim.units_near(a.pos, float(C["line"]["press_r"])):
		if u != a and u != t and fighters.has(u.id): n += 1
	for p in sim.predators:
		if p != a and p != t and not p.dead and fighters.has(p.id) and p.pos.distance_to(a.pos) < float(C["line"]["press_r"]): n += 1
	return n >= int(C["line"]["press_n"])

## Where `e` stands in their group's line (null outside a line).
func _slot_pos(e, f: Dictionary, g: Dictionary):
	var i := int(f.get("slot", -1))
	var slots: Array = g.get("slots", [])
	if i < 0 or i >= slots.size(): return null
	return slots[i]

## Walks e toward `at`; true once there.
func _go(e, at: Vector2, dt: float, spd: float, near := 10.0) -> bool:
	if e.pos.distance_to(at) < near:
		e.path = []
		return true
	if e.pos.distance_to(at) < 80.0 and D.same_side(e.pos, at): e.path = [at] # (a few steps: straight there, after a moving foe)
	elif e.path.is_empty() or (e.path[e.path.size() - 1] as Vector2).distance_to(at) > 14.0: sim.set_dest(e, at, false) # (a fighter dashes straight, not by the trails)
	sim.step_move(e, dt, spd)
	return false

# ------------------------------------------------------------ who fights whom
## The coalition `e` fights for: "ours", "band:<id>" for a clan's war band (clans marching in
## one band are one side), "clan:<id>" for a clan's people on their own.
func coalition(e) -> String:
	if e is E.Unit: return "ours"
	if e.clan == "": return "beasts:" + String(e.kind) # (a pack of wolves: one side)
	var bid: int = sim.war.band_of(e.id)
	return "band:%d" % bid if bid >= 0 else "clan:" + String(e.clan)

## Whether two coalitions fight each other. Symmetric by definition: it depends only on the
## pair. Ours against any clan's: yes (only raiders and guards are fighters); clan against
## clan: not while no clan is at war with another (rivals.gd has no such war yet).
func hostile(a: String, b: String) -> bool:
	if a == b: return false
	if a == "ours" or b == "ours": return true
	if a.begins_with("beasts:") or b.begins_with("beasts:"): return true # (a pack goes for anyone)
	for w in wars:
		if (w[0] == a and w[1] == b) or (w[0] == b and w[1] == a): return true
	return false

var wars: Array = [] # [coalition, coalition] pairs at war with each other besides us (clan against clan: the lab's mirror fights; rivals.gd has no such wars yet)

## Whether `e` is fighting now, and so may start or join a battle.
func fighting(e) -> bool:
	var struck := false
	if e is E.Unit:
		if e.dead or e.role == "child" or sim.in_hut(e): return false
		struck = sim.time - e.last_hit_t < float(C["hit_secs"])
		if guard.has(e.id) and sim.time < float(guard[e.id]) and not struck: return false
		if sim.hunt.pinned(e): return false # (held down by a saber-tooth: hunt.gd's)
		if sim.hunt.mustering(e) and not struck: return false # (a band still gathering against a saber-tooth: hunt.gd's, until it charges)
		if struck and sim.hunt.would_flee(e, sim.pred_by_id(e.attacker_id)): return false # (alone and no match for it: runs to the others)
		return e.job.get("type", "") == "attack" or struck or int(e.job.get("muster", -1)) >= 0 # (the War Chief's line, standing ready at its post)
	if e.dead or e.fled or e.fleeing or not e.kind in C["fighters"]["predator_kinds"]: return false
	if sim.hunt.pinning(e): return false # (a saber-tooth holding someone down: hunt.gd's)
	struck = sim.time - e.hit_t < float(C["hit_secs"])
	if guard.has(e.id) and sim.time < float(guard[e.id]) and not struck: return false
	if e.clan == "": return e.prey_id >= 0 or struck # (a beast of a pack: hunting someone, or struck)
	return (e.band_id < 0 and (e.raid or e.guard)) or struck

# ------------------------------------------------------------ the tick
func update(dt: float) -> void:
	if not on:
		queue = []
		return
	_resolve_strikes() # (step 1: the blows of the moves just made, all at once)
	while not _cache_blows.is_empty() and sim.time - float(_cache_blows[0][1]) > float(C["show"]["dust_secs"]): _cache_blows.pop_front()
	if battles.is_empty() and queue.is_empty() and not _any_fighting_predator(): return
	_joins()
	_apply_events()
	var geo := false
	_geo_t -= dt
	if _geo_t <= 0.0:
		_geo_t = float(C["group_secs"])
		geo = true
	for b in battles.duplicate():
		if geo: # (first: who is left standing when it ends is who won)
			b["quiet_t"] = float(b.get("quiet_t", 0.0)) + float(C["group_secs"]) if _over(b) else 0.0
			if float(b["quiet_t"]) >= float(C["over_secs"]):
				_end(b)
				continue
		_membership(b, geo)
		_duel_update(b)
		if wounds_on: _wounded(b)
		_stamina(b, dt)
		for g in b["groups"]: _cohesion(b, g, dt, geo)
		for g in b["groups"]: _morale(b, g, dt)
		for g in b["groups"]: _nerve(b, g)
		for g in b["groups"].duplicate(): _group_state(b, g, dt)
		for sd in b["sides"]: _side(b, sd)
		if geo: # (step 7: commanders whose time has come decide; orders whose delay has run out arrive)
			for sd in b["sides"]: _tactics(b, sd)
			_orders(b)
			_chapter(b)
	if geo:
		_call_reserves()
		_merge_battles()
		for b in battles.duplicate(): _split(b)
	for id in guard.keys(): # (spent guards)
		if sim.time >= float(guard[id]): guard.erase(id)

func _any_fighting_predator() -> bool:
	for p in sim.predators:
		if fighting(p): return true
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
	if wars.is_empty(): return
	var ps: Array = sim.predators.filter(func(p): return fighting(p)) # (clans at war with each other: their people meet too)
	for i in ps.size():
		for j in range(i + 1, ps.size()):
			var p: E.Predator = ps[i]
			var q: E.Predator = ps[j]
			if p.pos.distance_to(q.pos) >= er or not hostile(coalition(p), coalition(q)): continue
			var bp: int = int(fighters[p.id]["b"]) if fighters.has(p.id) else -1
			var bq: int = int(fighters[q.id]["b"]) if fighters.has(q.id) else -1
			if bp < 0 and bq < 0:
				var b := _new_battle(p.pos.lerp(q.pos, 0.5))
				_join(b, p)
				_join(b, q)
				_begins(b)
			elif bp < 0: _join(_battle(bq), p)
			elif bq < 0: _join(_battle(bp), q)

func _new_battle(at: Vector2) -> Dictionary:
	var b := {"id": next_battle, "t0": sim.time, "at": at, "at0": at, "sides": [], "groups": [], "log": [], "fought": []}
	next_battle += 1
	battles.append(b)
	return b

## `e` joins battle `b` on its coalition's side: the nearest formed group of its side with room
## within join_r (of the same tactic), else a new group. `tactic`: "fight", or "reserve" for one
## of a commander's reserve, held at its post until committed (docs/battle.md §3.6).
func _join(b: Dictionary, e, tactic := "fight") -> void:
	var key: String = coalition(e)
	var post = null
	if tactic == "fight" and e is E.Unit and int(e.job.get("muster", -1)) >= 0 and e.job.get("to") is Vector2:
		tactic = "hold" # (the War Chief's line holds its post: the foe must come to it, until the commander sends it on)
		post = e.job["to"]
	var sd := _side_of(b, key)
	if sd.is_empty():
		sd = {"key": key, "clan": "" if e is E.Unit else String(e.clan), "commander": -1, "lost_t": -1.0, "had_office": false,
			"B": 0.0, "F": 0, "n0": 0, "anchor": _side_anchor(e, b), "leaving": false, "think_t": sim.time}
		b["sides"].append(sd)
	if not e.id in b["fought"]: # (everyone who ever fought in it, once: one who comes back is not counted again)
		b["fought"].append(e.id)
		sd["n0"] = int(sd["n0"]) + 1
	var g := {}
	var best := float(C["join_r"])
	for o in b["groups"]: # (the nearest formed group of its side with room)
		if o["side"] != key or o["state"] != "formed" or o["members"].size() >= int(C["group_max"]) or String(o.get("tactic", "fight")) != tactic: continue
		var d: float = (o["centre"] as Vector2).distance_to(e.pos)
		if d < best:
			best = d
			g = o
	if g.is_empty():
		g = {"id": next_group, "side": key, "members": [], "leader": -1, "size": 0, "cohesion": 0.0, "formation": "",
			"morale": float(C["morale"]["start"]), "state": "formed", "objective": "", "rallies": 0,
			"pending": [], "losses": [], "broke_why": "", "centre": e.pos, "c_prev": e.pos, "n": Vector2.RIGHT, "n_prev": Vector2.RIGHT,
			"lead_t": sim.time, "hits": [], "out_t": 0.0, "aura": 0.0, "safe_t": 0.0, "clear_t": 0.0, "mult": 1.0, "target_c": 0.0,
			"slots": [], "slot_ids": [], "reslot": true, "tactic": tactic, "post": post if post != null else e.pos, "order": {}}
		g["formation"] = _formation_for(b, g)
		g["cohesion"] = float(_formation(g).get("cohesion_max", 1.0)) # (it forms up whole)
		g["target_c"] = g["cohesion"]
		if sim.is_day_part("dark") and not _planned_dark(sd): g["morale"] = float(g["morale"]) - float(C["morale"]["unplanned_dark"]) # (fighting in a dark it did not choose)
		next_group += 1
		b["groups"].append(g)
	g["members"].append(e.id)
	g["size"] = maxi(int(g["size"]), g["members"].size())
	fighters[e.id] = {"b": b["id"], "g": g["id"], "side": key, "st": "in", "u": e is E.Unit, "tgt": -1, "place": -1, "slot": -1, "stamina": 1.0, "sg": -1.0, "grit": randf_range(-1.0, 1.0) * float(C["fighter"]["grit"])}
	g["reslot"] = true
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
	var home: Vector2 = e.den if e.den != null else (sim.way_out(e.pos) if e.clan == "" else e.pos) # (a pack runs for the wilds)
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
			b["blow_t"] = sim.time # (the fight is still being fought: _over)
			g["hits"].append([sim.time, ev["from"]])
			var hurt = _ent(int(ev["id"]))
			if hurt != null: # (a band being cut up loses heart before its first man falls)
				_loss(g, "wounds", float(C["morale"]["wounds"]) * float(ev.get("dmg", 0.0)) / maxf(1.0, float(hurt.max_hp)) / maxf(1.0, float(g["size"])))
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
			if g["state"] != "formed" or g["tactic"] == "rear" or g["members"].size() >= int(C["min_group"]) or g["members"].is_empty(): continue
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
			elif e and e is E.Predator and e.clan == "" and (office < 0 or command_score(e) > command_score(_ent(office))): office = id # (a pack: its biggest leads it)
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
	if e.clan == "": return float(c["size"]) * e.max_hp # (a pack follows its biggest)
	return (float(c["leader"]) if e.leader else 0.0) + float(c["atk"]) * e.atk

# ------------------------------------------------------------ command and tactics (docs/battle.md §3.6)
## How good a commander is, 0..1: their command score over command.full.
func _quality(e) -> float: return clampf(command_score(e) / float(C["command"]["full"]), 0.0, 1.0)

## The side's commander weighs the field every think_secs (shorter for a better one) and gives
## each formed group the first tactic rule (battle.json tactics) whose conditions hold and whose
## min_command it meets; the order reaches the group order_delay later (none within voice_r of
## the commander, twice it beyond command_r). A side without a commander gives no orders: its
## groups keep doing what they were doing.
func _tactics(b: Dictionary, sd: Dictionary) -> void:
	if String(sd["key"]).begins_with("beasts:"): return # (a pack follows its leader, but has no tactics)
	var cmd = _ent(int(sd["commander"]))
	if cmd == null or sim.time < float(sd.get("think_t", 0.0)): return
	var cc: Dictionary = C["command"]
	var q := _quality(cmd)
	sd["think_t"] = sim.time + lerpf(float(cc["think_secs"][1]), float(cc["think_secs"][0]), q) / dial("pace")
	var score := command_score(cmd)
	for g in b["groups"]:
		if g["side"] != sd["key"] or g["state"] != "formed" or g["members"].is_empty() or g["tactic"] == "rear": continue
		var tac := _rule_for(b, sd, g, score)
		if tac == "" or tac == "keep" or tac == _tactic_name(g) or String(g["order"].get("tactic", "")) == tac: continue
		var d: float = cmd.pos.distance_to(g["centre"])
		var delay := 0.0
		if d > float(cc["voice_r"]):
			delay = lerpf(float(cc["order_delay"][1]), float(cc["order_delay"][0]), q) * (2.0 if d > float(cc["command_r"]) else 1.0) / dial("pace")
		g["order"] = {"tactic": tac, "at": sim.time + delay}

## What a tactic order amounts to on a group (what _set_tactic would make of it), to tell new orders from old.
func _tactic_name(g: Dictionary) -> String:
	match String(g["tactic"]):
		"hold": return "stand_off" if g.get("stood_off", false) else "hold"
		"reserve": return "reserve"
		"flank": return "flank"
	return "commit" if g.get("committed", false) else "fight"

## The first rule of battle.json tactics that holds for group g (commander's score `score`).
func _rule_for(b: Dictionary, sd: Dictionary, g: Dictionary, score: float) -> String:
	for r in C["tactics"]:
		if score < float(r.get("min_command", 0.0)): continue
		var ok := true
		for k in r.get("if", {}):
			if not _cond(b, sd, g, String(k), r["if"][k]):
				ok = false
				break
		if ok: return String(r["do"])
	return ""

## The named conditions of the tactic rules: what a commander can see of the field.
func _cond(b: Dictionary, sd: Dictionary, g: Dictionary, k: String, v) -> bool:
	match k:
		"resolve_below": return resolve(sd) < float(v)
		"odds_below": return _odds(b, sd["key"]) < float(v)
		"odds_above": return _odds(b, sd["key"]) > float(v)
		"rallied": return (int(g["rallies"]) > 0) == bool(v)
		"reserve": return (g["tactic"] == "reserve") == bool(v)
		"stood_off": return bool(g.get("stood_off", false)) == bool(v)
		"holding": return (g["tactic"] == "hold" and not g.get("stood_off", false)) == bool(v)
		"engaged": return _engaged(g) == bool(v)
		"neighbour_engaged":
			for o in b["groups"]:
				if o != g and o["side"] == g["side"] and o["state"] == "formed" and _engaged(o): return bool(v)
			return not bool(v)
		"enemy_committed": return (_committed_share(b, sd["key"]) >= float(C["command"]["committed_share"])) == bool(v)
	return false

## Whether any of g's fighters has a foe in reach (it is in the fight).
func _engaged(g: Dictionary) -> bool:
	for id in g["members"]:
		var f: Dictionary = fighters[id]
		var t = _ent(int(f.get("tgt", -1)))
		var e = _ent(id)
		if t != null and e != null and f["st"] == "in" and e.pos.distance_to(t.pos) <= reach_of(e) + float(C["line"]["slack"]): return true
	return false

## The share of the foes of side `key` that are in the fight (have a foe in reach).
func _committed_share(b: Dictionary, key: String) -> float:
	var n := 0
	var engaged := 0
	for g in b["groups"]:
		if not hostile(key, g["side"]) or g["state"] == "broken": continue
		for id in g["members"]:
			if fighters[id]["st"] != "in": continue
			n += 1
			var e = _ent(id)
			var t = _ent(int(fighters[id].get("tgt", -1)))
			if e != null and t != null and e.pos.distance_to(t.pos) <= reach_of(e) + float(C["line"]["slack"]): engaged += 1
	return float(engaged) / float(n) if n > 0 else 0.0

## The odds of side `key` in battle b: the strength (health x attack) of its fighters still in
## the fight over that of its foes'.
func _odds(b: Dictionary, key: String) -> float:
	var mine := 0.0
	var theirs := 0.0
	for g in b["groups"]:
		if g["state"] == "broken" or g["tactic"] == "reserve" or g.get("stood_off", false): continue # (only what is in the fight: a reserve or a group held back is not)
		var mine_side: bool = g["side"] == key
		if not mine_side and not hostile(key, g["side"]): continue
		for id in g["members"]:
			if fighters[id]["st"] != "in": continue
			var e = _ent(id)
			if e == null: continue
			var s: float = e.hp * (sim.unit_atk(e) if e is E.Unit else float(e.atk))
			if mine_side: mine += s
			else: theirs += s
	return mine / maxf(1.0, theirs)

## Orders whose time has come reach their groups.
func _orders(b: Dictionary) -> void:
	for g in b["groups"]:
		if g["state"] != "formed" or g["order"].is_empty() or sim.time < float(g["order"]["at"]): continue
		_set_tactic(b, g, String(g["order"]["tactic"]))
		g["order"] = {}

## Gives group g a tactic (a commander's order, or a game master's through order()):
## fight (into the fight), commit (a reserve thrown in), hold (stand at its post), stand_off
## (hold at the anchor: a rallied group that should not go back in), flank (go round to the
## side of the foe group most in the fight, and fall on it from there).
func _set_tactic(b: Dictionary, g: Dictionary, tac: String) -> void:
	g["stood_off"] = false
	g["committed"] = false
	match tac:
		"commit":
			g["tactic"] = "fight"
			g["committed"] = true
			_moment(b, "commits", {"who": _group_name(b, g), "side": g["side"]}, null, g["centre"])
		"hold":
			g["tactic"] = "hold"
			g["post"] = g["centre"]
		"stand_off":
			g["tactic"] = "hold"
			g["stood_off"] = true
			g["post"] = _anchor(g, null)
			_moment(b, "stands_off", {"who": _group_name(b, g), "side": g["side"]}, null, g["centre"])
		"flank":
			var foe := _nearest_foe_group(b, g)
			if foe.is_empty(): return
			var fn: Vector2 = foe["n"]
			var side: Vector2 = fn.orthogonal()
			if ((g["centre"] as Vector2) - (foe["centre"] as Vector2)).dot(side) < 0.0: side = -side
			g["tactic"] = "flank"
			g["flank_at"] = (foe["centre"] as Vector2) + side * (float(foe["members"].size()) * float(C["line"]["file_w"]) * 0.5 + float(C["command"]["flank_d"])) - fn * float(C["command"]["flank_d"]) * 0.5
			_moment(b, "flanks", {"who": _group_name(b, g), "side": g["side"]}, null, g["centre"])
		_:
			g["tactic"] = "fight"
	g["reslot"] = true

## A game master's (or a player's) battle order to a side, or one of its groups (docs/battle.md
## §5.3): fight, commit, hold, stand_off, flank. Whitelisted; it reaches the groups as a
## commander's order would (immediately: it is the commander's own voice). Returns false when
## there is no such battle, side or tactic.
func order(battle_id: int, side: String, tac: String, group_id := -1) -> bool:
	if not tac in ["fight", "commit", "hold", "stand_off", "flank", "leave"]: return false
	var b := _battle(battle_id)
	if b.is_empty() or _side_of(b, side).is_empty(): return false
	if not b.get("duel", {}).is_empty(): # (an order ends a duel: the lines close)
		b["duel"] = {}
		_moment(b, "duel_ends", {})
	if tac == "leave": # (the whole side leaves the field in order, its rear guards behind it)
		if _side_of(b, side)["leaving"]: return false
		_leave(b, _side_of(b, side))
		return true
	var any := false
	for g in b["groups"]:
		if g["side"] != side or g["state"] != "formed" or (group_id >= 0 and int(g["id"]) != group_id): continue
		if tac == "commit" and g["tactic"] != "reserve": continue # (only a reserve is thrown in)
		_set_tactic(b, g, tac)
		any = true
	return any

## The battle of ours nearest `at` (any of ours when `at` is null), {} if none.
func ours_near(at = null) -> Dictionary:
	var best := {}
	var bd := INF
	for b in battles:
		if _side_of(b, "ours").is_empty(): continue
		var d: float = (b["at"] as Vector2).distance_to(at) if at is Vector2 else 0.0
		if d < bd:
			bd = d
			best = b
	return best

## The player's battle order (the crisis bar) or a game master's story action `battle_order`:
## `tac` to our side in the battle of ours nearest `at`. False when there is none or it is refused.
func order_ours(tac: String, at = null) -> bool:
	var b := ours_near(at)
	return not b.is_empty() and order(int(b["id"]), "ours", tac)

## Puts `e` into the battle its side is fighting nearby as one of the commander's reserve: held
## at its post until committed (our War Chief's reserve at the stores, warfare.gd; the lab).
## True when it joined one.
func add_reserve(e) -> bool:
	if fighters.has(e.id) or e.dead: return false
	var key: String = coalition(e)
	for b in battles:
		if _side_of(b, key).is_empty() or (b["at"] as Vector2).distance_to(e.pos) > float(C["command"]["reserve_r"]): continue
		_join(b, e, "reserve")
		_side_of(b, key)["think_t"] = sim.time # (a reserve has come: the commander looks again at once)
		return true
	return false

## Our War Chief's reserve (warfare.gd: held at the stores) joins a battle of ours nearby as a reserve.
func _call_reserves() -> void:
	for wb in sim.war.bands:
		for id in wb.get("reserve", []):
			var u: E.Unit = sim.unit_by_id(int(id))
			if u != null and not u.dead and not fighters.has(u.id) and int(u.job.get("muster", -1)) == int(wb["id"]): add_reserve(u)

## Whether side sd chose to fight in the dark: a war band whose doctrine's hours are dark ones.
func _planned_dark(sd: Dictionary) -> bool:
	var k: String = sd["key"]
	if not k.begins_with("band:"): return false
	var wb: Dictionary = sim.war.band(int(k.substr(5)))
	if wb.is_empty(): return false
	for h in sim.war.doctrine(String(wb["doc"])).get("hours", []):
		if h in C["ground"]["dark_hours"]: return true
	return false

# ------------------------------------------------------------ splitting (docs/battle.md §3)
## A battle whose groups have drifted into two fights, with no foes across them within merge_r,
## for split_secs, splits: each part keeps its groups; the part with more fighters keeps the
## id; both keep t0, each takes its own at0 and the side's counters so far; the log is copied.
func _split(b: Dictionary) -> void:
	var gs: Array = b["groups"].filter(func(g): return not g["members"].is_empty())
	if gs.size() < 3:
		b["split_t"] = 0.0
		return
	var root := {}
	for g in gs: root[g["id"]] = g["id"]
	var r := float(C["merge_r"])
	var contact := {}
	for i in gs.size():
		for j in range(i + 1, gs.size()):
			if not hostile(gs[i]["side"], gs[j]["side"]) or not _groups_touch(gs[i], gs[j], r): continue
			_union(root, gs[i]["id"], gs[j]["id"])
			contact[gs[i]["id"]] = true
			contact[gs[j]["id"]] = true
	for g in gs: # (a group in no contact goes with the nearest group of its side)
		if contact.has(g["id"]): continue
		var best := {}
		var bd := INF
		for o in gs:
			if o == g or o["side"] != g["side"]: continue
			var d: float = (o["centre"] as Vector2).distance_to(g["centre"])
			if d < bd:
				bd = d
				best = o
		if not best.is_empty(): _union(root, g["id"], best["id"])
	var clusters := {}
	for g in gs:
		var k: int = _root(root, g["id"])
		if not clusters.has(k): clusters[k] = []
		clusters[k].append(g)
	var real: Array = clusters.values().filter(func(cl): return _has_fight(cl))
	if real.size() < 2:
		b["split_t"] = 0.0
		return
	b["split_t"] = float(b.get("split_t", 0.0)) + float(C["group_secs"])
	if float(b["split_t"]) < float(C["split_secs"]): return
	b["split_t"] = 0.0
	real.sort_custom(func(x, y): return _members_of(x) > _members_of(y) or (_members_of(x) == _members_of(y) and int(x[0]["id"]) < int(y[0]["id"])))
	for cl in real.slice(1):
		var nb := _new_battle(_centre_of(cl))
		nb["t0"] = b["t0"]
		nb["log"] = b["log"].duplicate(true)
		for g in cl:
			b["groups"].erase(g)
			nb["groups"].append(g)
			if _side_of(nb, g["side"]).is_empty(): nb["sides"].append(_side_of(b, g["side"]).duplicate(true))
			for id in g["members"]:
				fighters[id]["b"] = nb["id"]
				if id in b["fought"] and not id in nb["fought"]: nb["fought"].append(id)
		_moment(nb, "split", {})
	b["at0"] = _centre_of(real[0]) # (each part's pursuit is measured from where that fight stands)

func _groups_touch(a: Dictionary, c: Dictionary, r: float) -> bool:
	for x in a["members"]:
		var ex = _ent(x)
		if ex == null: continue
		for y in c["members"]:
			var ey = _ent(y)
			if ey != null and ex.pos.distance_to(ey.pos) < r: return true
	return false

func _root(root: Dictionary, x: int) -> int:
	while int(root[x]) != x: x = int(root[x])
	return x

func _union(root: Dictionary, a: int, c: int) -> void:
	var ra := _root(root, a)
	var rc := _root(root, c)
	if ra != rc: root[maxi(ra, rc)] = mini(ra, rc)

func _has_fight(cl: Array) -> bool:
	for a in cl:
		for c in cl:
			if hostile(a["side"], c["side"]): return true
	return false

func _members_of(cl: Array) -> int:
	var n := 0
	for g in cl: n += g["members"].size()
	return n

func _centre_of(cl: Array) -> Vector2:
	var c := Vector2.ZERO
	for g in cl: c += g["centre"]
	return c / float(maxi(1, cl.size()))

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
		if not g.get("faced", false) and not foe.is_empty(): # (its first facing is where it already faces, not a turn)
			g["n_prev"] = g["n"]
			g["c_prev"] = c
			g["faced"] = true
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
		var fm := _formation_for(b, g)
		if fm != String(g.get("formation", "")):
			g["formation"] = fm
			g["reslot"] = true
		if bool(_formation(g).get("slots", false)): pr += _line(b, g, foe, walk, gs) # (the line: its front, slots and gaps)
		else:
			g["slots"] = []
			for id in g["members"]: fighters[id]["slot"] = -1
		var tired := 0
		var n_in := 0
		for id in g["members"]:
			if fighters[id]["st"] != "in": continue
			n_in += 1
			if float(fighters[id]["stamina"]) < float(C["stamina"]["slow_below"]): tired += 1
		if n_in > 0: pr += clampf(float(cc["tired"]) * float(tired) / float(n_in), 0.0, 1.0)
		g["target_c"] = clampf(1.0 - pr, 0.0, float(_formation(g).get("cohesion_max", 1.0)) * _ground_mult(c)) # (no line holds among trees)
		g["mult"] = _place_mult(b, g)
	var rate := float(cc["ease"])
	var ld = _ent(int(g["leader"]))
	var sd := _side_of(b, g["side"])
	var cm = _ent(int(sd["commander"]))
	if (ld and ld.pos.distance_to(g["centre"]) < float(cc["led_r"])) or (cm and cm.pos.distance_to(g["centre"]) < float(cc["led_r"])): rate *= float(cc["led_ease"])
	g["cohesion"] = move_toward(float(g["cohesion"]), float(g["target_c"]), rate * dt)

## The formation a group takes (battle.json formation_rules: the first whose era, commander and
## foes (`against`) hold for its side; a test or a game master may set one for a side with force).
func _formation_for(b: Dictionary, g: Dictionary) -> String:
	var key: String = g["side"]
	for k in force:
		if key == k or key.begins_with(k + ":"): return String(force[k])
	var sd := _side_of(b, key)
	var era: int = sim.evo.era if key == "ours" else int(sim.rivals.clans.get(sd.get("clan", ""), {}).get("era", 1))
	for r in C["formation_rules"]:
		if era < int(r.get("era", 0)): continue
		if bool(r.get("commander", false)) and int(sd.get("commander", -1)) < 0: continue
		if r.has("against") and not _all_foes_are(b, key, String(r["against"])): continue
		return String(r["formation"])
	return "swarm"

## Whether every side of `b` hostile to `key` is of the kind `kind` (its key's prefix: beasts, band, clan, ours).
func _all_foes_are(b: Dictionary, key: String, kind: String) -> bool:
	var any := false
	for sd in b["sides"]:
		if not hostile(key, String(sd["key"])): continue
		any = true
		if String(sd["key"]).get_slice(":", 0) != kind: return false
	return any

var force := {} # side key or its kind ("ours", "clan", "band") -> a formation it takes whatever the rules say (tests, the lab, a game master)

func _formation(g: Dictionary) -> Dictionary:
	return C["formations"].get(String(g.get("formation", "swarm")), C["formations"]["swarm"])

## A line (docs/battle.md §3.3): its front advances toward the foe until in contact (gives
## ground while its cohesion is below hold_min), and its fighters take slots, the hardiest and
## the rested in the front rank, spears behind; they are given out again when who is in changes,
## when the front has moved or turned past reslot_d / reslot_deg, or when the front is tired and
## someone fresh stands behind (rotation). Returns the gap pressure: the share of front slots
## with nobody in within file_w.
func _line(b: Dictionary, g: Dictionary, foe: Dictionary, walk: float, gs: float) -> float:
	var lc: Dictionary = C["line"]
	var n: Vector2 = g["n"]
	if not g.has("front"): g["front"] = g["centre"]
	var at: Vector2 = g["front"]
	if float(g["cohesion"]) < float(C["cohesion"]["hold_min"]) and not g["hits"].is_empty():
		at -= n * float(lc["give_ground"]) * gs # (ragged and pressed: it gives ground)
	elif String(g.get("tactic", "fight")) in ["hold", "reserve", "rear"]:
		at = at.move_toward(g["post"], walk * float(lc["advance"]) * gs) # (it holds its post: the foe comes to it)
	elif String(g.get("tactic", "fight")) == "flank" and g.has("flank_at") and at.distance_to(g["flank_at"]) > float(C["command"]["flank_d"]):
		at = at.move_toward(g["flank_at"], walk * float(lc["advance"]) * 1.5 * gs) # (round to the foe's side)
	elif not foe.is_empty():
		var fat: Vector2 = foe.get("front", foe["centre"])
		var want: Vector2 = fat - n * float(lc["contact_d"])
		at = at.move_toward(want, walk * float(lc["advance"]) * gs)
	g["front"] = at
	var ids: Array = g["members"].filter(func(id): return fighters[id]["st"] == "in" and not (bool(fighters[id]["u"]) and not sim.arms.ranged(_ent(id)).is_empty()))
	var st: Dictionary = C["stamina"]
	var resl: bool = g.get("reslot", true) or ids.size() != g.get("slot_ids", []).size()
	if not resl:
		for id in ids:
			if not id in g["slot_ids"]: resl = true
	if not resl and (at.distance_to(g.get("slot_at", at)) > float(lc["reslot_d"]) or absf(n.angle_to(g.get("slot_n", n))) > deg_to_rad(float(lc["reslot_deg"]))): resl = true
	var k := clampi(ceili(float(ids.size()) * float(lc["front_share"])), mini(1, ids.size()), ids.size())
	if not resl: # (rotation: a tired front and a fresh man behind it)
		var front_tired := false
		var fresh_behind := false
		for i in g["slot_ids"].size():
			var s := float(fighters[g["slot_ids"][i]]["stamina"])
			if i < k and s < float(st["slow_below"]): front_tired = true
			if i >= k and s >= float(lc["step_up_stamina"]): fresh_behind = true
		resl = front_tired and fresh_behind
	if resl:
		var score := {}
		for id in ids:
			var e = _ent(id)
			var s: float = e.hp * (sim.unit_atk(e) if e is E.Unit else float(e.atk))
			if float(fighters[id]["stamina"]) < float(lc["step_up_stamina"]): s *= 0.25 # (the tired to the back)
			if reach_of(e) >= float(lc["over_reach"]): s *= 0.5 # (spears strike from the second rank)
			if id == int(_side_of(b, g["side"]).get("commander", -1)): s *= 0.1 # (the commander leads from the second rank)
			score[id] = s
		ids.sort_custom(func(x, y): return float(score[x]) > float(score[y]) or (float(score[x]) == float(score[y]) and x < y))
		g["slot_ids"] = ids
		g["slot_at"] = at
		g["slot_n"] = n
		g["reslot"] = false
		for id in g["members"]: fighters[id]["slot"] = -1
		for i in ids.size(): fighters[ids[i]]["slot"] = i
	var tan := n.orthogonal()
	var total: int = g["slot_ids"].size()
	var front := _rank_spots(at, tan, k) # (the usable frontage: no slot in deep water, so at a ford the line is as wide as the ford)
	k = front.size()
	g["front_k"] = k
	var slots: Array = front + _rank_spots(at - n * float(lc["rank_gap"]), tan, total - k)
	g["slots"] = slots
	var empty := 0
	for i in k:
		var held := false
		for id in g["slot_ids"]:
			var e = _ent(id)
			if e and fighters.has(id) and fighters[id]["st"] == "in" and e.pos.distance_to(slots[i]) < float(lc["file_w"]): held = true
		if not held: empty += 1
	return clampf(float(C["cohesion"]["gap"]) * float(empty) / maxf(1.0, float(k)), 0.0, 1.0)

## Up to `n` places for a rank through `at` along `tan`, file_w apart, out from the middle
## (0, +1, -1, +2...), leaving out any in deep water.
func _rank_spots(at: Vector2, tan: Vector2, n: int) -> Array:
	var out: Array = []
	var w := float(C["line"]["file_w"])
	var j := 0
	while out.size() < n and j < n * 4 + 4:
		var off := float((j + 1) / 2) * (1.0 if j % 2 == 1 else -1.0)
		var p: Vector2 = at + tan * off * w
		if not D.is_water(p): out.append(p)
		j += 1
	return out

## Stamina (docs/battle.md §3.4): spent by blows, back at regen a second while a foe is within
## reach + rest_gap, at rest_regen otherwise.
func _stamina(b: Dictionary, dt: float) -> void:
	var st: Dictionary = C["stamina"]
	var es := _all(b)
	for e in es:
		var f: Dictionary = fighters[e.id]
		var near := false
		var r := reach_of(e) + float(st["rest_gap"])
		for o in es:
			if o != e and hostile(String(f["side"]), String(fighters[o.id]["side"])) and o.pos.distance_to(e.pos) < r:
				near = true
				break
		f["stamina"] = minf(1.0, float(f["stamina"]) + float(st["regen"] if near else st["rest_regen"]) * dial("pace") * dt)

## The ground's hold on a group's cohesion at `c` (docs/battle.md §3.7): among trees (at least
## ground.wood_n within wood_r) no shape holds, its ceiling x wood_cohesion.
func _ground_mult(c: Vector2) -> float:
	var gc: Dictionary = C["ground"]
	var n := 0
	var r2 := float(gc["wood_r"]) * float(gc["wood_r"])
	for nd in sim.nodes_of("wood"):
		if nd.amount >= 1 and nd.pos.distance_squared_to(c) < r2:
			n += 1
			if n >= int(gc["wood_n"]): return float(gc["wood_cohesion"])
	return 1.0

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
		_pay(g, cause, amount * k) # (the shocks: no dial bends them)
		return
	k /= dial("grit") # (grit: a stubborn people shrug off the grinding losses)
	var pend: Array = g["pending"]
	if not pend.is_empty() and pend[pend.size() - 1][0] == cause: pend[pend.size() - 1][1] = float(pend[pend.size() - 1][1]) + amount * k
	else: pend.append([cause, amount * k])

func _pay(g: Dictionary, cause: String, amount: float) -> void:
	var was := float(g["morale"])
	g["morale"] = maxf(0.0, was - amount)
	g["losses"].append([sim.time, cause, was - float(g["morale"])])

## Step 5c: each fighter's nerve: step back when it fails or they are badly hurt, come back
## when both are a margin above.
func _nerve(b: Dictionary, g: Dictionary) -> void:
	var fc: Dictionary = C["fighter"]
	var wb := float(C["morale"]["waver_below"]) / dial("grit")
	var fb := float(fc["fall_back_below"])
	var gap := float(fc["back_gap"])
	for id in g["members"]:
		var f: Dictionary = fighters[id]
		var e = _ent(id)
		if e == null: continue
		if f["st"] == "down": continue # (lying wounded: their nerve is no matter now)
		if f["st"] != "routed" or f.get("last", false): _last_stand(b, g, id, e, f)
		if g["state"] == "broken" or f["st"] == "routed" or f.get("last", false): continue # (one making a last stand neither steps back nor runs)
		var hp: float = e.hp / maxf(1.0, e.max_hp)
		var nerve := float(g["morale"]) - float(C["morale"]["hurt_nerve"]) * (1.0 - hp) + float(f.get("grit", 0.0)) # (each their own: some hold longer than others)
		if e is E.Unit:
			for t in fc["temper"]:
				if e.has_trait(t): nerve += float(fc["temper"][t])
		if f["st"] == "in" and (nerve < wb or hp < fb):
			f["st"] = "back" # (a few steps behind where the group faces, fixed as they step back)
			var from: Vector2 = e.pos
			if g.has("front") and bool(_formation(g).get("slots", false)): from = (g["front"] as Vector2) - (g["n"] as Vector2) * float(C["line"]["rank_gap"]) # (in a line: behind its second rank)
			f["back_at"] = from - (g["n"] as Vector2) * float(fc["back_dist"]) + (g["n"] as Vector2).orthogonal() * float((id % 5) - 2) * 10.0
			f["tgt"] = -1
			f["place"] = -1
			g["reslot"] = true
		elif f["st"] == "back" and nerve >= wb + gap and hp >= fb + gap and float(f["stamina"]) >= float(C["line"]["step_up_stamina"]):
			f["st"] = "in"
			g["reslot"] = true

## Step 6: a group breaks, runs, rallies, leaves the field, or is gone.
func _group_state(b: Dictionary, g: Dictionary, dt: float) -> void:
	var m: Dictionary = C["morale"]
	var rc: Dictionary = C["rally"]
	match String(g["state"]):
		"formed", "withdrawing":
			var pressed: bool = not g["hits"].is_empty()
			if float(g["morale"]) < _break_at() or (g["state"] == "withdrawing" and float(g["cohesion"]) < float(C["cohesion"]["hold_min"]) and pressed):
				_break(b, g)
			elif g["tactic"] == "rear" and sim.time >= float(g.get("rear_until", 0.0)) and g["state"] == "formed": # (the rear guard has held its time: it follows the rest)
				g["state"] = "withdrawing"
				g["objective"] = "leave"
				g["clear_t"] = 0.0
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
				g["morale"] = minf(1.0, float(g["morale"]) + float(rc["regen"]) * k * dial("grit") * dt)
				var at := _rally_at(int(g["rallies"]))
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
	for o in b["sides"]: o["think_t"] = minf(float(o.get("think_t", 0.0)), sim.time) # (a break is news: every commander looks again at once)
	g["broke_why"] = _why(g)
	g["state"] = "broken"
	g["pending"] = []
	g["safe_t"] = 0.0
	for id in g["members"]:
		var rf: Dictionary = fighters[id]
		if rf.get("last", false) or rf["st"] == "down": continue # (one making a last stand stays; the downed lie where they are)
		rf["st"] = "routed"
		rf["tgt"] = -1
		rf["place"] = -1
		rf["slot"] = -1
	g["slots"] = []
	g["slot_ids"] = []
	g["reslot"] = true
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
	_leave(b, sd)

## Side sd leaves the field in order (docs/battle.md §3.5): every formed group withdraws home; a
## group of withdraw.rear_min or more leaves its hardiest rear_share (at least 2) behind as a rear
## guard, a group of its own that holds where it stands for rear_secs, then follows.
func _leave(b: Dictionary, sd: Dictionary) -> void:
	sd["leaving"] = true
	var wc: Dictionary = C["withdraw"]
	for g in b["groups"].duplicate():
		if g["side"] != sd["key"] or g["state"] != "formed": continue
		if rear_guard and g["members"].size() >= int(wc["rear_min"]):
			var ids: Array = g["members"].filter(func(id): return fighters[id]["st"] == "in")
			var score := {}
			for id in ids:
				var e = _ent(id)
				score[id] = e.hp * (sim.unit_atk(e) if e is E.Unit else float(e.atk))
			ids.sort_custom(func(x, y): return float(score[x]) > float(score[y]) or (float(score[x]) == float(score[y]) and x < y))
			var n := mini(ids.size() - 1, maxi(2, roundi(float(g["members"].size()) * float(wc["rear_share"]))))
			if n >= 2:
				var rg: Dictionary = g.duplicate(true) # (the same values: a piece of the group is at its morale and cohesion)
				rg["id"] = next_group
				next_group += 1
				rg["members"] = []
				rg["tactic"] = "rear"
				rg["post"] = g["centre"]
				rg["rear_until"] = sim.time + float(wc["rear_secs"])
				rg["parent"] = g["id"]
				rg["order"] = {}
				rg["reslot"] = true
				for id in ids.slice(0, n):
					g["members"].erase(id)
					rg["members"].append(id)
					fighters[id]["g"] = rg["id"]
				rg["size"] = rg["members"].size()
				b["groups"].append(rg)
				_lead(b, rg)
				_lead(b, g)
				_moment(b, "rear_guard", {"who": _side_name(sd), "n": n, "side": sd["key"]}, null, g["centre"])
		g["state"] = "withdrawing"
		g["objective"] = "leave"
		g["clear_t"] = 0.0
	_moment(b, "leaves", {"who": _side_name(sd)}, null, _side_centre(b, sd))

var rear_guard := true # (false: no rear guard when a side leaves: the lab's control)

# ------------------------------------------------------------ the dials (docs/battle.md §5.2)
var dials := {"lethality": 1.0, "grit": 1.0, "pace": 1.0} # each a factor in [dials.min, dials.max]; raising one always means more of its name

## A dial's factor (1 = the config as written).
func dial(name: String) -> float: return float(dials.get(name, 1.0))

## Sets the dials (a game master, a scenario, the New Game setting): only lethality, grit and
## pace, each clamped to battle.json dials.min..max; others ignored. Returns the dials as set.
func set_dials(d: Dictionary) -> Dictionary:
	var lo := float(C["dials"]["min"])
	var hi := float(C["dials"]["max"])
	for k in ["lethality", "grit", "pace"]:
		var v = d.get(k)
		if (v is float or v is int) and is_finite(float(v)): dials[k] = clampf(float(v), lo, hi)
	return dials.duplicate()

## Sets the dials to a preset of battle.json dials.presets (skirmish, heroic, brutal, normal).
func preset(id: String) -> bool:
	var p: Dictionary = C["dials"]["presets"].get(id, {})
	if p.is_empty(): return false
	dials = {"lethality": 1.0, "grit": 1.0, "pace": 1.0}
	set_dials(p)
	wounds_on = bool(p.get("wounds", C["wounds"]["on"])) # (a preset may bring the wounded in)
	return true

## The break threshold, the rally thresholds and the wavering point under the grit dial (x 1/grit).
func _break_at() -> float: return float(C["morale"]["break_at"]) / dial("grit")
func _rally_at(rallies: int) -> float: return (float(C["rally"]["rally_at"]) + float(C["rally"]["rally_step"]) * rallies) / dial("grit")

# ------------------------------------------------------------ chapters (docs/battle.md §4)
## What stretch of the fight a battle is in, recorded as it changes (b.chapters [[t, name]]):
## approach (nobody in reach of a foe), skirmish (only missiles), clash (in the press), breaking
## (a group broke in the last chapter_secs), pursuit (one side runs and is chased), regrouping (a
## rally in the last chapter_secs, or a group held back).
func _chapter(b: Dictionary) -> void:
	var cs := float(C["chapter_secs"])
	var recent := {}
	for m in b["log"]:
		if sim.time - float(m["t"]) <= cs: recent[m["kind"]] = true
	var melee := false
	var shooting := false
	var chasing := false
	for g in b["groups"]:
		for id in g["members"]:
			var f: Dictionary = fighters[id]
			var e = _ent(id)
			var t = _ent(int(f.get("tgt", -1)))
			if e == null or t == null or f["st"] != "in": continue
			if fighters.has(t.id) and fighters[t.id]["st"] == "routed": chasing = true
			elif e is E.Unit and not sim.arms.ranged(e).is_empty(): shooting = true
			elif e.pos.distance_to(t.pos) <= reach_of(e) + float(C["line"]["slack"]): melee = true
	var name := "approach"
	if recent.has("breaks"): name = "breaking"
	elif chasing: name = "pursuit"
	elif recent.has("rallies") or recent.has("stands_off"): name = "regrouping"
	elif melee: name = "clash"
	elif shooting: name = "skirmish"
	var ch: Array = b.get("chapters", [])
	if name == "approach" and not ch.is_empty(): return # (the approach only opens a fight: a lull later is the chapter it falls in)
	if ch.is_empty() or ch[ch.size() - 1][1] != name:
		ch.append([sim.time, name])
		b["chapters"] = ch

var _cache_blows: Array = [] # [where, sim time] of the blows struck lately, for the dust drawn at the clash (world_view)

# ------------------------------------------------------------ the wounded (docs/battle.md §3.8, wounds)
var wounds_on := false # (battle.json wounds.on at start; a preset or a game master may switch it: set_wounds)

## Switches the wounded on or off (a preset, a game master).
func set_wounds(on_: bool) -> void: wounds_on = on_

## Called where harm is dealt (sim.hurt_unit, damage_pred, blow_clan_on_clan), after the
## health is taken: with wounds on, one of a battle brought below wounds.down_below of their
## health goes down instead of dying (true: the caller stops there). One already down who is
## struck again may be finished (wounds.finish_chance a blow); else stays down.
func went_down(e) -> bool:
	if not wounds_on or not fighters.has(e.id) or e.dead: return false
	var f: Dictionary = fighters[e.id]
	if f.get("dying", false): return false
	var wc: Dictionary = C["wounds"]
	if f["st"] == "down":
		if e.hp <= 0.0 and randf() < float(wc["finish_chance"]): return false # (finished where they lie)
		e.hp = maxf(e.hp, 1.0)
		return true
	if e.hp > e.max_hp * float(wc["down_below"]): return false
	e.hp = maxf(e.hp, 1.0)
	f["st"] = "down"
	f["tgt"] = -1
	f["place"] = -1
	f["slot"] = -1
	f["bleed_until"] = sim.time + float(wc["bleed_secs"])
	var g := _group(int(f["b"]), int(f["g"]))
	if not g.is_empty(): g["reslot"] = true
	sim.popup(e.pos + Vector2(0, -30), tr(C["texts"]["popup_down"]), Color("#ffb080"))
	return true

## The wounded, every tick of a battle: one who has lain bleeding wounds.bleed_secs dies; each
## of the downed not yet carried is taken up by the nearest of their side within wounds.rescue_r
## who is not in the press (kin and friends first, for our people), who carries them to the
## side's anchor at wounds.drag_speed: there they are out of the battle, alive.
func _wounded(b: Dictionary) -> void:
	var wc: Dictionary = C["wounds"]
	for g in b["groups"]:
		for id in g["members"].duplicate():
			var f: Dictionary = fighters.get(id, {})
			if f.is_empty() or f["st"] != "down": continue
			var e = _ent(id)
			if e == null or e.dead: continue
			if sim.time >= float(f["bleed_until"]) and int(f.get("carrier", -1)) < 0:
				f["dying"] = true # (bled out)
				if e is E.Unit:
					sim.cause_hint = tr(C["texts"]["bled_out"])
					sim.kill_unit(e, null)
					sim.cause_hint = ""
				else:
					e.hp = 0.0
					sim.damage_pred(e, 1.0, null, false)
				continue
			if int(f.get("carrier", -1)) < 0: _find_carrier(b, g, e, f)

func _find_carrier(b: Dictionary, g: Dictionary, e, f: Dictionary) -> void:
	var wc: Dictionary = C["wounds"]
	var best = null
	var bs := INF
	for og in b["groups"]:
		if og["side"] != g["side"]: continue
		for id in og["members"]:
			var cf: Dictionary = fighters[id]
			if cf["st"] == "down" or cf["st"] == "routed" or int(cf.get("carry", -1)) >= 0: continue
			var c = _ent(id)
			if c == null or c.dead or _foe_within(c, int(b["id"]), reach_of(c) + 20.0) != null: continue # (not out of the press)
			var d: float = c.pos.distance_to(e.pos)
			if d > float(wc["rescue_r"]): continue
			if c is E.Unit and e is E.Unit and (c.parent_id == e.id or e.parent_id == c.id or float(c.bonds.get(e.id, 0.0)) > 0.0): d -= float(wc["kin_bonus"]) # (kin and friends go first)
			if d < bs:
				bs = d
				best = c
	if best == null: return
	fighters[best.id]["carry"] = e.id
	f["carrier"] = best.id

## A carrier's moves: to the downed, then with them to the anchor; there the downed is out of the
## battle, alive (a moment: the rescue). True while it carries (it fights no one meanwhile).
func _carry(c, f: Dictionary, g: Dictionary, dt: float, spd: float) -> bool:
	var e = _ent(int(f.get("carry", -1)))
	if e == null or e.dead or not fighters.has(e.id) or fighters[e.id]["st"] != "down":
		f["carry"] = -1
		return false
	var wc: Dictionary = C["wounds"]
	if c.pos.distance_to(e.pos) > 14.0 and not fighters[e.id].get("lifted", false):
		_go(c, e.pos, dt, spd)
		return true
	fighters[e.id]["lifted"] = true
	var to := _anchor(g, c)
	var there := _go(c, to, dt, spd * float(wc["drag_speed"]))
	e.pos = c.pos + Vector2(8, 4)
	e.path = []
	if c is E.Unit: c.act = C["texts"]["act_carry"]
	if there or c.pos.distance_to(to) < float(C["rally"]["rally_r"]):
		f["carry"] = -1
		var b := _battle(int(f["b"]))
		_moment(b, "rescue", {"name": _name(c), "who2": _name(e), "side": g["side"]}, c)
		_out(e.id, true)
	return true

# ------------------------------------------------------------ for the screen (read only: world_view, hud)
## The blows struck lately: [[where, sim time]...] (the dust at the clash).
func recent_blows() -> Array: return _cache_blows

## Side `key` of battle b ({} if none).
func side_of(b: Dictionary, key: String) -> Dictionary: return _side_of(b, key)

## The person or clan warrior of id `id` in a battle (null if none).
func ent(id: int): return _ent(id)

## How many of group g are in the fight.
func count_in(g: Dictionary) -> int: return _count_in(g)

## A side's name as told (our people, the clan's).
func side_name(sd: Dictionary) -> String: return _side_name(sd)

# ------------------------------------------------------------ duels and last stands (docs/battle.md §3.8)
## Whether a and t are the two fighting a duel in battle b.
func _duellists(b: Dictionary, a, t) -> bool:
	if a == null or t == null: return false
	var d: Dictionary = b.get("duel", {})
	if d.is_empty(): return false
	return (a.id == int(d["a"]) and t.id == int(d["b"])) or (a.id == int(d["b"]) and t.id == int(d["a"]))

## At a battle's start (from duel.when), a side's best may step out and call a challenge
## (duel.chance, more with a belligerent champion); the other side's best answers it
## (duel.answer) and the lines stand and watch, or the side that would not answer loses heart.
func _challenge(b: Dictionary) -> void:
	var dc: Dictionary = C["duel"]
	if not sim.story.holds(dc["when"]) or b["sides"].size() != 2: return
	var sa: Dictionary = b["sides"][0]
	var sb: Dictionary = b["sides"][1]
	if String(sa["key"]).begins_with("beasts:") or String(sb["key"]).begins_with("beasts:"): return # (no champions with beasts)
	if not hostile(sa["key"], sb["key"]): return
	var ca = _champion(b, sa["key"])
	var cb = _champion(b, sb["key"])
	if ca == null or cb == null: return
	var p := float(dc["chance"])
	for c in [ca, cb]:
		if c is E.Unit and c.has_trait("belligerent"): p += float(dc["belligerent"])
	if randf() >= p: return
	var first = ca if randf() < 0.5 else cb
	var other = cb if first == ca else ca
	var s_first: String = fighters[first.id]["side"]
	var s_other: String = fighters[other.id]["side"]
	_moment(b, "challenge", {"name": _name(first), "who": _side_name(_side_of(b, s_first)), "side": s_first}, first)
	if randf() >= float(dc["answer"]):
		for g in b["groups"]:
			if g["side"] == s_other: _loss(g, "duel", float(dc["refused"]))
		_moment(b, "refused", {"who": _side_name(_side_of(b, s_other)), "side": s_other}, other)
		return
	b["duel"] = {"a": first.id, "b": other.id, "side_a": s_first, "side_b": s_other, "t0": sim.time}

## A side's champion: its fighter in the fight with the most health x attack (ties by id).
func _champion(b: Dictionary, key: String):
	var best = null
	var bs := -1.0
	for g in b["groups"]:
		if g["side"] != key: continue
		for id in g["members"]:
			if fighters[id]["st"] != "in": continue
			var e = _ent(id)
			if e == null: continue
			var s: float = e.hp * (sim.unit_atk(e) if e is E.Unit else float(e.atk))
			if s > bs or (s == bs and e.id < best.id):
				bs = s
				best = e
	return best

## A duel ends when one of the two falls or steps back (the other's side takes heart, the
## loser's loses it: a shock), after duel.max_secs, or when anyone else comes into it (a third
## side in the battle, a duellist struck by another, an order given).
func _duel_update(b: Dictionary) -> void:
	var d: Dictionary = b.get("duel", {})
	if d.is_empty(): return
	var a = _ent(int(d["a"]))
	var c = _ent(int(d["b"]))
	var a_out: bool = a == null or a.dead or not fighters.has(a.id) or fighters[a.id]["st"] != "in"
	var c_out: bool = c == null or c.dead or not fighters.has(c.id) or fighters[c.id]["st"] != "in"
	var dc: Dictionary = C["duel"]
	if a_out or c_out:
		b["duel"] = {}
		if a_out and c_out: return
		var win_side: String = d["side_b"] if a_out else d["side_a"]
		var lose_side: String = d["side_a"] if a_out else d["side_b"]
		for g in b["groups"]:
			if g["side"] == win_side and g["state"] != "broken": g["morale"] = minf(1.0, float(g["morale"]) + float(dc["win"]))
			elif g["side"] == lose_side: _loss(g, "duel", float(dc["win"]))
		var w = c if a_out else a
		_moment(b, "duel_won", {"name": _name(w), "who": _side_name(_side_of(b, win_side)), "side": win_side}, w)
		return
	if sim.time - float(d["t0"]) > float(dc["max_secs"]) or b["sides"].size() > 2:
		b["duel"] = {}
		_moment(b, "duel_ends", {})

## A last stand (docs/battle.md §3.8): one with no friend still standing within last_stand.alone_r
## and at least last_stand.foes foes there fights at x last_stand.atk and neither steps back nor
## runs, until no foe is near; then, if their group has broken, they run after it.
func _last_stand(b: Dictionary, g: Dictionary, id: int, e, f: Dictionary) -> void:
	var lc: Dictionary = C["last_stand"]
	var duel: Dictionary = b.get("duel", {})
	if not duel.is_empty() and (id == int(duel["a"]) or id == int(duel["b"])): return # (a duellist is alone by choice, not cut off)
	if String(g["side"]).begins_with("beasts:"): return # (a last stand is a person's)
	var r := float(lc["alone_r"])
	var friends := 0
	var foes := 0
	for og in b["groups"]:
		for oid in og["members"]:
			if oid == id: continue
			var o = _ent(oid)
			if o == null or o.pos.distance_to(e.pos) > r or fighters[oid]["st"] == "routed": continue
			if og["side"] == g["side"]: friends += 1
			elif hostile(og["side"], g["side"]): foes += 1
	if not f.get("last", false):
		if friends == 0 and foes >= int(lc["foes"]) and f["st"] != "routed":
			f["last"] = true
			f["st"] = "in"
			_moment(b, "last_stand", {"name": _name(e), "side": g["side"]}, e)
	elif foes == 0:
		f["last"] = false
		if g["state"] == "broken": f["st"] = "routed"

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

## A battle is over when no two fighters of hostile sides in it are within leave_r, or, once
## nobody in it has landed a blow for stall_secs, within engage_r: two sides standing off
## beyond the reach of a fight have stopped fighting (a pack that rallied out of reach, the
## fighters left facing it with nobody to strike).
func _over(b: Dictionary) -> bool:
	var stalled: bool = sim.time - float(b.get("blow_t", b["t0"])) >= float(C["stall_secs"])
	var r := float(C["engage_r"] if stalled else C["leave_r"])
	var es: Array = _all(b).filter(func(e): return not fighters[e.id]["st"] in ["routed", "down"]) # (those running do not keep a fight going: a band that rallies comes back to a new one)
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
	if wounds_on and win != "": # (the downed left on the field of the side that lost it are at the victors' mercy; the others are collected)
		for g in b["groups"]:
			if g["side"] == win: continue
			for id in g["members"].duplicate():
				var f: Dictionary = fighters.get(id, {})
				if f.is_empty() or f["st"] != "down" or randf() >= float(C["wounds"]["finish_chance"]): continue
				var e = _ent(id)
				if e == null or e.dead: continue
				f["dying"] = true
				if e is E.Unit: sim.kill_unit(e, null)
				else:
					e.hp = 0.0
					sim.damage_pred(e, 1.0, null, false)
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
	if not _side_of(b, "ours").is_empty(): # (the aftermath, told in the chronicle: the HUD shows it too)
		rep["told"] = aftermath(rep)
		sim.add_log(rep["told"], "combat")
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
		sides.append({"side": sd["key"], "clan": sd["clan"], "fallen": sd["F"], "fought": sd["n0"], "breaks": sd["B"], "resolve": snappedf(resolve(sd), 0.01)})
	var whys: Array = []
	var turned := {}
	for m in b["log"]:
		if m["kind"] == "breaks": whys.append(m.get("why", ""))
		if turned.is_empty() and m["kind"] in C["show"]["turning"]: turned = m # (the first moment of the kinds that turn a fight)
	var fallen: Array = []
	for id in b["fought"]:
		var u: E.Unit = sim.unit_by_id(int(id))
		if u != null and u.dead and float(u.fell_t) >= float(b["t0"]): fallen.append(tr(u.name))
	var at: Vector2 = b["at0"]
	return {"id": b["id"], "secs": snappedf(sim.time - float(b["t0"]), 0.1), "at": [roundi(at.x), roundi(at.y)], "sides": sides,
		"moments": b["log"].map(func(m): return m["kind"]), "broke_why": whys, "chapters": b.get("chapters", []).map(func(c): return c[1]),
		"turned": turned, "our_fallen": fallen}

## The aftermath, told (the HUD's report and the chronicle): how long, the chapters, each side's
## fallen, what turned it, and who of ours fell.
func aftermath(rep: Dictionary) -> String:
	var tx: Dictionary = C["texts"]
	var parts: Array = []
	for sd in rep["sides"]:
		var nm: String = tr(tx["our_men"]) if sd["side"] == "ours" else sim.story.text(tx["their_men"], {"clan_name": tr(String(sim.rivals.clans.get(String(sd.get("clan", "")), {}).get("name", "?")))})
		parts.append(sim.story.text(tx["fallen_of"], {"who": nm, "n": int(sd["fallen"]), "of": int(sd["fought"])}))
	var chapters: Array = []
	for c in rep.get("chapters", []):
		var w: String = tr(String(tx.get("ch_" + String(c), c)))
		if chapters.is_empty() or chapters[chapters.size() - 1] != w: chapters.append(w)
	var line: String = sim.story.text(tx["aftermath"], {"secs": roundi(float(rep["secs"])), "chapters": " → ".join(chapters), "fallen": "; ".join(parts)})
	var t: Dictionary = rep.get("turned", {})
	if not t.is_empty() and tx.has(t["kind"]): line += " " + sim.story.text(tx["turned"], {"what": sim.story.text(tx[t["kind"]], t)})
	if not rep.get("our_fallen", []).is_empty(): line += " " + sim.story.text(tx["we_lost"], {"names": ", ".join(rep["our_fallen"])})
	return line


# ------------------------------------------------------------ moments
func _begins(b: Dictionary) -> void:
	b["sides"].sort_custom(func(x, y): return x["key"] == "ours" and y["key"] != "ours") # (ours first when we are in it)
	var names: Array = b["sides"].map(func(sd): return _side_name(sd))
	var at: Vector2 = b["at"]
	_moment(b, "begins", {"ours": names[0], "them": names[1] if names.size() > 1 else ""}, null, at)
	sim.battle_started.emit({"id": b["id"], "at": [roundi(at.x), roundi(at.y)]})
	_challenge(b)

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
	if String(sd["key"]).begins_with("beasts:"): return tr(String(C["texts"].get("pack_" + String(sd["key"]).substr(7), C["texts"]["pack"])))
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
			var d: float = o.pos.distance_to(e.pos)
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
