## How people react to what happens around them (sim.react). The rules report a happening
## with trigger(event, ctx) (ctx: "at" place, "victim" person, "danger" place, "attacker"
## beast, "cause"); config/reactions.json says, per event, which responses follow, who
## takes part and all the numbers and texts. A response drops the person's work for a
## moment (interrupt: kept in u.resume_job, restored by sim._end_errand) to do one of the
## verbs coded here:
##
##   cover     - out of the huts and away from buildings, crouch until the shaking stops
##               ("then": trigger another event afterwards, e.g. tend the hurt)
##   aid       - run to someone hurt and dress the wound
##   flee      - run directly away from the danger (or from the river)
##   firefight - beat out a fire threatening home (a tree put out in time survives)
##   defend    - come and fight a beast or raider that attacks someone
##   warm      - someone freezing goes to the nearest fire and stays until warm again
##   shelter   - hide in one's hut (or cower outdoors) until ctx "until"
##   look      - people standing about (no work, or an idle act) come over to see something
##               (a new building, a newborn, strangers, a kill) and stand round it a moment
##   startle   - a start at a sudden noise: stop dead for a moment, then carry on
##
## Wildfire is not a one-off: while anything burns, update() runs the "wildfire" responses
## once a second for everyone near a fire (the first one that takes a person wins).
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const Config = preload("res://scripts/config.gd")

const VERBS := ["cover", "aid", "flee", "firefight", "defend", "warm", "shelter", "look", "startle"]
const WHO := ["all", "able", "victim", "near", "river", "helpers"]

var C: Dictionary = Config.load_cfg("reactions")
var sim
var _t := 0.0
## The defenders picked for a `defend` response, kept for the moment it is dispatched: the
## trigger calls back once per candidate, they all get the same answer.
var _cache_squad: Array = []
var _cache_squad_key := ""
var _cache_squad_t := -1.0
var _cache_squad_r = null # the response the cached squad was for (by identity)

func _init(s) -> void:
	sim = s

## Problems in a reactions config (unknown verbs or selectors), for tests and modders.
static func problems(cfg: Dictionary) -> Array:
	var out: Array = []
	for ev in cfg.get("on", {}):
		for r in cfg["on"][ev]:
			if not r is Dictionary or not r.get("do", "") in VERBS: out.append("%s: unknown response %s" % [ev, str(r)])
			elif not r.get("who", "all") in WHO: out.append("%s: unknown who '%s'" % [ev, r["who"]])
	return out

## The farthest "reach" of an event's responses (0 if none): how far the rules need look.
func reach_of(event: String) -> float:
	var m := 0.0
	for r in responses(event): m = maxf(m, float(r.get("reach", 0)))
	return m

## The responses configured for an event ([] if none).
func responses(event: String) -> Array:
	return C.get("on", {}).get(event, [])

## Who can drop their work to help: able grown-ups of the village (not crews, scouts,
## envoys or traders), not hurt or sick, not busy with something that matters more.
func able(u: E.Unit) -> bool:
	var ca: Dictionary = C.get("able", {})
	if u.dead or u.role != "" or sim.in_hut(u) or u.sick > 0 or u.hp < u.max_hp * float(ca.get("min_hp", 0.5)): return false
	return not (u.job.get("type", "") in ca.get("busy", [])) and not u.job.get("flee", false)

## Drop the current work for `job` (marked as a reaction), keeping the work to come back to.
func interrupt(u: E.Unit, job: Dictionary) -> void:
	sim.set_aside(u)
	job["react"] = true
	sim.set_job(u, job, u.job_key)
	u.sleeping = false
	sim.life.hush(u) # (whatever they were chatting about, it's over)

# ------------------------------------------------------------ dispatch
## Something happened: run its configured responses. A person taken by one response is
## not picked by the next.
func trigger(event: String, ctx: Dictionary = {}) -> void:
	ctx = _clean_ctx(ctx)
	var taken := {}
	for r in responses(event):
		for u in _pick(r, ctx):
			if taken.has(u.id): continue
			if _respond(r, u, ctx):
				taken[u.id] = true
				if r.has("talk") and r.get("do", "") != "look" and randf() < float(r.get("talk_chance", 0.3)): # (look speaks on arrival)
					sim.life.say(u, str(r["talk"]), "", bool(r.get("talk_force", false)))

## The context from outside made safe: places are finite points ([x, y] from JSON becomes one),
## people are people; anything else is dropped (and the defaults apply).
func _clean_ctx(ctx: Dictionary) -> Dictionary:
	var out := ctx.duplicate()
	for k in ["at", "danger"]:
		if not out.has(k): continue
		var p = out[k]
		if p is Array and p.size() == 2 and (p[0] is int or p[0] is float) and (p[1] is int or p[1] is float): p = Vector2(p[0], p[1])
		if p is Vector2 and p.is_finite(): out[k] = p
		else: out.erase(k)
	for k in ["victim", "attacker"]:
		if out.has(k) and not (out[k] is Object and "id" in out[k]): out.erase(k)
	return out

## The people a response applies to.
func _pick(r: Dictionary, ctx: Dictionary) -> Array:
	var at: Vector2 = ctx.get("danger", ctx.get("at", D.VILLAGE))
	var reach: float = float(r.get("reach", INF))
	var out: Array = []
	match r.get("who", "all"):
		"victim": # (within "reach" of the danger, if both are given)
			var v = ctx.get("victim")
			if v != null and not v.dead and (not ctx.has("danger") or v.pos.distance_to(ctx["danger"]) < reach): out = [v]
		"near": out = sim.living().filter(func(u): return reach > 0.0 and u.pos.distance_squared_to(at) < reach * reach)
		"river": out = sim.living().filter(func(u): return D.river_dist(u.pos) < reach)
		"able": out = sim.living().filter(func(u): return able(u) and reach > 0.0 and u.pos.distance_squared_to(at) < reach * reach)
		"helpers": out = _helpers(r, ctx)
		_: out = sim.living()
	return out.filter(func(u): return _fits(r, u))

func _fits(r: Dictionary, u: E.Unit) -> bool:
	if r.has("roles") and not (u.role in r["roles"]): return false
	if u.role in r.get("skip_roles", []) and not sim.in_hut(u): return false
	if u.job.get("type", "") in r.get("skip_jobs", []): return false
	return true

## The nearest able people on the victim's side of the water, minus those already helping.
func _helpers(r: Dictionary, ctx: Dictionary) -> Array:
	var v = ctx.get("victim")
	if v == null: return []
	var near: Array = []
	for o in sim.living():
		if o == v or not able(o) or (o.role == "child"): continue
		var reach: float = float(r.get("reach", 300))
		for t in r.get("reach_by_trait", {}):
			if o.has_trait(t): reach = float(r["reach_by_trait"][t])
		var close: bool = sim.life.on and (sim.life.kin(o, v) or sim.life.bond(o, v) >= float(sim.life.C["bonds"]["friend_at"]))
		if close: reach += float(r.get("bond_reach", 0)) # friends and kin come from further, and first
		if reach <= 0.0 or o.pos.distance_squared_to(v.pos) >= reach * reach or not D.same_side(o.pos, v.pos): continue
		var d: float = o.pos.distance_to(v.pos)
		near.append([d - (float(r.get("bond_reach", 0)) if close else 0.0), o])
	near.sort_custom(func(a, b): return a[0] < b[0])
	return near.map(func(e): return e[1])

func _respond(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	match r.get("do", ""):
		"cover": return _start_cover(r, u)
		"aid": return start_aid(r, u, ctx)
		"flee": return _start_flee(r, u, ctx)
		"firefight": return _start_firefight(r, u, ctx)
		"defend": return _start_defend(r, u, ctx)
		"warm": return _start_warm(r, u)
		"shelter": return start_shelter(r, u, ctx)
		"look": return _start_look(r, u, ctx)
		"startle": return _start_startle(r, u, ctx)
	push_warning("reactions.json: unknown response '%s'" % r.get("do", ""))
	return false

func _act(r: Dictionary, i: int, who: String = "") -> String:
	var acts: Array = r.get("acts", [])
	if i >= acts.size(): return ""
	var a: String = acts[i]
	return a.replace("%s", who) if a.contains("%s") else a

# ------------------------------------------------------------ cover (earthquake)
func _start_cover(r: Dictionary, u: E.Unit) -> bool:
	if u.job.get("type", "") == "cover": return false
	var spot := open_spot(u.pos, float(r.get("clear", 110)), float(r.get("max_move", 160)))
	if sim.in_hut(u):
		if not r.get("wake", true): return false
		var hut = sim.struct_by_id(u.bed_id)
		if hut: u.pos = hut.pos + Vector2(0, 14) # out of the door
		u.bed_pos = null
	interrupt(u, {"type": "cover", "to": spot, "t": 0.0, "r": r, "pose": r.get("pose", "")})
	return true

## Somewhere close to p, at least `clear` from buildings (moving at most `max_move`), on
## the same side of the water and out of it.
func open_spot(p: Vector2, clear := 110.0, max_move := 160.0) -> Vector2:
	var away := Vector2.ZERO
	for s in sim.structures:
		if not s.built or D.STRUCTURES[s.type].get("open", false): continue
		var d: float = s.pos.distance_to(p)
		if d < clear: away += (p - s.pos).normalized() * (clear - d) if d > 1.0 else Vector2(1, 0) * clear
	var q := p + away.limit_length(max_move)
	q = Vector2(clampf(q.x, 30, D.W - 30), clampf(q.y, 40, D.H - 40))
	if D.region_at(q) != D.region_at(p): q = p
	return sim.dry_spot(q)

func do_cover(u: E.Unit, j: Dictionary, dt: float) -> void:
	var r: Dictionary = j.get("r", {})
	if not sim.approach(u, j["to"], 6, dt):
		u.act = _act(r, 0)
		return
	u.act = _act(r, 1)
	j["t"] += dt
	if j["t"] >= float(r.get("time", 7)) and sim.nat.shake <= float(r.get("until_shake", 0.3)):
		sim.end_errand(u)
		if r.has("then"): # the shaking is over: now see to anyone who was hurt
			for v in sim.living():
				if v.hp < v.max_hp * float(r.get("then_below", 0.8)) and v.pos.distance_to(u.pos) < float(r.get("then_reach", 320)):
					trigger(r["then"], {"victim": v, "at": v.pos})

# ------------------------------------------------------------ aid (the wounded)
func start_aid(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	var v = ctx.get("victim")
	if v == null or v.dead or v.hp >= v.max_hp * float(r.get("below", 0.9)): return false
	if sim.weigh.danger_at(v.pos) != "": return false # (not into the flood, nor up to the beast that is still there)
	var tending: int = sim.units.filter(func(o): return not o.dead and o.job.get("type", "") == "aid" and o.job.get("victim", -1) == v.id).size()
	if tending >= int(r.get("count", 2)): return false
	interrupt(u, {"type": "aid", "victim": v.id, "t": 0.0, "r": r})
	if r.has("popup"): sim.popup(u.pos + Vector2(0, -26), tr(r["popup"]) % tr(v.name), Color("#9ad88a"))
	return true

func do_aid(u: E.Unit, j: Dictionary, dt: float) -> void:
	var r: Dictionary = j.get("r", {})
	var v: E.Unit = sim.unit_by_id(j["victim"])
	if v == null or v.dead or v.hp >= v.max_hp * 0.95 or sim.weigh.danger_at(v.pos) != "": # (healed, or now where nobody should go)
		sim.end_errand(u)
		return
	if not sim.approach(u, v.pos + Vector2(14, 6), 10, dt):
		u.act = _act(r, 0, v.name)
		return
	u.act = _act(r, 1, v.name)
	j["t"] += dt
	if j["t"] >= float(r.get("time", 5)):
		v.hp = minf(v.max_hp, v.hp + v.max_hp * float(r.get("heal", 0.2)) * sim.inv.heal_mult())
		for k in r.get("xp", {}): sim.gain_xp(u, k, float(r["xp"][k]))
		if r.has("remember"): sim.remember(v, tr(r["remember"]) % [tr(u.name), sim.day()], 4, "aid", [u])
		sim.end_errand(u)

# ------------------------------------------------------------ flee
## Run directly away from the danger (not toward a home that may lie beyond it). "dist" is
## how far; "beyond" runs to `reach + beyond` from the danger instead; who: "river" runs
## away from the nearest river ("resume": false drops the work instead of going back to it).
func _start_flee(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	if u.job.get("flee", false) or u.job.get("type", "") in ["cover", "firefight"]: return false
	if r.get("who", "") == "river":
		var info := D.river_info(u.pos)
		var to: Vector2 = sim.dry_spot(info["c"] + info["n"] * float(r.get("dist", 380)))
		if r.get("resume", true): interrupt(u, {"type": "move", "to": to, "flee": true})
		else: sim.set_job(u, {"type": "move", "to": to, "flee": true}) # (the work is by the water: drop it)
		return true
	var danger: Vector2 = ctx.get("danger", ctx.get("at", u.pos))
	var dist: float = float(r.get("dist", 260))
	if r.has("beyond"): dist = float(r.get("reach", 0)) - u.pos.distance_to(danger) + float(r["beyond"])
	flee_from(u, danger, dist)
	if r.has("popup"): sim.popup(u.pos + Vector2(0, -30), tr(r["popup"]), Color("#ff9b7a"))
	return true

func flee_from(u: E.Unit, danger: Vector2, dist: float) -> void:
	var dir := (u.pos - danger).normalized() if u.pos.distance_to(danger) > 1.0 else Vector2(1, 0)
	var to := u.pos + dir * dist
	to = Vector2(clampf(to.x, 30, D.W - 30), clampf(to.y, 40, D.H - 40))
	if D.region_at(to) != D.region_at(u.pos): to = u.home
	interrupt(u, {"type": "move", "to": sim.dry_spot(to), "flee": true})

# ------------------------------------------------------------ defend (beasts, raiders)
## Who comes to `v`'s aid against `p`: the best of the able people this response can reach
## (threat.gd), no more than the threat still needs and at most the response's `count`.
## A threat already met gets no more hands, so a pack that strikes several people at once
## does not pull the whole village off its work.
func _defend_squad(r: Dictionary, ctx: Dictionary) -> Array:
	var p = ctx.get("attacker")
	var v = ctx.get("victim")
	var cap := int(r.get("count", 3))
	var key := "%d:%d:%d" % [p.id if p else -1, v.id if v else -1, cap]
	if _cache_squad_t == sim.time and _cache_squad_key == key and is_same(_cache_squad_r, r): return _cache_squad # (the response by identity: config dicts are shared, and str(r) cost a build per call)
	var ps: Array = sim.threat.group_of(p)
	var pool: Array = _helpers(r, ctx).filter(func(o): return _fits(r, o))
	_cache_squad = sim.threat.squad(ps, pool, cap, v)
	_cache_squad_key = key
	_cache_squad_r = r
	_cache_squad_t = sim.time
	return _cache_squad

func _start_defend(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	var p = ctx.get("attacker")
	var v = ctx.get("victim")
	if p == null or v == null or p.dead or p.kind in r.get("skip_attackers", []): return false
	if not _defend_squad(r, ctx).has(u): return false # (enough hands already, or there are better ones for it)
	sim.set_aside(u)
	sim.assign_attack(u, p, u.job_key)
	u.sleeping = false
	if r.has("popup"): sim.popup(u.pos + Vector2(0, -26), tr(r["popup"]) % tr(v.name), Color("#ffd36b"))
	return true

# ------------------------------------------------------------ wildfire
## Once a second while something burns: the "wildfire" responses for everyone near a fire.
func update(dt: float) -> void:
	_t -= dt
	if _t > 0.0: return
	_t = 1.0
	var nat = sim.nat
	if nat.burning.is_empty(): return
	var fires: Array = []
	for id in nat.burning:
		var n = sim.node_by_id(id)
		if n: fires.append(n)
	if fires.is_empty(): return
	for u in sim.living():
		if sim.in_hut(u) or u.job.get("type", "") in ["attack", "firefight"]: continue
		var near = null
		var nd := INF
		for n in fires:
			var d: float = n.pos.distance_to(u.pos)
			if d < nd and D.same_side(n.pos, u.pos):
				nd = d
				near = n
		if near == null: continue
		var ctx := {"at": near.pos, "danger": near.pos, "fire": near}
		for r in responses("wildfire"):
			if nd < float(r.get("reach", INF)) and _fits(r, u) and (r.get("who", "") != "able" or able(u)) and _respond(r, u, ctx): break

func _start_firefight(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	var fire = ctx.get("fire")
	if fire == null: return false
	var threat: bool = fire.pos.distance_to(D.VILLAGE) < float(r.get("near_home", 700)) \
		or sim.structures.any(func(s): return s.built and sim.ours(s) and s.pos.distance_to(fire.pos) < float(r.get("near_building", 200)))
	if not threat: return false
	var fighting: int = sim.units.filter(func(o): return not o.dead and o.job.get("type", "") == "firefight").size()
	if fighting >= int(r.get("count", 6)): return false
	interrupt(u, {"type": "firefight", "r": r})
	if r.has("popup"): sim.popup(u.pos + Vector2(0, -26), tr(r["popup"]), Color("#ffb070"))
	return true

func do_firefight(u: E.Unit, j: Dictionary, dt: float) -> void:
	var r: Dictionary = j.get("r", {})
	var nat = sim.nat
	var best = null
	var bd := INF
	for id in nat.burning:
		var n = sim.node_by_id(id)
		if n and D.same_side(n.pos, u.pos) and n.pos.distance_to(u.pos) < bd:
			bd = n.pos.distance_to(u.pos)
			best = n
	if best == null or bd > float(r.get("give_up", 630)):
		sim.end_errand(u)
		return
	# beat at the flames from the edge, not from inside them
	var off: float = float(r.get("stand_off", 62))
	var stand: Vector2 = best.pos + (u.pos - best.pos).normalized() * off if u.pos.distance_to(best.pos) > 1.0 else best.pos + Vector2(off, 0)
	if not sim.approach(u, stand, 8, dt):
		u.act = _act(r, 0)
		return
	u.act = _act(r, 1)
	nat.burning[best.id] -= dt * float(r.get("rate", 1.6))
	if nat.burning[best.id] <= 0.0:
		nat.burning.erase(best.id) # put out in time: the tree survives, scorched
		for k in r.get("xp", {}): sim.gain_xp(u, k, float(r["xp"][k]))
		if r.has("out_popup"): sim.popup(best.pos + Vector2(0, -40), tr(r["out_popup"]), Color("#a8d8ff"))
		if nat.burning.is_empty() and r.has("log"): sim.add_log(tr(r["log"]), "story")

# ------------------------------------------------------------ warm (freezing)
## Below `below` of their health, or at the point of no return (weigh.must_head_back: what
## is left only just covers the way back), someone out in the cold heads for the nearest
## fire by the way they walk.
func _start_warm(r: Dictionary, u: E.Unit) -> bool:
	if u.job.get("type", "") == "warm" or sim.near_warmth(u): return false
	var low := u.hp < u.max_hp * float(r.get("below", 0.55))
	if not low and not sim.weigh.must_head_back(u): return false
	var fire = sim.weigh.nearest_warmth(u.pos)
	if fire == null: return false
	interrupt(u, {"type": "warm", "to": fire.pos + Vector2(randf_range(-30, 30), randf_range(10, 40)), "r": r})
	if not low: sim.weigh.note_turned_back(u) # (turned back at the point of no return, still warm enough: a word, no popup)
	elif r.has("popup"): sim.popup(u.pos + Vector2(0, -30), tr(r["popup"]), Color("#a8d8ff"))
	return true

func do_warm(u: E.Unit, j: Dictionary, dt: float) -> void:
	var r: Dictionary = j.get("r", {})
	if (u.hp >= u.max_hp * float(r.get("until", 0.8)) and sim.near_warmth(u)) or not sim.hz.cold_can_kill(): # (warm again by a fire, or the cold is over)
		sim.end_errand(u) # (warm again by the fire, or the cold is over)
		return
	if not sim.approach(u, j["to"], 4, dt):
		u.act = _act(r, 0)
		return
	u.act = _act(r, 1)

# ------------------------------------------------------------ shelter (panic)
func start_shelter(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	var jt: String = u.job.get("type", "")
	if jt == "shelter" or u.job.get("react", false) or u.job.get("flee", false): return false
	interrupt(u, {"type": "shelter", "until": float(ctx.get("until", sim.time + float(r.get("time", 25)))), "r": r})
	return true

func do_shelter(u: E.Unit, j: Dictionary, dt: float) -> void:
	var r: Dictionary = j.get("r", {})
	if sim.time >= float(j["until"]):
		sim.wake(u)
		sim.end_errand(u)
		return
	if u.sleeping: return
	if u.bed_pos == null: sim.pick_bed(u)
	if not sim.approach(u, u.bed_pos, 5, dt):
		u.act = _act(r, 0)
		return
	if u.bed_id >= 0:
		u.sleeping = true # (in_hut: hidden, out of reach of beasts)
		u.act = _act(r, 1)
	else:
		u.act = _act(r, 2)

# ------------------------------------------------------------ look (something to see)
## Only people standing about come (no work, or an idle act of life.gd), and only while
## everyday life is on (sim.life.on); "chance" each, at most "count" at once.
func _start_look(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	if not sim.life.on or u.sleeping or sim.in_hut(u) or not sim.is_idle(u): return false
	if u.role != "" and u.role != "child": return false
	if randf() >= float(r.get("chance", 1.0)): return false
	if sim.units.filter(func(o): return not o.dead and o.job.get("type", "") == "look" and o.job.get("r", {}) == r).size() >= int(r.get("count", 5)): return false
	var at: Vector2 = ctx.get("at", u.pos)
	var dir := (u.pos - at).normalized() if u.pos.distance_to(at) > 1.0 else Vector2.from_angle(randf() * TAU)
	var to: Vector2 = sim.dry_spot(at + dir.rotated(randf_range(-0.5, 0.5)) * Config.rand_in(r.get("ring", [40, 70])))
	if not D.same_side(to, u.pos): return false
	interrupt(u, {"type": "look", "to": to, "face": at, "t": 0.0, "time": Config.rand_in(r.get("time", [4, 7])), "r": r})
	return true

func do_look(u: E.Unit, j: Dictionary, dt: float) -> void:
	var r: Dictionary = j.get("r", {})
	if not sim.approach(u, j["to"], 6, dt):
		u.act = _act(r, 0)
		if sim.time - u.job_t > 30.0: sim.end_errand(u) # (too far: never mind)
		return
	u.act = _act(r, 1)
	u.face = j["face"]
	if j["t"] == 0.0 and r.has("talk") and randf() < float(r.get("talk_chance", 0.5)): sim.life.say(u, str(r["talk"]))
	j["t"] += dt
	if j["t"] >= float(j["time"]): sim.end_errand(u)

# ------------------------------------------------------------ startle (thunder)
func _start_startle(r: Dictionary, u: E.Unit, ctx: Dictionary) -> bool:
	if not sim.life.on or u.sleeping or sim.in_hut(u) or u.job.get("flee", false) or u.job.get("react", false): return false
	if u.job.get("type", "") in ["attack", "bury", "envoy", "trade_trip", "depart"]: return false
	interrupt(u, {"type": "startle", "t": 0.0, "time": Config.rand_in(r.get("time", [1, 2])), "r": r, "face": ctx.get("at", u.pos)})
	return true

func do_startle(u: E.Unit, j: Dictionary, dt: float) -> void:
	u.act = _act(j.get("r", {}), 0)
	u.face = j["face"]
	j["t"] += dt
	if j["t"] >= float(j["time"]): sim.end_errand(u)
