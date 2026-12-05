## How a raid is fought, on both sides (sim.war, config/warfare.json).
##
## A clan's war band follows the doctrine of its age (doctrine_for()): in the first age it
## rushes the camp as one; later it is an operation with phases. It marches to a staging
## point out of sight and draws up there (muster) while its scout looks at us from afar; the
## scout comes back with what it saw, and the band weighs its chance against the hands that
## would meet it (odds(): threat.gd power against force) and turns back if we are ready; it
## waits for its hour (dawn, when the camp sleeps); it strikes - in the third age a share
## falls on an outlying building first, to draw our fighters out, while the main body goes
## for the stores - and it leaves together, beaten or with its spoils. A scout we kill leaves
## the band blind (it strikes at once, without its plan); a muster we stumble on strikes early.
##
## Our side (`defence`): a band seen while it gathers (in our sight or spotted by a lookout
## tower) is announced with where it is, the children hide (reactions.json `raid_coming`),
## and the War Chief draws up the hands it is worth between it and the target - inside the
## wall when there is one - with a reserve at the stores once the tribe is of the second age;
## they hold until the band comes at them, then fall on it. A scout seen near the village is
## chased. Spoils are taken back from a raider who falls with them (rivals.on_rival_killed).
##
## Bands are plain dictionaries in `bands` (saved), their warriors E.Predator with `band_id`.
## form() is called by rivals.launch_raid; drive() by sim.update_predator; update() each tick.
## summary() is the game master's view.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const Config = preload("res://scripts/config.gd")

var C: Dictionary = Config.load_cfg("warfare")
var sim
var bands: Array = [] # the war bands on an operation: see form()
var next_band := 1
var _t := 0.0 # the defence's next look (twice a second)

func _init(s) -> void:
	sim = s

# ------------------------------------------------------------ doctrine
## The doctrine a clan's war band follows: the highest of `doctrines` whose era is at most the
## clan's era (or ours less learn_lag: a clan at war with us learns war from us).
func doctrine_for(c: Dictionary) -> Dictionary:
	var era := maxi(int(c.get("era", 1)), int(sim.evo.era) - int(C["learn_lag"]))
	var best: Dictionary = C["doctrines"][0]
	for d in C["doctrines"]:
		if int(d["era"]) <= era and int(d["era"]) >= int(best["era"]): best = d
	return best

func doctrine(id: String) -> Dictionary:
	for d in C["doctrines"]:
		if d["id"] == id: return d
	return C["doctrines"][0]

# ------------------------------------------------------------ forming a band
## Clan c's warriors `ws` set out against `target` (aim: a building of ours, or null). A
## doctrine with a muster takes them over as one band; otherwise they rush as before.
## Returns whether they march as a band (rivals.launch_raid then holds its alert: the tribe
## learns of a band when it sees it).
func form(c: Dictionary, ws: Array, target: Vector2, aim) -> bool:
	var doc := doctrine_for(c)
	if ws.is_empty() or not doc.get("muster", false): return false
	var stage := stage_point(c["pos"], target)
	var b := {"id": next_band, "clan": c["id"], "doc": doc["id"], "phase": "muster", "t": sim.time,
		"members": [], "n0": ws.size(), "at_t": -1.0, "target": target, "aim_id": aim.id if aim else -1, "stage": stage,
		"scout_id": -1, "scout": "", "watch": stage, "watch_t": 0.0, "seen_scout": false,
		"warned": false, "guards": [], "reserve": [], "held_t": -1.0, "feint_ids": [], "chased": false}
	next_band += 1
	for w in ws:
		b["members"].append(w.id)
		w.band_id = b["id"]
		w.goal = null
		w.path = []
	if doc.get("scout", false) and ws.size() >= 2:
		var s: E.Predator = ws[0]
		s.scout = true
		b["scout_id"] = s.id
		b["scout"] = "out"
		b["watch"] = _watch_point(target, stage, float(doc["scout_dist"]))
	bands.append(b)
	return true

## Where a band draws up: `stage_dist` short of the target on the way from `from`, on land on
## the target's side of the water (never further than most of the way there).
func stage_point(from: Vector2, target: Vector2) -> Vector2:
	var d := minf(float(C["stage_dist"]), from.distance_to(target) * 0.8)
	var dir := (from - target).normalized()
	if dir == Vector2.ZERO: dir = Vector2.RIGHT
	for k in [0, 1, -1, 2, -2, 3, -3, 4, -4]:
		for f in [1.0, 0.75, 0.5]:
			var q := _on_map(target + dir.rotated(float(k) * 0.35) * d * f)
			if not D.is_water(q) and D.same_side(q, target): return q
	return sim.dry_spot(_on_map(target + dir * d * 0.4))

## Where the scout looks from: `dist` from the target, off to one side of the band's way in.
func _watch_point(target: Vector2, stage: Vector2, dist: float) -> Vector2:
	var dir := (stage - target).normalized()
	for k in [0.6, -0.6, 1.0, -1.0, 0.3, -0.3, 0.0]:
		var q := _on_map(target + dir.rotated(k) * dist)
		if not D.is_water(q) and D.same_side(q, target): return q
	return stage

func _on_map(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, 40, D.W - 40), clampf(p.y, 50, D.H - 50))

func band(id: int) -> Dictionary:
	for b in bands:
		if int(b["id"]) == id: return b
	return {}

## The band's warriors still in the field (not dead, not home).
## The war band `id` (an entity id) marches with, -1 for none (battle.gd: clans in one band are one side).
func band_of(id: int) -> int:
	for b in bands:
		if id in b["members"]: return int(b["id"])
	return -1

func alive(b: Dictionary) -> Array:
	var out: Array = []
	for id in b["members"]:
		var p: E.Predator = sim.pred_by_id(id)
		if p and not p.dead and not p.fled: out.append(p)
	return out

# ------------------------------------------------------------ the band's moves
## A band's warrior this tick, before the predators' own rules: true while the band moves it
## (marching to the muster, drawn up, scouting, waiting), false once it is let loose to fight.
func drive(p: E.Predator, dt: float) -> bool:
	var b := band(p.band_id)
	if b.is_empty() or b["phase"] in ["fight", "over"]:
		p.band_id = -1
		p.scout = false
		return false
	if b["phase"] == "feint" and p.id in b["feint_ids"]: return false
	if p.scout and b["scout"] in ["out", "watch", "back"]: return _drive_scout(p, b, dt)
	if _found(p, float(C["found_r"])):
		_strike(b, "found")
		return false
	_walk(p, _slot(b, p), dt, 0.8)
	return true

## The scout: out to its watch point, a look, and back to the band; anyone of ours closing in
## sends it back early (what it saw by then it brings).
func _drive_scout(p: E.Predator, b: Dictionary, dt: float) -> bool:
	var doc := doctrine(b["doc"])
	if b["scout"] != "back" and _found(p, float(doc["shy_r"])): b["scout"] = "back"
	match b["scout"]:
		"out":
			if _walk(p, b["watch"], dt, 0.9):
				b["scout"] = "watch"
				b["watch_t"] = sim.time
				sim.popup(p.pos + Vector2(0, -30), tr(C["texts"]["scout_popup"]), Color("#ffd0d0"))
		"watch":
			if sim.time - float(b["watch_t"]) >= float(doc["scout_secs"]): b["scout"] = "back"
		"back":
			if _walk(p, _slot(b, p), dt, 1.05):
				b["scout"] = "done"
				p.scout = false
				if b["warned"] or b["seen_scout"]: sim.add_log(_text("scout_back", b), "danger")
	return true

## Walks p toward `at` (routing once per new place); true once there.
func _walk(p: E.Predator, at: Vector2, dt: float, k: float) -> bool:
	if p.pos.distance_to(at) < 10.0:
		p.path = []
		return true
	if p.goal == null or not (p.goal is Vector2) or (p.goal as Vector2).distance_to(at) > 1.0 or p.path.is_empty():
		p.goal = at
		sim.set_dest(p, at)
	sim.step_move(p, dt, p.spd * k)
	return false

## A warrior's place in the band drawn up: round the staging point, by its place in the list.
func _slot(b: Dictionary, p: E.Predator) -> Vector2:
	var i: int = b["members"].find(p.id)
	if i <= 0: return b["stage"]
	var ring := 1 + (i - 1) / 6
	return b["stage"] + Vector2.from_angle(float(i) * 1.047 + float(ring) * 0.5) * float(C["slot_r"]) * float(ring)

## Whether one of ours is within r of p (and on its side of the water): the band is found.
func _found(p: E.Predator, r: float) -> bool:
	for u in sim.units_near(p.pos, r):
		if not u.dead and not sim.in_hut(u) and u.pos.distance_to(p.pos) < r and D.same_side(u.pos, p.pos): return true
	return false

# ------------------------------------------------------------ the operation
func update(dt: float) -> void:
	if bands.is_empty(): return
	_t -= dt
	var look := _t <= 0.0
	if look: _t = 0.5
	for b in bands.duplicate():
		var ps := alive(b)
		if ps.is_empty() or b["phase"] == "over" and ps.all(func(p): return p.fleeing):
			_close(b)
			continue
		if look: _defend(b, ps) # (first: what the scout comes back to is what we have done)
		_phase(b, ps)

func _phase(b: Dictionary, ps: Array) -> void:
	var doc := doctrine(b["doc"])
	if b["scout"] in ["out", "watch", "back"]:
		var s: E.Predator = sim.pred_by_id(int(b["scout_id"]))
		if s == null or s.dead or s.fleeing or s.fled: # (killed or chased off: the band is blind)
			b["scout"] = "lost"
			if s: s.scout = false
	match b["phase"]:
		"muster":
			var drawn := ps.all(func(p): return p.scout or p.pos.distance_to(_slot(b, p)) < 40.0)
			if float(b["at_t"]) < 0.0 and ps.any(func(p): return not p.scout and p.pos.distance_to(_slot(b, p)) < 40.0): b["at_t"] = sim.time # (the first in: the waiting starts)
			var since: float = sim.time - float(b["at_t"]) if float(b["at_t"]) >= 0.0 else -1.0
			var waited: bool = since > float(doc.get("muster_max", 60)) or sim.time - float(b["t"]) > float(C["march_max"])
			if b["scout"] == "lost":
				_strike(b, "blind")
			elif (drawn or waited) and (b["scout"] in ["", "done"] or since > float(doc.get("scout_max", 70)) or sim.time - float(b["t"]) > float(C["march_max"])):
				if b["scout"] == "done" and odds(b, ps) < float(doc.get("turn_back_below", 0.0)):
					_withdraw(b, ps, "turned_back")
					return
				if b["scout"] == "done": _aim(b, doc)
				b["phase"] = "wait"
				b["t"] = sim.time
				var hours: Array = doc.get("hours", [])
				if b["warned"] and not hours.is_empty() and not _hour(hours):
					sim.add_log(_text("waiting", b, {"hour": tr(hours[0])}), "danger")
		"wait":
			if b["scout"] == "lost": _strike(b, "blind")
			elif _hour(doc.get("hours", [])) or sim.time - float(b["t"]) > float(doc.get("hour_max", 60)): _strike(b, "")
		"feint":
			if sim.time - float(b["t"]) >= float(doc.get("feint_lead", 10)): _release_main(b, ps)
		"fight":
			var fallen := int(b["n0"]) - ps.size()
			if float(fallen) >= float(b["n0"]) * float(doc.get("break_at", 1.0)) and not ps.any(func(p): return sim.battle.has(p)): # (in a battle, the battle decides when it breaks: battle.gd)
				_withdraw(b, ps, "broke")
			elif float(ps.filter(func(p): return p.loot).size()) >= float(ps.size()) * float(doc.get("loot_home", 1.0)):
				_withdraw(b, ps, "spoils")

func _hour(hours: Array) -> bool:
	if hours.is_empty(): return true
	for h in hours:
		if sim.RULES["day"].has(h) and sim.is_day_part(h): return true
	return false

## The band's chance against the hands we would send against it now (rivals.raid_plan's
## reckoning: its power against `catch` of their force - a raid is hit and run - or against
## all of it once our line is drawn up against the band: no surprise left).
func odds(b: Dictionary, ps: Array = []) -> float:
	if ps.is_empty(): ps = alive(b)
	ps = ps.filter(func(p): return not p.fleeing)
	if ps.is_empty(): return 0.0
	var sc: Dictionary = sim.rivals.C["society"]
	var at: Vector2 = b["target"]
	var pool: Array = sim.living().filter(func(u): return sim.threat.able(u) and u.pos.distance_to(at) < float(sc["defence_r"]))
	var pw: float = sim.threat.power(ps)
	var force: float = sim.threat.force(sim.threat.squad(ps, pool), ps) if not pool.is_empty() else 0.0
	var k: float = 1.0 if not b["guards"].is_empty() else float(sc["catch"])
	return pw / maxf(1e-6, pw + force * k)

## What the scout saw: with `aim`, the band goes for our stores (the nearest building of those types).
func _aim(b: Dictionary, doc: Dictionary) -> void:
	var s = _nearest_built(doc.get("aim", []), b["stage"], INF)
	if s:
		b["target"] = s.pos
		b["aim_id"] = s.id

func _nearest_built(types: Array, from: Vector2, max_d: float, away_from = null, sep := 0.0):
	var best = null
	for t in types:
		for s in sim.built_of(t):
			if not sim.ours(s) or s.pos.distance_to(from) > max_d: continue
			if away_from is Vector2 and s.pos.distance_to(away_from) < sep: continue
			if not D.same_side(s.pos, from): continue
			if best == null or s.pos.distance_to(from) < best.pos.distance_to(from): best = s
	return best

## The band strikes: why "" (its hour), "found" (we stumbled on it), "blind" (its scout lost).
## With a feint and an outlying building of ours, a share goes there first.
func _strike(b: Dictionary, why: String) -> void:
	if not b["phase"] in ["muster", "wait"]: return
	var doc := doctrine(b["doc"])
	var ps := alive(b).filter(func(p): return not p.fleeing)
	if why == "found": sim.alert(_text("found", b), b["stage"], "danger")
	elif why == "blind" and (b["warned"] or b["seen_scout"]): sim.add_log(_text("scout_lost", b), "danger")
	if why == "" and doc.get("feint", false) and ps.size() >= 3:
		var f = _nearest_built(doc.get("feint_types", []), b["stage"], float(C["stage_dist"]) * 1.6, b["target"], float(doc.get("feint_min_sep", 250)))
		if f:
			var n := maxi(1, ceili(float(ps.size()) * float(doc.get("feint_share", 0.3))))
			ps.sort_custom(func(a, c): return a.pos.distance_to(f.pos) < c.pos.distance_to(f.pos) if a.pos.distance_to(f.pos) != c.pos.distance_to(f.pos) else a.id < c.id)
			for i in n:
				_loose(ps[i], f.pos, f.id)
				b["feint_ids"].append(ps[i].id)
			b["phase"] = "feint"
			b["t"] = sim.time
			sim.alert(_text("feint", b, {"what": tr(D.STRUCTURES[f.type]["name"])}), f.pos, "danger")
			return
	_release_main(b, ps)

func _release_main(b: Dictionary, ps: Array) -> void:
	for p in ps:
		if p.id in b["feint_ids"] or p.fleeing: continue
		_loose(p, b["target"], int(b["aim_id"]))
	b["phase"] = "fight"
	b["t"] = sim.time
	sim.alert(_text("strike", b), b["target"], "danger")

## A warrior let loose on `at`: the predators' own rules take it from here (rivals: steal).
func _loose(p: E.Predator, at: Vector2, aim_id: int) -> void:
	p.band_id = -1
	p.scout = false
	p.goal = at + Vector2(randf_range(-40, 40), randf_range(-30, 30))
	p.path = []
	p.aim_id = aim_id
	p.raid = true
	p.raid_t = float(sim.rivals.C["raids"]["give_up_s"])

## The whole band goes home: turned back, beaten, or with its spoils.
func _withdraw(b: Dictionary, ps: Array, why: String) -> void:
	for p in ps:
		p.fleeing = true
		p.scout = false
	b["phase"] = "over"
	var c: Dictionary = sim.rivals.clans[b["clan"]]
	if c.get("met", false) or b["warned"]: sim.add_log(_text(why, b), "combat" if why != "turned_back" else "info")
	if why == "turned_back": c["soc"]["raid"] = {"turned_back": true, "day": sim.day()}

func _close(b: Dictionary) -> void:
	_release_guards(b)
	for id in b["members"]:
		var p: E.Predator = sim.pred_by_id(id)
		if p and p.band_id == int(b["id"]):
			p.band_id = -1
			p.scout = false
	bands.erase(b)

# ------------------------------------------------------------ our side
func _defend(b: Dictionary, ps: Array) -> void:
	var df: Dictionary = C["defence"]
	if b["phase"] in ["muster", "wait"]:
		_watch(b, ps)
		if not b["guards"].is_empty() and float(b["held_t"]) >= 0.0 and sim.time - float(b["held_t"]) > float(df["hold_max"]):
			_release_guards(b) # (vigilance fades: back to work; the War Chief meets them when they come)
	elif b["phase"] in ["feint", "fight"]:
		_engage(b, ps)
	elif b["phase"] == "over":
		_release_guards(b)

## Whether we see the band: its scout (chased when near), its main body (announced, mustered
## against). Out of sight, its tracks may give it away: each of ours out within tracks.r of a
## warrior of it notices them with tracks.per_s a second.
func _watch(b: Dictionary, ps: Array) -> void:
	var tk: Dictionary = C["defence"]["tracks"]
	for p in ps:
		var seen: bool = p.spotted or sim.is_visible(p.pos)
		if not seen and not p.scout and not b["warned"]:
			var n := 0
			for u in sim.units_near(p.pos, float(tk["r"])):
				if not u.dead and not sim.in_hut(u) and u.role in ["", "child"] and D.same_side(u.pos, p.pos): n += 1
			seen = n > 0 and randf() < 1.0 - pow(1.0 - float(tk["per_s"]) * 0.5, n) # (a look every half second)
		if not seen: continue
		if p.scout:
			if not b["seen_scout"]:
				b["seen_scout"] = true
				sim.alert(_text("scout_seen", b, {"dir": _dir(p.pos)}), p.pos, "danger")
			if not b["chased"]: _chase(b, p)
		elif not b["warned"]:
			b["warned"] = true
			sim.alert(_text("gather", b, {"n": ps.filter(func(q): return not q.scout).size(), "dir": _dir(b["stage"])}), b["stage"], "danger")
			sim.react.trigger("raid_coming", {"at": b["target"], "danger": b["stage"]})
			_muster(b, ps)
			return

func _chief() -> E.Unit:
	var u: E.Unit = sim.unit_by_id(int(sim.vice.get("warchief", -1)))
	return u if u and not u.dead else null

## A scout seen near home: the best `chase` hands go after it.
func _chase(b: Dictionary, p: E.Predator) -> void:
	var df: Dictionary = C["defence"]
	var chief := _chief()
	if (bool(df["needs_warchief"]) and chief == null) or p.pos.distance_to(D.VILLAGE) > float(df["chase_r"]): return
	b["chased"] = true
	var pool: Array = sim.living().filter(func(u): return sim.threat.able(u, float(df["min_hp"])) and u.pos.distance_to(p.pos) < float(df["reach"]) and D.same_side(u.pos, p.pos))
	var sent := _pick([p], pool, int(df["chase"]))
	for u in sent:
		sim.set_aside(u)
		sim.assign_attack(u, p, u.job_key)
	if not sent.is_empty() and chief:
		sim.add_log(sim.story.text(C["texts"]["chase_log"], {"chief": tr(chief.name), "n": sent.size(), "clan_name": tr(sim.rivals.clans[b["clan"]]["name"])}), "vice", [chief])

## The War Chief draws up the hands the band is worth between it and the target (sleepers
## woken), and, once the tribe is of the age for it, a reserve at the stores.
func _muster(b: Dictionary, ps: Array) -> void:
	var df: Dictionary = C["defence"]
	var chief := _chief()
	if bool(df["needs_warchief"]) and chief == null: return
	var at: Vector2 = b["target"]
	var busy: Array = sim.threat.C["able"]["busy"]
	var pool: Array = sim.living().filter(func(u): return u.role == "" and u.sick <= 0.0 and u.hp >= u.max_hp * float(df["min_hp"]) \
		and not u.job.get("flee", false) and not u.job.get("type", "") in busy and u.pos.distance_to(at) < float(df["reach"]) and D.same_side(u.pos, at))
	var main := ps.filter(func(p): return not p.scout)
	var sent := _pick(main if not main.is_empty() else ps, pool, int(df["fighters"]))
	if sent.is_empty(): return
	var front := _post(at, b["stage"], float(df["front"]))
	var gr: Dictionary = df["ground"]
	var said := ""
	var held: Variant = [] # (the passage held: its own line in the chronicle, ground.passages)
	var foes: Array = main if not main.is_empty() else ps
	if sim.threat.force(sent, foes) < sim.threat.power(foes) * float(gr["refuse_below"]): # (not in the open against a band worth that much more: they hold at home)
		front = at
		said = "refuse_log"
	else:
		var ford = _passage_post(b, sent, at)
		if ford != null:
			front = ford["pos"]
			held = gr["passages"][ford["kind"]].get("log", [])
	var stores = _nearest_built(["granary", "warehouse"], at, 400.0)
	var keep := 0
	if sent.size() >= 3 and sim.story.holds(df["reserve"]["when"]): keep = maxi(1, roundi(float(sent.size()) * float(df["reserve"]["share"])))
	for i in sent.size():
		var u: E.Unit = sent[i]
		var reserve := i >= sent.size() - keep
		var post: Vector2 = (stores.pos if stores else at) if reserve else front
		sim.set_aside(u)
		sim.wake(u)
		sim.set_job(u, {"type": "move", "to": post + Vector2.from_angle(float(i) * 2.4) * (14.0 + 6.0 * float(i % 3)), "hold": true, "react": true,
			"muster": b["id"], "act": C["texts"]["reserve_act" if reserve else "hold_act"]}, u.job_key)
		b["reserve" if reserve else "guards"].append(u.id)
	b["held_t"] = sim.time
	var v := {"chief": tr(chief.name) if chief else "", "n": sent.size() - keep, "clan_name": tr(sim.rivals.clans[b["clan"]]["name"]), "dir": _dir(b["stage"])}
	var line: String = sim.story.text(C["texts"]["muster_log"], v)
	if keep > 0: line += " " + sim.story.text(C["texts"]["reserve_log"], {"n": keep})
	if said != "": line += " " + sim.story.text(C["texts"][said], v)
	if not (held is Array and held.is_empty()): line += " " + sim.story.text(held, v)
	sim.add_log(line, "vice", [chief] if chief else [])

## Where to hold ford `fi` from the side of `side_of` (crossing_mouth()).
func ford_mouth(fi: int, side_of: Vector2) -> Vector2:
	return crossing_mouth(D.FORDS[fi], side_of)

## Where to hold a crossing (of D.FORDS or D.BRIDGES) from the side of `side_of`.
func crossing_mouth(f: Dictionary, side_of: Vector2) -> Vector2:
	return passage_mouth(_crossing_passage(f, side_of))

## A crossing as a passage seen from the side of `side_of`: its land end on that side.
func _crossing_passage(f: Dictionary, side_of: Vector2) -> Dictionary:
	var n: Vector2 = f["n"]
	var end: Vector2 = f["b"]
	if not D.same_side(end, side_of):
		n = -n
		end = f["a"]
	return {"kind": str(f["kind"]), "end": end, "n": n}

## The spot to hold a passage from (docs/battle.md §3.7): its `end` on our side moved `mouth` of
## its kind (ground.passages) along `n`, the way toward our side (negative: back into it). Every
## kind is held by the same rule; a kind the config doesn't list is not held.
func passage_mouth(ps: Dictionary) -> Vector2:
	var k: Dictionary = C["defence"]["ground"]["passages"].get(ps["kind"], {})
	return ps["end"] + (ps["n"] as Vector2) * float(k.get("mouth", 0.0))

## The passages on a war band's way from `from` to `at`, in the order it meets them: the
## crossings its route takes (D.FORDS, D.BRIDGES: their kind), then where it comes through our
## wall round the target: the piece in its way it must break or the breach it walks through
## (walls.state_of: its kind). Each is {kind, end: where it opens on our side, n: unit, toward
## our side}.
func passages(from: Vector2, at: Vector2, clan: String) -> Array:
	var out: Array = []
	var xs: Array = D.FORDS + D.BRIDGES
	var seen := {}
	var last := from
	for wp in D.route(from, at): # (the route's waypoints are the crossings' ends)
		for f in xs:
			if (wp as Vector2).distance_to(f["a"]) > 1.0 and (wp as Vector2).distance_to(f["b"]) > 1.0: continue
			if not seen.has(f["p"]):
				seen[f["p"]] = true
				out.append(_crossing_passage(f, at))
			break
		if wp != at: last = wp
	var W = sim.walls
	if not W.active(): return out
	var r: Dictionary = W.route_cls(last, at, "clan:" + clan)
	var s = r.get("blocked", null)
	if s == null: # (a way in: through a gap, if it crosses one)
		var q := last
		for wp in r["path"]:
			for piece in W.pieces():
				if not piece.built and sim.ours(piece) and Geometry2D.segment_intersects_segment(q, wp, piece.a, piece.b) != null:
					s = piece
					break
			if s != null: break
			q = wp
	if s == null: return out
	var mid: Vector2 = (s.a + s.b) * 0.5
	var nn: Vector2 = (s.b - s.a).normalized().orthogonal()
	if nn.dot(at - mid) < 0.0: nn = -nn
	out.append({"kind": W.state_of(s), "end": mid, "n": nn})
	return out

## The first passage on the band's way to `at` (passages()) within ground.ford_reach of it whose
## mouth our line can reach ground.margin seconds before the band, of a kind the config lists
## (ground.passages): {pos, kind}; null if none.
func _passage_post(b: Dictionary, sent: Array, at: Vector2):
	var gr: Dictionary = C["defence"]["ground"]
	var stage: Vector2 = b["stage"]
	var c := Vector2.ZERO
	for u in sent: c += u.pos
	c /= float(maxi(1, sent.size()))
	var spd := 60.0
	for p in alive(b): spd = minf(spd, p.spd)
	var kinds: Dictionary = gr["passages"]
	for ps in passages(stage, at, str(b.get("clan", ""))):
		if not kinds.has(ps["kind"]): continue
		var end := passage_mouth(ps)
		if end.distance_to(at) > float(gr["ford_reach"]): continue
		var t_ours := D.route_len(c, end) / float(gr["walk"])
		var t_band := D.route_len(stage, ps["end"]) / maxf(1.0, spd)
		if t_ours < t_band - float(gr["margin"]): return {"pos": end, "kind": ps["kind"]}
	return null

## The line's place: `dist` out from the target toward the band, drawn back inside the wall
## when the target is walled.
func _post(at: Vector2, toward: Vector2, dist: float) -> Vector2:
	var dir := (toward - at).normalized()
	for f in [1.0, 0.75, 0.5, 0.3, 0.0]:
		var q: Vector2 = at + dir * dist * f
		if D.is_water(q): continue
		if not sim.inside_wall(at) or sim.inside_wall(q): return q
	return at

## The band is loose: those holding fall on the nearest raider that comes within engage_r of
## them; the line and the reserve keep at it while the band is in the field.
func _engage(b: Dictionary, ps: Array) -> void:
	var df: Dictionary = C["defence"]
	var foes := ps.filter(func(p): return not p.fleeing and not p.dead)
	if foes.is_empty(): return
	for id in b["guards"] + b["reserve"]:
		var u: E.Unit = sim.unit_by_id(id)
		if u == null or u.dead or u.job.get("type", "") == "attack" or sim.battle.has(u): continue # (in a battle: the battle and its commander move them, a reserve until committed)
		var holding: bool = int(u.job.get("muster", -1)) == int(b["id"])
		if not holding and not sim.threat.able(u, float(df["min_hp"])): continue
		var near: E.Predator = null
		var nd := float(df["engage_r"] if holding else df["retarget_r"])
		for p in foes:
			var d: float = p.pos.distance_to(u.pos)
			if d < nd and D.same_side(p.pos, u.pos):
				nd = d
				near = p
		if near == null: continue
		if not holding: sim.set_aside(u)
		sim.assign_attack(u, near, u.job_key)

func _release_guards(b: Dictionary) -> void:
	for id in b["guards"] + b["reserve"]:
		var u: E.Unit = sim.unit_by_id(id)
		if u and not u.dead and int(u.job.get("muster", -1)) == int(b["id"]): sim.end_errand(u)
	b["guards"] = []
	b["reserve"] = []
	b["held_t"] = -1.0

## The best of `pool` against the group, strongest first, until their force is what the group
## needs (threat.gd), at most `cap` (threat.squad's reckoning, sleepers included).
func _pick(ps: Array, pool: Array, cap: int) -> Array:
	var sc := {}
	for u in pool: sc[u.id] = sim.threat.score(u, ps)
	var cands := pool.duplicate()
	cands.sort_custom(func(a, c):
		var sa: float = sc[a.id]
		var sb: float = sc[c.id]
		return sa > sb if sa != sb else a.id < c.id)
	var want: float = sim.threat.need(ps)
	var out: Array = []
	for u in cands:
		if out.size() >= cap: break
		if not out.is_empty() and sim.threat.force(out, ps) >= want: break
		if sim.threat.fighter_power(u, ps) <= 0.0: continue
		out.append(u)
	return out

# ------------------------------------------------------------ texts
## Which way p lies from the village, as the screen shows it ("north-east"...).
func _dir(p: Vector2) -> String:
	var d := p - D.VILLAGE
	var s := Vector2((d.x - d.y) * 0.75, (d.x + d.y) * 0.375) # (iso: the screen's own directions)
	var i := posmod(roundi(s.angle() / (PI / 4.0)), 8)
	return tr(C["texts"]["dirs"][i])

func _text(key: String, b: Dictionary, extra: Dictionary = {}) -> String:
	var c: Dictionary = sim.rivals.clans[b["clan"]]
	var v := {"clan_name": tr(c["name"])}
	v.merge(extra, true)
	return sim.story.text(C["texts"][key], v)

# ------------------------------------------------------------ for a game master
## The war bands in the field: clan, doctrine, phase, how many, where they gather and what
## they go for, whether we have seen them, and how many of ours hold against them.
func summary() -> Dictionary:
	var out: Array = []
	for b in bands:
		var ps := alive(b)
		var st: Vector2 = b["stage"]
		var tg: Vector2 = b["target"]
		out.append({"id": b["id"], "clan": b["clan"], "doctrine": b["doc"], "phase": b["phase"], "warriors": ps.size(), "set_out": b["n0"],
			"stage": [roundi(st.x), roundi(st.y)], "target": [roundi(tg.x), roundi(tg.y)], "scout": b["scout"], "seen": b["warned"],
			"guards": b["guards"].size(), "reserve": b["reserve"].size(), "odds": snappedf(odds(b, ps), 0.01)})
	return {"bands": out}
