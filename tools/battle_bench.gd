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
	var cid: String = sim.rivals.clans.keys()[0]
	var c: Dictionary = sim.rivals.clans[cid]
	c["met"] = true
	sim.predators.clear()
	# our people: the grown-ups of the tribe (and newcomers when there are too few), the rest far off
	var pool: Array = sim.living().filter(func(u): return u.role == "")
	while pool.size() < n_ours:
		var nu: E.Unit = sim.make_unit({"name": sim.new_name(), "traits": [], "hp": 46, "atk": 5, "def": 2, "spd": 1.0, "skills": {}}, D.VILLAGE)
		sim.units.append(nu)
		pool.append(nu)
	var ours: Array = pool.slice(0, n_ours)
	for u in pool.slice(n_ours): u.pos = D.VILLAGE
	if bool(opts.get("chief", false)): sim.appoint(ours[randi() % ours.size()], "warchief")
	var gap := float(opts.get("split_gap", 200.0))
	for i in ours.size():
		var u: E.Unit = ours[i]
		var at := spot + toward.orthogonal() * (float(i % 4) - 1.5) * 24.0 - toward * float(i / 4) * 22.0
		if bool(opts.get("split", false)): at += toward.orthogonal() * (gap * 0.5 if i % 2 == 0 else -gap * 0.5)
		u.pos = at
		u.path = []
		u.sleeping = false
		u.hunger = 90.0
		if matched:
			u.max_hp = 46.0
			u.hp = 46.0
			u.def = 2.5
			u.skills["combat"]["lv"] = 0
	var a_sum := 0.0 # (matched: the warriors' blows a second and defence equal to ours; they strike every 1.25 s)
	var d_sum := 0.0
	for u in ours:
		a_sum += sim.unit_atk(u) * 1.25 / sim.arms.cd(u)
		d_sum += sim.unit_def(u)
	var warriors: Array = []
	for i in n_theirs:
		var w: E.Predator = sim.rivals._spawn(c, "warrior")
		w.pos = spot + toward * 220.0 + toward.orthogonal() * (float(i % 4) - 1.5) * 24.0 + toward * float(i / 4) * 22.0
		w.raid = true
		w.raid_t = 9999.0
		w.goal = spot
		w.den = c["pos"]
		if matched:
			w.max_hp = 46.0
			w.hp = 46.0
			w.def = d_sum / maxf(1.0, float(ours.size()))
			w.atk = a_sum / maxf(1.0, float(ours.size()))
		warriors.append(w)
	if bool(opts.get("their_leader", true)) and not warriors.is_empty(): warriors[randi() % warriors.size()].leader = true
	if bool(opts.get("focus", false)):
		for w in warriors: w.goal = ours[0].pos
	for u in ours:
		var near: E.Predator = warriors[0]
		for w in warriors:
			if w.pos.distance_to(u.pos) < near.pos.distance_to(u.pos): near = w
		sim.assign_attack(u, near)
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
	while t < secs:
		sim.tick(dt)
		if sim.paused:
			if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
			sim.paused = false
		t += dt
		if not sim.battle.battles.is_empty(): started = true
		for b in sim.battle.battles:
			var gs: Array = b["groups"].filter(func(g): return g["side"] == "ours")
			max_groups_ours = maxi(max_groups_ours, gs.size())
			if gs.any(func(g): return g["state"] == "broken") and gs.any(func(g): return g["state"] == "formed" and int(g["rallies"]) == 0): held_while_broke = true
			errors.append_array(_invariants(sim, b))
		if verbose and fmod(t + 1e-6, 2.0) < dt:
			for b in sim.battle.battles:
				var line := "  %6.1f" % t
				for sd in b["sides"]:
					line += "  [%s r%.2f F%d]" % [sd["key"], sim.battle.resolve(sd), sd["F"]]
					for g in b["groups"]:
						if g["side"] == sd["key"]: line += " g%d:%s m%.2f c%.2f %d/%d" % [g["id"], g["state"].substr(0, 4), g["morale"], g["cohesion"], sim.battle._count_in(g), g["members"].size()]
				print(line)
		if started and sim.battle.battles.is_empty() and not rep.is_empty(): break
		if not sim.battle.on and (ours.all(func(u): return u.dead or u.job.get("type", "") != "attack") or warriors.all(func(w): return w.dead or w.fleeing)): break
	var ours_dead := ours.filter(func(u): return u.dead).size()
	var theirs_dead := warriors.filter(func(w): return w.dead).size()
	var standing: Array = rep.get("standing", [])
	var w: String = rep.get("winner", "")
	var winner := "none" if w == "" else ("ours" if w == "ours" else "theirs")
	var breaks := 0
	var rallies := 0
	var our_breaks := 0
	for m in moments:
		if m["kind"] == "breaks":
			breaks += 1
			if m.get("side", "") == "ours": our_breaks += 1
		elif m["kind"] == "rallies": rallies += 1
	return {"winner": winner, "secs": float(rep.get("secs", t)), "ours_dead": ours_dead, "theirs_dead": theirs_dead,
		"ours_n": n_ours, "theirs_n": n_theirs, "breaks": breaks, "our_breaks": our_breaks, "rallies": rallies, "broke_why": rep.get("broke_why", []),
		"moments": moments.size(), "groups_ours": max_groups_ours, "held_while_broke": held_while_broke,
		"ended": started and not rep.is_empty(), "errors": errors,
		"events": moments.map(func(m): return "%s@%.2f" % [m["kind"], float(m["t"])])}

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
		if float(g["cohesion"]) < -1e-6 or float(g["cohesion"]) > float(sim.battle.C["cohesion"]["max"]) + 1e-6: out.append("group %d cohesion %.3f out of bounds" % [g["id"], g["cohesion"]])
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
