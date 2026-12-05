## Bridges: a `bridge` structure across a river is a crossing (data.gd D.BRIDGES, kept in step
## with the built ones by sync()), walked at full speed and open in flood. And whether one is
## worth building: the walking it would save, measured from the walks people take across the
## rivers (note()), against what it costs to build: the builders' work and the labour of
## gathering its wood. Owned by the simulation as `sim.bridges`; config/bridges.json.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")

var C: Dictionary = preload("res://scripts/config.gd").load_cfg("bridges")

var sim
var trips: Array = [] # walks that crossed a river: [from, to, region from, region to, length, time]
var _cache_n := -1 # sim._cache_structs_n when D.BRIDGES was last laid
var _cache_best := {} # best(): {out, t}
var _cache_laid: Array = [] # the [id, pos] D.BRIDGES was last laid from

func _init(s) -> void:
	sim = s

## Lay D.BRIDGES from the bridges that stand (anyone's: a bridge carries whoever comes).
## At a new game, a load, and whenever a building rises or falls (update()).
func sync() -> void:
	_cache_n = sim._cache_structs_n
	var list: Array = []
	for s in sim.structures:
		if s.built and D.STRUCTURES[s.type].get("bridge", false): list.append([s.id, s.pos, s.type])
	if list == _cache_laid and D.BRIDGES.size() == list.size(): return
	var changed := list != _cache_laid
	_cache_laid = list
	D.set_bridges(list)
	if changed: # (the trips' walks were measured over the old crossings)
		for t in trips: t[4] = D.route_len(t[0], t[1])
		_cache_best = {}

func update(_dt: float) -> void:
	if _cache_n != sim._cache_structs_n: sync()

## A walk of u's from `from` along `path` (sim.set_dest): kept as a trip if it crosses a river.
func note(_u: E.Unit, from: Vector2, path: Array) -> void:
	if path.size() < 2: return
	var to: Vector2 = path[path.size() - 1]
	var ra := D.region_at(from)
	var rb := D.region_at(to)
	if ra < 0 or rb < 0 or ra == rb: return
	var l := 0.0
	var p := from
	for q in path:
		l += p.distance_to(q)
		p = q
	trips.append([from, to, ra, rb, l, sim.time])
	if trips.size() > int(C["trips_kept"]): trips.pop_front()

## How many game days the trips counted now cover: since the oldest kept within forget_days
## (at least min_days, so a handful of trips in the first hour is not a flood of them).
func span_days() -> float:
	var since: float = maxf(0.0, sim.time - float(C["forget_days"]) * D.DAY_LEN)
	if trips.size() >= int(C["trips_kept"]): since = maxf(since, float(trips[0][5])) # (the oldest ones were let go: the count covers only since the oldest kept)
	return maxf(float(C["min_days"]), (sim.time - since) / D.DAY_LEN)

## The paces a day a bridge making crossing `c` (D.bridge_crossing) would save: over the trips
## counted between its two banks, the walk each would no longer need, over span_days().
func paces_saved(c: Dictionary) -> float:
	if c.is_empty(): return 0.0
	var forget: float = float(C["forget_days"]) * D.DAY_LEN
	var saved := 0.0
	var across: float = (c["a"] as Vector2).distance_to(c["b"])
	for t in trips:
		if sim.time - float(t[5]) > forget: continue
		var w := 0.0
		if t[2] == c["ra"] and t[3] == c["rb"]: w = (t[0] as Vector2).distance_to(c["a"]) + across + (c["b"] as Vector2).distance_to(t[1])
		elif t[2] == c["rb"] and t[3] == c["ra"]: w = (t[0] as Vector2).distance_to(c["b"]) + across + (c["a"] as Vector2).distance_to(t[1])
		else: continue
		saved += maxf(0.0, float(t[4]) - w)
	return saved / span_days()

## How fast our people walk, on average (the grown-ups'; the config's guess with nobody).
func walk_speed() -> float:
	var n := 0
	var v := 0.0
	for u in sim.living():
		if u.role == "child": continue
		v += sim.unit_speed(u)
		n += 1
	return v / n if n > 0 else float(C["walk_speed"])

## What a bridge costs, in hand-seconds of work: the builders' work, and the labour of
## gathering its wood and stone at the rates the tribe is measured to gather them
## (society.gd rate_of: a hand-day brings in that much, a hand-day is work.job_secs).
func cost_secs() -> float:
	var pc: Dictionary = sim.place_cost("bridge")
	var job_secs := float(sim.soc.S["work"]["job_secs"])
	var secs := float(pc["work"])
	for r in ["wood", "stone"]:
		if float(pc.get(r, 0)) > 0.0: secs += float(pc[r]) * job_secs / maxf(0.1, sim.soc.rate_of(r))
	return secs

## Worth to build at crossing `c`: {saved_secs (hand-seconds of walking saved a day), cost_secs,
## payback_days (how long the walk saved takes to repay the cost), worth (it repays within
## payback_days of the config)}.
func appraise(c: Dictionary) -> Dictionary:
	var saved: float = paces_saved(c) / maxf(1.0, walk_speed())
	var cost := cost_secs()
	var days: float = cost / saved if saved > 0.0 else INF
	return {"saved_secs": saved, "cost_secs": cost, "payback_days": days, "worth": days <= float(C["payback_days"])}

## The point on a river nearest p, if one is within `snap` (where a bridge laid by p would
## stand), else p.
func snap(p: Vector2) -> Vector2:
	var info := D.river_info(p)
	return info["c"] if info["d"] < float(C["snap"]) else p

## Why a bridge can't stand at p ("" if it can): it must span a river between two stretches of
## land, `gap` clear of a ford and of another bridge.
func block(p: Vector2) -> String:
	if D.bridge_crossing(p).is_empty(): return "A bridge must span a river"
	var gap := float(C["gap"])
	for f in D.FORDS:
		if (f["p"] as Vector2).distance_to(p) < gap: return "Too close to a ford"
	for s in sim.structures:
		if s.type == "bridge" and s.pos.distance_to(p) < gap: return "Too close to another bridge"
	return ""

## The spot whose bridge would save the most walking, if that repays its cost within
## payback_days: {pos, saved_secs, cost_secs, payback_days} ({} if no spot is worth it).
## Worked out at most every `every` seconds.
func best() -> Dictionary:
	if not _cache_best.is_empty() and sim.time - float(_cache_best["t"]) < float(C["every"]):
		return _cache_best["out"]
	var top := 0.0
	var at := Vector2.INF
	var homes: Array = sim.settlements()
	var reach := float(C["reach"])
	var step := float(C["step"])
	if not trips.is_empty():
		for pts in D.RIVERS:
			var carry := 0.0
			for k in pts.size() - 1:
				var a: Vector2 = pts[k]
				var b: Vector2 = pts[k + 1]
				var l := a.distance_to(b)
				var x := carry
				while x < l:
					var c: Vector2 = a.lerp(b, x / l)
					x += step
					if c.x < 60 or c.y < 60 or c.x > D.W - 60 or c.y > D.H - 60: continue
					if not homes.any(func(h): return (h as Vector2).distance_to(c) < reach): continue
					if not sim.is_explored(c) or block(c) != "": continue
					var ps := paces_saved(D.bridge_crossing(c))
					if ps > top:
						top = ps
						at = c
				carry = x - l
	var out := {}
	if at != Vector2.INF:
		var ap := appraise(D.bridge_crossing(at))
		if ap["worth"]:
			out = ap
			out["pos"] = at
	_cache_best = {"t": sim.time, "out": out}
	return out

## Where the planner would lay a bridge now (Vector2.INF if nowhere repays it).
func best_spot() -> Vector2:
	var b := best()
	return b["pos"] if not b.is_empty() else Vector2.INF

## The plan's price of a bridge (society.gd build_price): the labour it saves a day, as a share
## of the tribe's working day, times labour's value; 0 unless it repays its cost in time.
## `site`: a bridge being built (its own spot), else the best spot.
func price(site: E.Structure = null) -> float:
	var ap: Dictionary = appraise(D.bridge_crossing(site.pos)) if site != null else best()
	if ap.is_empty() or not ap["worth"]: return 0.0
	var day := maxf(1.0, float(sim.living().size()) * float(sim.soc.S["work"]["job_secs"]))
	return float(sim.soc.S["values"]["labour"]) * float(ap["saved_secs"]) / day

## What a game master reads: the bridges that stand, the trips across counted, the best spot
## and what it would save against what it costs.
func summary() -> Dictionary:
	var b := best()
	var out := {"bridges": D.BRIDGES.map(func(f): return {"id": f["id"], "x": snappedf(f["p"].x, 1.0), "y": snappedf(f["p"].y, 1.0)}),
		"trips_across": trips.size(), "cost_secs": snappedf(cost_secs(), 1.0), "best": {}}
	if not b.is_empty():
		out["best"] = {"x": snappedf(b["pos"].x, 1.0), "y": snappedf(b["pos"].y, 1.0), "saved_secs_a_day": snappedf(b["saved_secs"], 0.1), "payback_days": snappedf(b["payback_days"], 0.1)}
	return out
