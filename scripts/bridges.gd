## Bridges: a `bridge` structure across a river is a crossing (data.gd D.BRIDGES, kept in step
## with the built ones by sync()), walked at full speed and open in flood. And where one is
## worth building: the walk it would save, measured from the walks people take (note()).
## Owned by the simulation as `sim.bridges`; config/bridges.json.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")

var C: Dictionary = preload("res://scripts/config.gd").load_cfg("bridges")

var sim
var trips: Array = [] # walks that crossed a river: [from, to, region from, region to, length, time]
var walk := 0.0 # all the walking counted, faded by half every half_days (as of walk_t)
var walk_t := 0.0
var _cache_n := -1 # sim._cache_structs_n when D.BRIDGES was last laid
var _cache_best := {} # best(): {out, t}
var _cache_laid: Array = [] # the [id, pos] D.BRIDGES was last laid from

func _init(s) -> void:
	sim = s

## How much what was counted at time `t` still weighs now.
func _fade(t: float) -> float:
	return pow(0.5, (sim.time - t) / maxf(1.0, float(C["half_days"]) * D.DAY_LEN))

## Lay D.BRIDGES from the bridges that stand (anyone's: a bridge carries whoever comes).
## At a new game, a load, and whenever a building rises or falls (update()).
func sync() -> void:
	_cache_n = sim._cache_structs_n
	var list: Array = []
	for s in sim.structures:
		if s.type == "bridge" and s.built: list.append([s.id, s.pos])
	if list == _cache_laid and D.BRIDGES.size() == list.size(): return
	var changed := list != _cache_laid
	_cache_laid = list
	D.set_bridges(list)
	if changed: # (the trips' walks were measured over the old crossings)
		for t in trips: t[4] = D.route_len(t[0], t[1])
		_cache_best = {}

func update(_dt: float) -> void:
	if _cache_n != sim._cache_structs_n: sync()

## A walk of u's from `from` along `path` (sim.set_dest): counted, and kept as a trip if it
## crosses a river.
func note(u: E.Unit, from: Vector2, path: Array) -> void:
	if path.is_empty(): return
	var l := 0.0
	var p := from
	for q in path:
		l += p.distance_to(q)
		p = q
	walk = walk * _fade(walk_t) + l
	walk_t = sim.time
	if path.size() < 2: return
	var to: Vector2 = path[path.size() - 1]
	var ra := D.region_at(from)
	var rb := D.region_at(to)
	if ra < 0 or rb < 0 or ra == rb: return
	trips.append([from, to, ra, rb, l, sim.time])
	if trips.size() > int(C["trips_kept"]): trips.pop_front()

## Over the trips kept, what a bridge making crossing `c` (D.bridge_crossing) saves: the
## weighed walk saved over all the weighed walking (0..1).
func share_of(c: Dictionary) -> float:
	if c.is_empty() or walk <= 0.0: return 0.0
	var forget: float = float(C["forget_days"]) * D.DAY_LEN
	var saved := 0.0
	var across: float = (c["a"] as Vector2).distance_to(c["b"])
	for t in trips:
		if sim.time - float(t[5]) > forget: continue
		var w := 0.0
		if t[2] == c["ra"] and t[3] == c["rb"]: w = (t[0] as Vector2).distance_to(c["a"]) + across + (c["b"] as Vector2).distance_to(t[1])
		elif t[2] == c["rb"] and t[3] == c["ra"]: w = (t[0] as Vector2).distance_to(c["b"]) + across + (c["a"] as Vector2).distance_to(t[1])
		else: continue
		saved += maxf(0.0, float(t[4]) - w) * _fade(float(t[5]))
	return saved / maxf(1.0, walk * _fade(walk_t))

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

## The best spot for a new bridge and what it would save: {pos, share} ({} if none is worth
## min_share). Worked out at most every `every` seconds.
func best() -> Dictionary:
	if not _cache_best.is_empty() and sim.time - float(_cache_best["t"]) < float(C["every"]):
		return _cache_best["out"]
	var out := {}
	var top := float(C["min_share"])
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
					var sh := share_of(D.bridge_crossing(c))
					if sh > top:
						top = sh
						out = {"pos": c, "share": sh}
				carry = x - l
	_cache_best = {"t": sim.time, "out": out}
	return out

## Where the planner would lay a bridge now (Vector2.INF if nowhere is worth it).
func best_spot() -> Vector2:
	var b := best()
	return b["pos"] if not b.is_empty() else Vector2.INF

## What a game master reads: the bridges that stand, the trips across counted, the best spot.
func summary() -> Dictionary:
	var b := best()
	return {"bridges": D.BRIDGES.map(func(f): return {"id": f["id"], "x": snappedf(f["p"].x, 1.0), "y": snappedf(f["p"].y, 1.0)}),
		"trips_across": trips.size(), "best": {} if b.is_empty() else {"x": snappedf(b["pos"].x, 1.0), "y": snappedf(b["pos"].y, 1.0), "share": snappedf(b["share"], 0.001)}}
