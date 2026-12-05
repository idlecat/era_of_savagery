## Roads: a level for every cell of the foot-wear grid (sim.wear, WEAR_CELL paces). Owned
## by the simulation as `sim.roads`; config/roads.json holds the levels and numbers.
##   0     open ground
##   1     a trail: emerges where people walk again and again (foot wear above emerge_wear),
##         fades after fade_days without enough feet
##   2+    built roads (packed earth, stone): laid out with lay() along a route (over the
##         fords), paid per cell, built cell by cell by workers on a "roadworks" site;
##         they never fade
## People walk faster on them (speed_at()), and they pick their way over the grid by way():
## the least-cost path, worn ground costing less, so a way others have walked draws more feet
## and wears in deeper (config/roads.json routing). The terrain shader paints them from the wear
## texture's red channel (world_view), so a road is part of the ground.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")

var C: Dictionary = preload("res://scripts/config.gd").load_cfg("roads")

var sim
var level := PackedByteArray() # per wear cell
var life := PackedFloat32Array() # a trail's hold on the ground: 1 fresh .. 0 gone
var _t := 0.0

func _init(s) -> void:
	sim = s

func setup() -> void:
	var n: int = sim.wear_w * sim.wear_h
	level.resize(n)
	level.fill(0)
	life.resize(n)
	life.fill(0.0)
	ground = PackedFloat32Array()
	_cache_grid = null

## The levels as configured (index + 1 = level: 1 is the trail).
func defs() -> Array: return C.get("levels", [])
func def_of(lv: int) -> Dictionary: return defs()[lv - 1] if lv >= 1 and lv <= defs().size() else {}
func index_of(id: String) -> int:
	for i in defs().size():
		if defs()[i].get("id", "") == id: return i + 1
	return 0

func cell(p: Vector2) -> int:
	return clampi(int(p.x / sim.WEAR_CELL), 0, sim.wear_w - 1) + clampi(int(p.y / sim.WEAR_CELL), 0, sim.wear_h - 1) * sim.wear_w
func cell_pos(k: int) -> Vector2:
	return Vector2((k % sim.wear_w + 0.5) * sim.WEAR_CELL, (k / sim.wear_w + 0.5) * sim.WEAR_CELL)
func level_at(p: Vector2) -> int: return level[cell(p)] if level.size() > 0 else 0

## How much faster people walk here.
func speed_at(p: Vector2) -> float:
	var lv := level_at(p)
	return float(def_of(lv).get("speed", 1.0)) if lv > 0 else 1.0

## Once a second: trails emerge where feet wear the ground, and fade where they no longer do.
func update(dt: float) -> void:
	_t -= dt
	if _t > 0 or level.size() != sim.wear.size(): return
	_t = 1.0
	var emerge := float(C.get("emerge_wear", 0.5))
	var keep := float(C.get("keep_wear", 0.12))
	var fade := 1.0 / maxf(1.0, float(C.get("fade_days", 4)) * D.DAY_LEN)
	for k in sim.worn_cells(): # (elsewhere the ground is untouched: no trail to make or fade)
		var w: float = sim.wear[k]
		if w >= emerge:
			if level[k] == 0: level[k] = 1
			if level[k] == 1: life[k] = 1.0
		elif level[k] == 1 and w < keep:
			life[k] -= fade
			if life[k] <= 0.0: level[k] = 0
		_reground(k)

## Why roads of level `lv` can't be built now ("" = they can).
func build_block(lv: int) -> String:
	var d := def_of(lv)
	if d.is_empty() or lv < 2: return "Unknown road"
	if not sim.story.holds(d.get("needs", {})):
		var nd: Dictionary = d.get("needs", {})
		if nd.has("invention") and not sim.inv.has(nd["invention"]): return sim.tr("Requires %s") % sim.tr(sim.inv.def(nd["invention"]).get("name", ""))
		if nd.has("tech") and not sim.has_tech(nd["tech"]): return sim.tr("Requires %s") % sim.tr(sim.evo.tech_def(nd["tech"]).get("name", ""))
		return "Not yet"
	return ""

## The best road level the tribe can build now (0 if none).
func best_buildable() -> int:
	var best := 0
	for i in range(2, defs().size() + 1):
		if build_block(i) == "": best = i
	return best

func _pending_levels() -> Dictionary:
	var pending := {}
	for site in sim.structures:
		if site.type != "roadworks": continue
		for cell_level in site.cells:
			var k: int = cell_level[0]
			pending[k] = maxi(int(pending.get(k, 0)), int(cell_level[1]))
	return pending

## The cells a road of level `lv` from a to b would lay (along the route over the fords;
## cells under water and those already as good are left out), in order from a.
func plan(a: Vector2, b: Vector2, lv: int) -> Array:
	var out: Array = []
	var pending := _pending_levels()
	var seen := {}
	var pts: Array = [a] + D.route(a, b)
	for i in pts.size() - 1:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[i + 1]
		var steps := maxi(1, int(p0.distance_to(p1) / (sim.WEAR_CELL * 0.5)))
		for s in steps + 1:
			var p: Vector2 = p0.lerp(p1, float(s) / steps)
			var k := cell(p)
			if seen.has(k): continue
			seen[k] = true
			if D.in_river(cell_pos(k)) or level[k] >= lv or int(pending.get(k, 0)) >= lv: continue
			out.append(k)
	return out.slice(0, int(C.get("max_cells", 160)))

## What laying `cells` at level `lv` costs (cheaper over a trail or road already there).
func cost(cells: Array, lv: int) -> Dictionary:
	var d := def_of(lv)
	var out := {}
	var disc := float(C.get("trail_discount", 0.5))
	for k in cells:
		var f := disc if level[k] >= 1 else 1.0
		for r in d.get("cost", {}): out[r] = out.get(r, 0.0) + float(d["cost"][r]) * f
	for r in out: out[r] = ceili(out[r])
	return out

## Lay out a road of level `lv` (an id or a number) from a to b: paid now, built by
## `helpers` (else the Steward's idle hands). Returns "" or why not. For the Road tool,
## the Steward and a game master.
func lay(a: Vector2, b: Vector2, lv_id, helpers: Array = []) -> String:
	var lv: int = index_of(lv_id) if lv_id is String else int(lv_id)
	var why := build_block(lv)
	if why != "": return why
	var cells := plan(a, b, lv)
	return lay_cells(cells, lv, helpers)

func lay_cells(cells: Array, lv: int, helpers: Array = []) -> String:
	var pending := _pending_levels()
	cells = cells.filter(func(k): return level[k] < lv and int(pending.get(k, 0)) < lv)
	if cells.is_empty(): return "Nothing to build there"
	var c := cost(cells, lv)
	for r in c:
		if sim.stock.get(r, 0.0) < c[r]: return sim.tr("Needs %d %s") % [c[r], sim.tr(r)]
	sim.spend(c)
	var mid: Vector2 = cell_pos(cells[cells.size() / 2])
	var s: E.Structure = sim.add_structure("roadworks", mid, false, "village", true)
	s.paid_cost = c
	s.cells = cells.map(func(k): return [k, lv])
	s.work = float(def_of(lv).get("work", 2.5)) * cells.size()
	for u in helpers: sim.assign_build(u, s)
	sim.add_log(sim.tr("A %s is laid out: %d paces of it.") % [sim.tr(def_of(lv)["name"]), roundi(cells.size() * sim.WEAR_CELL)], "build")
	return ""

## Road works: where the next cell to build is, and the cells finished as work goes on.
func next_cell_pos(s: E.Structure) -> Vector2:
	var per: float = s.work / maxf(1.0, s.cells.size())
	var i := clampi(int(s.progress / per), 0, s.cells.size() - 1)
	return cell_pos(int(s.cells[i][0]))

func progress(s: E.Structure) -> void:
	var per: float = s.work / maxf(1.0, s.cells.size())
	var done := mini(s.cells.size(), int(s.progress / per))
	for i in done:
		var k: int = s.cells[i][0]
		var lv: int = s.cells[i][1]
		if level[k] < lv:
			level[k] = lv
			_reground(k)

# ------------------------------------------------------------------ picking a way
# What a pace across each cell costs a walker, the ground's part (wear, trail, road): saved,
# and changed only once a second (update()) and as a road is built (progress()), so a loaded
# game finds exactly the ways the saved one would have.
var ground := PackedFloat32Array()
# The grid people find their way over: one point per wear cell, deep water closed, each
# weighted by weight_of(). Made at the first way asked for, kept in step as `ground` and the
# buildings change; not saved (made again from them after a load).
var _cache_grid: AStarGrid2D = null
var _cache_bld := PackedByteArray() # (1 for a cell a building stands on)
var _cache_bld_cells := PackedInt32Array() # (those cells)
var _cache_bld_rev := -1
var _cache_ways := {} # (from cell * cells + to cell -> the way's inner points; emptied whenever a weight changes)

func _routing() -> Dictionary: return C.get("routing", {})

## Whether people pick their way by the worn ground (else straight to each waypoint).
func routing_on() -> bool: return bool(_routing().get("on", false)) and sim.wear_w > 0

## The ground's cost of a pace across cell `k` as it is now: `open` on untouched ground,
## falling toward `worn` as feet wear it (a trail or road counts as fully worn), divided by
## the level's speed; in steps of 0.05 (a change too small to matter changes nothing).
func ground_now(k: int) -> float:
	var r := _routing()
	var lv := int(level[k]) if k < level.size() else 0
	var w := 1.0 if lv >= 1 else clampf(float(sim.wear[k]) / maxf(0.01, float(r.get("wear_full", 1.0))), 0.0, 1.0)
	var c := lerpf(float(r.get("open", 2.0)), float(r.get("worn", 1.0)), w)
	c /= float(def_of(lv).get("speed", 1.0)) if lv >= 1 else 1.0
	return snappedf(c, 0.05)

## What a pace across cell `k` costs a walker: its ground, plus `building` where one stands.
func weight_of(k: int) -> float:
	var c: float = ground[k]
	if k < _cache_bld.size() and _cache_bld[k] == 1: c += float(_routing().get("building", 0.0))
	return c

## Weigh every cell afresh (after the routing numbers change: a test, a tool, a game master).
func reweigh_all() -> void:
	ground = PackedFloat32Array()
	_cache_grid = null

func _ground_ready() -> void:
	var n: int = sim.wear_w * sim.wear_h
	if ground.size() == n: return
	ground.resize(n) # (a new game, or a save from before ways were picked)
	for k in n: ground[k] = ground_now(k)

## Cell `k`'s ground as it is now (update(), progress()): true if its cost changed.
func _reground(k: int) -> bool:
	if ground.size() != level.size(): return false
	var c := ground_now(k)
	if c == ground[k]: return false
	ground[k] = c
	if _cache_grid != null: _cache_grid.set_point_weight_scale(Vector2i(k % sim.wear_w, k / sim.wear_w), weight_of(k))
	_cache_ways = {}
	return true

## The cells buildings stand on (structures.json r, from the centre), made again when one is
## added, finished or lost (sim.structures_rev()): walkers go round them, so the ways between
## buildings are where feet wear in streets. Types in routing.walk_over are not in the way.
func _place_buildings() -> void:
	if _cache_bld_rev == sim.structures_rev() and _cache_bld.size() == ground.size(): return
	_cache_bld_rev = sim.structures_rev()
	_cache_ways = {}
	var old := _cache_bld_cells
	_cache_bld_cells = PackedInt32Array()
	if _cache_bld.size() != ground.size():
		_cache_bld.resize(ground.size())
		old = PackedInt32Array()
	_cache_bld.fill(0)
	var over: Array = _routing().get("walk_over", [])
	var cs: float = sim.WEAR_CELL
	for st in sim.structures:
		if not st.built or st.a != st.b or over.has(st.type) or not D.STRUCTURES.has(st.type): continue
		var r: float = sim.struct_r(st)
		for gy in range(maxi(0, int((st.pos.y - r) / cs)), mini(sim.wear_h, int((st.pos.y + r) / cs) + 1)):
			for gx in range(maxi(0, int((st.pos.x - r) / cs)), mini(sim.wear_w, int((st.pos.x + r) / cs) + 1)):
				var k: int = gx + gy * sim.wear_w
				if _cache_bld[k] == 0 and Vector2((gx + 0.5) * cs, (gy + 0.5) * cs).distance_to(st.pos) <= r:
					_cache_bld[k] = 1
					_cache_bld_cells.append(k)
	for k in old: _cache_grid.set_point_weight_scale(Vector2i(k % sim.wear_w, k / sim.wear_w), weight_of(k))
	for k in _cache_bld_cells: _cache_grid.set_point_weight_scale(Vector2i(k % sim.wear_w, k / sim.wear_w), weight_of(k))

func _grid() -> AStarGrid2D:
	_ground_ready()
	var n: int = ground.size()
	if _cache_grid != null: return _cache_grid
	var g := AStarGrid2D.new()
	g.region = Rect2i(0, 0, sim.wear_w, sim.wear_h)
	g.cell_size = Vector2(1, 1)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES # (never between two closed cells)
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	g.update()
	_cache_bld = PackedByteArray()
	_cache_bld_cells = PackedInt32Array()
	_cache_grid = g
	for k in n:
		var at := Vector2i(k % sim.wear_w, k / sim.wear_w)
		if D.in_river(cell_pos(k)): g.set_point_solid(at, true)
		g.set_point_weight_scale(at, ground[k])
	_cache_bld_rev = -1
	_place_buildings()
	return g

## The waypoints of a walk from `from` to `to` on one stretch of land (ends with `to`): the
## least-cost way over the wear grid, straightened where a straight line costs no more, so
## the walker keeps to worn ground where it saves them the walk. [to] for a short trip, a way
## across water, or with routing off. sim.set_dest() asks it for each leg of D.route().
func way(from: Vector2, to: Vector2) -> Array:
	if not routing_on() or from.distance_to(to) < float(_routing().get("min_len", 90)): return [to]
	var g := _grid()
	_place_buildings()
	var fc := cell(from)
	var tc := cell(to)
	if fc == tc: return [to]
	var key := fc * ground.size() + tc
	var mid = _cache_ways.get(key)
	if mid == null:
		if _cache_ways.size() > 4000: _cache_ways = {}
		mid = _find(g, from, to, fc, tc)
		_cache_ways[key] = mid
	return mid + [to]

## The inner points of the way from cell fc to tc ([] = straight there).
func _find(g: AStarGrid2D, from: Vector2, to: Vector2, fc: int, tc: int) -> Array:
	var a := Vector2i(fc % sim.wear_w, fc / sim.wear_w)
	var b := Vector2i(tc % sim.wear_w, tc / sim.wear_w)
	var sa := g.is_point_solid(a)
	var sb := g.is_point_solid(b)
	if sa: g.set_point_solid(a, false) # (standing on a bank cell: step off it)
	if sb: g.set_point_solid(b, false)
	var ids := g.get_id_path(a, b)
	if sa: g.set_point_solid(a, true)
	if sb: g.set_point_solid(b, true)
	if ids.size() < 3: return []
	var pts: Array = [from]
	for i in range(1, ids.size() - 1):
		pts.append(Vector2((ids[i].x + 0.5) * sim.WEAR_CELL, (ids[i].y + 0.5) * sim.WEAR_CELL))
	pts.append(to)
	return _straighten(pts)

## What walking straight from p to q costs (INF across deep water).
func _line_cost(p: Vector2, q: Vector2) -> float:
	var d := p.distance_to(q)
	var steps := maxi(1, ceili(d / (sim.WEAR_CELL * 0.5)))
	var seg := d / steps
	var sum := 0.0
	for s in steps:
		var x := p.lerp(q, (s + 0.5) / steps)
		var k := cell(x)
		if _cache_grid.is_point_solid(Vector2i(k % sim.wear_w, k / sim.wear_w)) and D.in_river(x): return INF
		sum += weight_of(k) * seg
	return sum

## The grid's way (from, cell centres.., to) pulled straight wherever a straight line costs no
## more than the way it replaces: the inner points left ([] = straight from start to end).
func _straighten(pts: Array) -> Array:
	var n := pts.size() - 1
	var acc := PackedFloat32Array([0.0]) # (the cost of the grid's way to each point)
	for i in n: acc.append(acc[i] + _line_cost(pts[i], pts[i + 1]))
	var ok := func(i: int, j: int) -> bool: return _line_cost(pts[i], pts[j]) <= (acc[j] - acc[i]) * 1.01 + 0.5
	var out: Array = []
	var i := 0
	while i < n:
		var j := n
		if not ok.call(i, j): # (the farthest point still in a straight line: gallop, then halve)
			var good := i + 1
			var step := 2
			var bad := n
			while good + step < n and ok.call(i, good + step):
				good += step
				step *= 2
			bad = mini(n, good + step)
			while bad - good > 1:
				var m := (good + bad) / 2
				if ok.call(i, m): good = m
				else: bad = m
			j = good
		if j < n: out.append(pts[j])
		i = j
	return out

## The share of the foot traffic on the trails within `reach` of `at` (their wear) that
## does not yet walk on road of level `lv` or better: what one more road could still save
## (society.gd build_price). 1 with no trails. Kept ten seconds: it reads every wear cell.
var _cache_unpaved_t := -100.0
var _cache_unpaved := {}
func unpaved_share(at: Vector2, reach: float, lv: int) -> float:
	if absf(sim.time - _cache_unpaved_t) > 10.0:
		_cache_unpaved = {}
		_cache_unpaved_t = sim.time
	if _cache_unpaved.has(lv): return float(_cache_unpaved[lv])
	var all := 0.0
	var paved := 0.0
	var r2 := reach * reach
	for k in level.size():
		if level[k] < 1: continue
		if cell_pos(k).distance_squared_to(at) > r2: continue
		all += float(sim.wear[k])
		if level[k] >= lv: paved += float(sim.wear[k])
	var out := 1.0 - paved / all if all > 0.0 else 1.0
	_cache_unpaved[lv] = out
	return out

## The busiest trails near `at` (most foot wear first), for the Steward to upgrade.
func busiest_trails(at: Vector2, reach: float, n: int, below: int) -> Array:
	var cand: Array = []
	for k in level.size():
		if level[k] < 1 or level[k] >= below: continue
		var p := cell_pos(k)
		if p.distance_to(at) > reach or D.in_river(p): continue
		cand.append([sim.wear[k], k])
	cand.sort_custom(func(x, y): return x[0] > y[0])
	var ks: Array = cand.slice(0, n).map(func(e): return e[1])
	ks.sort_custom(func(x, y): return cell_pos(x).distance_to(at) < cell_pos(y).distance_to(at))
	return ks

## For a game master: how much of each level there is.
## How much of the way from `a` to `b` (the route people walk, over the fords) is road of
## level `min_lv` or better: 0..1. River crossings count as on the road (no road is laid in
## the water). The victory paths' "roads_linked" and a game master read it.
func share_paved(a: Vector2, b: Vector2, min_lv: int = 2) -> float:
	if level.is_empty(): return 0.0
	var pts: Array = [a] + D.route(a, b)
	var on := 0
	var all := 0
	for i in pts.size() - 1:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[i + 1]
		var steps := maxi(1, int(p0.distance_to(p1) / (sim.WEAR_CELL * 0.5)))
		for s in steps + 1:
			var p: Vector2 = p0.lerp(p1, float(s) / steps)
			all += 1
			if D.in_river(p) or level_at(p) >= min_lv: on += 1
	return float(on) / maxf(1.0, float(all))

## Our settlements joined to the village by road (share_paved() at least `share`, of level
## `lv_id`): [joined, of the others].
func linked(share: float, lv_id := "packed") -> Array:
	var lv := maxi(1, index_of(lv_id))
	var others: Array = sim.settlements().filter(func(p): return p != D.VILLAGE)
	var n := others.filter(func(p): return share_paved(D.VILLAGE, p, lv) >= share).size()
	return [n, others.size()]

func summary() -> Dictionary:
	var counts := {}
	for k in level.size():
		if level[k] > 0:
			var id: String = def_of(level[k]).get("id", str(level[k]))
			counts[id] = counts.get(id, 0) + 1
	return {"cells": counts, "cell_paces": sim.WEAR_CELL, "can_build": def_of(best_buildable()).get("id", "")}
