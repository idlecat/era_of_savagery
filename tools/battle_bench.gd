extends RefCounted
## The battle lab's bench (docs/battle.md §7.2): sets up one fight between our people and a
## clan's warriors on open land, plays it with every rule of the game until the battle ends,
## and returns what happened. tools/battle_lab.gd runs many; the tests (test_battle_*) a few.
##
## fight(opts) — opts (all optional):
##   seed: the fight's seed (default 1); dt: the tick (0.05); secs: the most it may last (240)
##   ours, theirs: how many a side (6, 6); matched: both sides' fighters alike (true: our
##     people get the warriors' health, defence and an attack equal to theirs, combat level 0)
##   chief: our War Chief fights with us (false); their_leader: the band has its leader (true)
##   split: our people stand as two groups split_gap apart (false; split_gap 200)
##   focus: the warriors all go for our first group (false)
##   near_fire: the fight is by our fire (false: out in the open, no fire within reach)
## Returns {winner: "ours" | "theirs" | "none", secs, ours_dead, theirs_dead, ours_n, theirs_n,
##   breaks, rallies, broke_why: [..], moments: [..], groups_ours, held_while_broke, ended,
##   errors: [invariant breaches], events: [the battle's moments, for determinism checks]}

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const Sim = preload("res://scripts/sim.gd")

static func fight(opts: Dictionary = {}) -> Dictionary:
	seed(int(opts.get("seed", 1)))
	var sim = Sim.new()
	sim.hz.level = "off"
	sim.folk.festivals = false
	sim.crisis.on = false
	sim.director.on = false
	sim.life.on = false
	sim.ranks.gates = false
	sim.challenges.on = false
	sim.careers.on = false
	sim.opening = false
	sim.new_game()
	sim.scripted_ambush = false
	sim.battle.on = bool(opts.get("battle", true))
	sim.time = D.DAY_LEN * 0.22 # (a morning: a long day ahead)
	if opts.has("era"): sim.evo.era = int(opts["era"])
	sim.battle.rear_guard = not bool(opts.get("no_rear", false))
	if opts.has("dials"): sim.battle.set_dials(opts["dials"])
	if opts.has("wounds"): sim.battle.set_wounds(bool(opts["wounds"]))
	var res := _play(sim, opts)
	sim.dispose()
	return res

static func _play(sim, opts: Dictionary) -> Dictionary:
	var n_ours := int(opts.get("ours", 6))
	var n_theirs := int(opts.get("theirs", 6))
	var dt := float(opts.get("dt", 0.05))
	var secs := float(opts.get("secs", 240.0))
	var matched: bool = opts.get("matched", true)
	var spot := _field(sim, bool(opts.get("near_fire", false)))
	var toward := _toward(spot)
	if bool(opts.get("at_ford", false)) and not D.FORDS.is_empty(): # (our side holds the end of a ford; they come across it)
		spot = sim.war.ford_mouth(0, D.VILLAGE)
		toward = ((D.FORDS[0]["p"] as Vector2) - spot).normalized()
	var cid: String = sim.rivals.clans.keys()[1 if opts.get("swap", false) else 0]
	var c: Dictionary = sim.rivals.clans[cid]
	c["met"] = true
	sim.predators.clear()
	var mirror: bool = opts.get("mirror", false) # (both sides clan warriors alike, through the same code: the battle rules alone)
	var key_ours := "ours"
	var gap := float(opts.get("split_gap", 200.0))
	var ours: Array = []
	var a_sum := 0.0 # (matched: the warriors' attack, blow time and defence the mean of ours)
	var d_sum := 0.0
	var cd_sum := 0.0
	for u in sim.living(): u.pos = D.VILLAGE
	if mirror:
		var ca: Dictionary = sim.rivals.clans[sim.rivals.clans.keys()[0 if opts.get("swap", false) else 1]]
		ca["met"] = true
		key_ours = "clan:" + String(ca["id"])
		sim.battle.wars = [[key_ours, "clan:" + cid]]
		for i in n_ours:
			var a: E.Predator = sim.rivals._spawn(ca, "warrior")
			a.raid = true
			a.raid_t = 9999.0
			a.goal = spot + toward * 150.0
			a.den = spot - toward * 400.0
			a.max_hp = 46.0
			a.hp = 46.0
			a.def = 2.5
			a.atk = 6.0
			a.weapon = String(opts.get("our_weapon", "club"))
			a.blow_secs = 1.0
			ours.append(a)
			a_sum += a.atk
			d_sum += a.def
			cd_sum += a.blow_secs
		if bool(opts.get("chief", false)): ours[randi() % ours.size()].leader = true
	else:
		# our people: the grown-ups of the tribe (and newcomers when there are too few)
		var pool: Array = sim.living().filter(func(u): return u.role == "")
		while pool.size() < n_ours:
			var nu: E.Unit = sim.make_unit({"name": sim.new_name(), "traits": [], "hp": 46, "atk": 5, "def": 2, "spd": 1.0, "skills": {}}, D.VILLAGE)
			sim.units.append(nu)
			pool.append(nu)
		ours = pool.slice(0, n_ours)
		if bool(opts.get("chief", false)): sim.appoint(ours[randi() % ours.size()], "warchief")
		for u in ours:
			u.path = []
			u.sleeping = false
			u.hunger = 90.0
			if matched:
				u.max_hp = 46.0
				u.hp = 46.0
				u.def = 2.5
				u.skills["combat"]["lv"] = 0
			a_sum += sim.unit_atk(u)
			d_sum += sim.unit_def(u)
			cd_sum += sim.arms.cd(u)
	for i in ours.size():
		var at := spot + toward.orthogonal() * (float(i % 4) - 1.5) * 24.0 - toward * float(i / 4) * 22.0
		if bool(opts.get("split", false)): at += toward.orthogonal() * (gap * 0.5 if i % 2 == 0 else -gap * 0.5)
		if bool(opts.get("pincer", false)) and i % 2 == 1: at = spot + toward * 220.0 + toward.orthogonal() * 170.0 + toward * float(i / 4) * 22.0 # (half come at their side)
		ours[i].pos = at + Vector2(randf_range(-8, 8), randf_range(-8, 8)) # (no two fights start quite alike)
	var warriors: Array = []
	for i in n_theirs:
		var w: E.Predator = sim.rivals._spawn(c, "warrior")
		var off := 300.0 if mirror else 220.0 # (mirror: both start beyond engage_r and walk to meet halfway, so neither receives the other standing)
		w.pos = spot + toward * off + toward.orthogonal() * (float(i % 4) - 1.5) * 24.0 + toward * float(i / 4) * 22.0 + Vector2(randf_range(-8, 8), randf_range(-8, 8))
		w.raid = true
		w.raid_t = 9999.0
		w.goal = spot + toward * (off * 0.5) if mirror else spot
		w.den = c["pos"]
		if matched:
			w.max_hp = 46.0
			w.hp = 46.0
			w.def = d_sum / maxf(1.0, float(ours.size()))
			w.atk = a_sum / maxf(1.0, float(ours.size()))
			w.weapon = String(opts.get("their_weapon", "club")) # (matched: the same weapon as ours)
			w.blow_secs = cd_sum / maxf(1.0, float(ours.size()))
		warriors.append(w)
	if bool(opts.get("wolves", false)): # (a wolf pack instead of a band: the game's own wolves)
		for w in warriors:
			sim.hz.make_wolf(w)
			w.clan = ""
			w.den = null
			w.raid_t = 9999.0
	if bool(opts.get("tiger", false)): # (saber-tooths instead of a band: the game's own, as Predator.new() makes them)
		var fresh := E.Predator.new()
		for w in warriors:
			w.kind = "tiger"
			w.name = fresh.name
			w.hp = fresh.max_hp
			w.max_hp = fresh.max_hp
			w.atk = fresh.atk
			w.def = fresh.def
			w.spd = fresh.spd
			w.clan = ""
			w.den = null
			w.raid_t = 9999.0
	if bool(opts.get("their_leader", true)) and not warriors.is_empty() and not bool(opts.get("wolves", false)) and not bool(opts.get("tiger", false)): warriors[randi() % warriors.size()].leader = true
	if bool(opts.get("focus", false)):
		for w in warriors: w.goal = ours[0].pos
	if mirror and bool(opts.get("a_last", false)): # (an experiment: side A acts after side B each tick)
		for a in ours:
			sim.predators.erase(a)
			sim.predators.append(a)
	for u in ours:
		if mirror: continue
		if bool(opts.get("hold", false)): # (a War Chief's line: standing at its post, as warfare.gd draws it up)
			sim.set_job(u, {"type": "move", "to": u.pos, "hold": true, "react": true, "muster": 0, "act": "Holding the line"})
			continue
		var near: E.Predator = warriors[0]
		for w in warriors:
			if w.pos.distance_to(u.pos) < near.pos.distance_to(u.pos): near = w
		sim.assign_attack(u, near)
	var fm: Dictionary = opts.get("formation", {})
	sim.battle.force = {}
	if fm.has("ours"): sim.battle.force[key_ours] = fm["ours"]
	if fm.has("clan"): sim.battle.force["clan:" + cid] = fm["clan"]
	var their_stamina := float(opts.get("their_stamina", 1.0))
	var tired_set := {}
	var reserves: Array = [] # (reserve: n more of ours held back reserve_gap behind; with reserve_now they go in from the start)
	for i in int(opts.get("reserve", 0)):
		var ru: E.Unit = sim.make_unit({"name": sim.new_name(), "traits": [], "hp": 46, "atk": 5, "def": 2, "spd": 1.0, "skills": {}}, D.VILLAGE)
		sim.units.append(ru)
		ru.max_hp = 46.0
		ru.hp = 46.0
		ru.def = 2.5
		ru.pos = spot - toward * float(opts.get("reserve_gap", 160.0)) + toward.orthogonal() * (float(i) - 1.0) * 24.0
		if bool(opts.get("reserve_now", false)): sim.assign_attack(ru, warriors[i % warriors.size()])
		else: reserves.append(ru)
		ours.append(ru)


	var rep := {}
	var moments: Array = []
	sim.battle_ended.connect(func(r): if rep.is_empty(): rep.merge(r))
	sim.battle_moment.connect(func(m): moments.append(m))
	var verbose: bool = opts.get("verbose", false)
	var t_start: float = sim.time
	if verbose: sim.battle_moment.connect(func(m): print("  %6.1f %-12s %s" % [float(m["t"]) - t_start, m["kind"], m.get("why", m.get("who", m.get("name", "")))]))
	var errors: Array = []
	var t := 0.0
	var started := false
	var max_groups_ours := 0
	var held_while_broke := false
	var slot_n := 0 # (line fighters in contact, counted each tick: docs/battle.md §19)
	var slot_off := 0 # (of those, standing more than file_w from their slot)
	while t < secs:
		sim.tick(dt)
		if sim.paused:
			if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
			sim.paused = false
		t += dt
		if their_stamina < 1.0:
			for w in warriors:
				if not tired_set.has(w.id) and sim.battle.fighters.has(w.id) and ours.any(func(u): return not u.dead and u.pos.distance_to(w.pos) < 40.0):
					sim.battle.fighters[w.id]["stamina"] = their_stamina # (they come to blows worn out)
					tired_set[w.id] = true
		if not sim.battle.battles.is_empty(): started = true
		if started and not sim.battle.battles.is_empty():
			var bid0 := int(sim.battle.battles[0]["id"])
			if bool(opts.get("a_hold", false)) and not opts.get("_held", false): opts["_held"] = sim.battle.order(bid0, key_ours, "hold")
			if opts.has("leave_at") and t >= float(opts["leave_at"]) and not opts.get("_left", false): opts["_left"] = sim.battle.order(bid0, key_ours, "leave")
		for ru in reserves.duplicate():
			if sim.battle.add_reserve(ru): reserves.erase(ru)
		var dbg := float(opts.get("debug_every", 0.0))
		if dbg > 0.0 and fmod(t + 1e-6, dbg) < dt:
			var line := "%5.1f" % t
			for e in ours + warriors:
				var f: Dictionary = sim.battle.fighters.get(e.id, {})
				if e == warriors[0]: line += "  ||"
				if f.is_empty():
					line += "  %s" % ("x" if e.dead else ("-%s@%d h%d%s" % [String(e.job.get("type", "")).substr(0, 3), roundi(e.pos.distance_to(warriors[0].pos)), roundi(e.hp), "!" if sim.hunt.bands.has(warriors[0].id) and sim.hunt.bands[warriors[0].id]["go"] else ""] if e is E.Unit else "-%s%s h%d" % ["F" if e.fleeing else "", "f" if e.fled else "", roundi(e.hp)]))
					continue
				var tg = sim.battle._ent(int(f.get("tgt", -1)))
				line += "  %s%s/%s%s h%d" % [String(f["st"]).substr(0, 1), "T" if tg else ".", str(f.get("place", -1)), ("@%d" % roundi(e.pos.distance_to(tg.pos))) if tg else "", roundi(e.hp)]
				if bool(opts.get("at_ford", false)): line += "(%d,%d)" % [roundi((e.pos - (D.FORDS[0]["p"] as Vector2)).dot(D.FORDS[0]["t"])), roundi((e.pos - (D.FORDS[0]["p"] as Vector2)).dot(D.FORDS[0]["n"]))]
			print(line)
		for b in sim.battle.battles:
			var gs: Array = b["groups"].filter(func(g): return g["side"] == key_ours)
			max_groups_ours = maxi(max_groups_ours, gs.size())
			if gs.any(func(g): return g["state"] == "broken") and gs.any(func(g): return g["state"] == "formed" and int(g["rallies"]) == 0): held_while_broke = true
			errors.append_array(_invariants(sim, b))
			for g in b["groups"]:
				for id in g["members"]:
					var f: Dictionary = sim.battle.fighters[id]
					var sp = sim.battle._slot_pos(sim.battle._ent(id), f, g)
					if sp == null or f["st"] != "in" or int(f.get("tgt", -1)) < 0: continue
					slot_n += 1
					if sim.battle._ent(id).pos.distance_to(sp) > float(sim.battle.C["line"]["file_w"]): slot_off += 1
		if verbose and fmod(t + 1e-6, 2.0) < dt:
			for b in sim.battle.battles:
				var line := "  %6.1f" % t
				for sd in b["sides"]:
					line += "  [%s r%.2f F%d]" % [sd["key"], sim.battle.resolve(sd), sd["F"]]
					for g in b["groups"]:
						if g["side"] == sd["key"]: line += " g%d:%s m%.2f c%.2f %d/%d" % [g["id"], g["state"].substr(0, 4), g["morale"], g["cohesion"], sim.battle._count_in(g), g["members"].size()]
				print(line)
		if started and sim.battle.battles.is_empty() and not rep.is_empty(): break
		if not sim.battle.on and (ours.all(func(u): return u.dead or (u is E.Unit and u.job.get("type", "") != "attack")) or warriors.all(func(w): return w.dead or w.fleeing)): break
	var ours_dead := ours.filter(func(u): return u.dead).size()
	var theirs_dead := warriors.filter(func(w): return w.dead).size()
	var standing: Array = rep.get("standing", [])
	var w: String = rep.get("winner", "")
	var winner := "none" if w == "" else ("ours" if w == key_ours else "theirs")
	var breaks := 0
	var rallies := 0
	var our_breaks := 0
	for m in moments:
		if m["kind"] == "breaks":
			breaks += 1
			if m.get("side", "") == key_ours: our_breaks += 1
		elif m["kind"] == "rallies": rallies += 1
	return {"winner": winner, "secs": float(rep.get("secs", t)), "ours_dead": ours_dead, "theirs_dead": theirs_dead,
		"ours_n": n_ours, "theirs_n": n_theirs, "breaks": breaks, "our_breaks": our_breaks, "rallies": rallies, "broke_why": rep.get("broke_why", []),
		"moments": moments.size(), "groups_ours": max_groups_ours, "held_while_broke": held_while_broke,
		"ended": started and not rep.is_empty(), "errors": errors,
		"events": moments.map(func(m): return "%s@%.2f" % [m["kind"], float(m["t"])]),
		"kinds": _kinds(moments, key_ours), "slot_n": slot_n, "slot_off": slot_off}

## How many of each kind of moment, and whether ours (`kind:ours`) where the moment names a side.
static func _kinds(moments: Array, key_ours: String) -> Dictionary:
	var out := {}
	for m in moments:
		var k: String = m["kind"]
		out[k] = int(out.get(k, 0)) + 1
		if m.get("side", "") == key_ours: out[k + ":ours"] = int(out.get(k + ":ours", 0)) + 1
	return out

## Correctness invariants (docs/battle.md §7.1) that must hold at every tick.
static func _invariants(sim, b: Dictionary) -> Array:
	var out: Array = []
	var seen := {}
	for g in b["groups"]:
		if int(g["rallies"]) > int(sim.battle.C["rally"]["rally_max"]): out.append("group %d rallied %d times" % [g["id"], g["rallies"]])
		if g["members"].size() > int(sim.battle.C["group_max"]): out.append("group %d has %d members" % [g["id"], g["members"].size()])
		for id in g["members"]:
			if seen.has(id): out.append("fighter %d in two groups" % id)
			seen[id] = true
			var f: Dictionary = sim.battle.fighters.get(id, {})
			if f.is_empty() or int(f["g"]) != int(g["id"]) or int(f["b"]) != int(b["id"]): out.append("fighter %d's record disagrees with its group" % id)
		if float(g["cohesion"]) < -1e-6 or float(g["cohesion"]) > float(sim.battle._formation(g).get("cohesion_max", 1.0)) + 1e-6: out.append("group %d cohesion %.3f out of bounds" % [g["id"], g["cohesion"]])
		if float(g["morale"]) < -1e-6 or float(g["morale"]) > 1.0 + 1e-6: out.append("group %d morale %.3f out of bounds" % [g["id"], g["morale"]])
	return out

## Open land on the village's side, out of reach of any fire unless near_fire.
static func _field(sim, near_fire: bool) -> Vector2:
	var hr := float(sim.battle.C["morale"]["hearth_r"])
	for r in ([160.0] if near_fire else [560.0, 640.0, 720.0, 480.0]):
		for k in 16:
			var p: Vector2 = D.VILLAGE + Vector2.from_angle(float(k) * TAU / 16.0) * r
			if p.x < 100 or p.y < 100 or p.x > D.W - 100 or p.y > D.H - 100: continue
			if D.is_water(p) or not D.same_side(p, D.VILLAGE) or D.river_dist(p) < D.RIVER_HALF + 260.0: continue
			var f = sim.nearest_serving("warmth", p)
			if not near_fire and f and f.pos.distance_to(p) < hr + 60.0: continue
			return p
	return D.VILLAGE + Vector2(0, 200)

## The way the warriors come from: away from the village.
static func _toward(spot: Vector2) -> Vector2:
	var d := spot - D.VILLAGE
	return d.normalized() if d.length() > 1.0 else Vector2.RIGHT
