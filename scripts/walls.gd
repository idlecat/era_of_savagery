extends RefCounted
## Walls of any shape (rules.json `walls`): a wall is a chain of straight pieces, each its own
## building (E.Structure with `a`, `b` its ends, `size` its length, `gate`, `hp`), laid out as
## the player drags lines (place_line), round a settlement's buildings by the Steward and the
## clans (around), or as a ring (ring). A built piece blocks everyone (step_move asks crossing()
## and leg()): only a gate opens, for its owner's people and peaceful visitors (gate_open).
## Whoever has no way through stands at the wall: raiders and war parties hack it down
## (breach), beasts and the peaceful give up. Inside our walls is where every way out crosses
## one (inside_def). The pieces' geometry is cached and rebuilt when the buildings change.

const E = preload("res://scripts/entities.gd")
const D = preload("res://scripts/data.gd")

var sim
var C: Dictionary # rules.json walls (read-only)
var repair_t := 0.0

const CELL := 96.0

func _init(s) -> void:
	sim = s
	C = sim.RULES["walls"]

# ------------------------------------------------------------------ geometry
## Whether a structure type is a wall (structures.json "wall").
static func is_wall_type(type: String) -> bool:
	return D.STRUCTURES.has(type) and D.STRUCTURES[type].get("wall", false)

static func is_wall(s) -> bool:
	return s != null and is_wall_type(s.type)

## The distance from p to the segment a-b.
static func seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

## Whether segments p1-p2 and q1-q2 cross (touching at an end counts).
static func cross(p1: Vector2, p2: Vector2, q1: Vector2, q2: Vector2) -> bool:
	return Geometry2D.segment_intersects_segment(p1, p2, q1, q2) != null

## The distance from p to the wall piece s.
func dist(s: E.Structure, p: Vector2) -> float:
	return seg_dist(p, s.a, s.b)

# ------------------------------------------------------------------ the pieces, cached
var _cache_rev := -1 # sim.structures_rev() when the pieces were last listed
var _cache_sig := -1 # what the walls were then (their pieces, built, gates): the rest is rebuilt only when it changes
var _cache_all: Array = [] # every wall piece standing (built or not), ours and the clans'
var _cache_grid := {} # cell -> pieces near it (built ones, which block)
var _cache_inside := {} # cell key -> inside_def there (ours)
var _cache_gates: Array = [] # built gates
var _cache_graph := {} # {nodes, edges (seen past every wall, gates shut), gate_of: node -> [other node, gate]}
var _cache_goal := {} # "cls|x,y" -> {d: each node's way to that goal, next: the node after it (-1: the goal)}
const NONE: Array = []

func _fresh() -> void:
	var rev: int = sim.structures_rev()
	if rev == _cache_rev: return
	_cache_rev = rev
	var all: Array = []
	var sig := 17
	for s in sim.structures:
		if not is_wall(s) or s.a == s.b: continue
		all.append(s)
		sig = hash([sig, s.id, s.built, s.gate, s.owner])
	_cache_all = all
	if sig == _cache_sig: return # (another building changed: the walls are as they were)
	_cache_sig = sig
	_cache_grid = {}
	_cache_graph = {}
	_cache_goal = {}
	_cache_inside = {}
	_cache_gates = []
	for s in all:
		if not s.built: continue
		if s.gate: _cache_gates.append(s)
		var r := float(C["thick"])
		var lo := Vector2(minf(s.a.x, s.b.x) - r, minf(s.a.y, s.b.y) - r)
		var hi := Vector2(maxf(s.a.x, s.b.x) + r, maxf(s.a.y, s.b.y) + r)
		for cx in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
			for cy in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
				var k := Vector2i(cx, cy)
				if _cache_grid.has(k): _cache_grid[k].append(s)
				else: _cache_grid[k] = [s]

## Every wall piece (built or a site), ours and the clans'.
func pieces() -> Array:
	_fresh()
	return _cache_all

## Whether any wall stands that could block someone (cheap: most of a game has none).
func active() -> bool:
	_fresh()
	return not _cache_grid.is_empty()

## The built pieces within r of p.
func near(p: Vector2, r: float) -> Array:
	_fresh()
	var out: Array = []
	var seen := {}
	for cx in range(floori((p.x - r) / CELL), floori((p.x + r) / CELL) + 1):
		for cy in range(floori((p.y - r) / CELL), floori((p.y + r) / CELL) + 1):
			for s in _cache_grid.get(Vector2i(cx, cy), NONE):
				if not seen.has(s.id) and dist(s, p) < r:
					seen[s.id] = true
					out.append(s)
	return out

# ------------------------------------------------------------------ who may pass
## The class of mover e for gates: "ours", "visit" (our envoys and traders: rival gates open
## too), "clan:<id>" (a clan's own people), "trade:<id>" (a clan's traders: our gates open
## too) or "wild" (beasts, deer: no gate opens).
func class_of(e) -> String:
	if e is E.Unit: return "visit" if e.role in ["envoy", "trader"] else "ours"
	if e is E.Predator and e.clan != "": return ("trade:" if e.kind == "trader" else "clan:") + e.clan
	return "wild"

## What a wall piece is to someone coming at it: "breach" (fallen, a gap to walk through),
## "gate", or "wall".
func state_of(s: E.Structure) -> String:
	if s.breached and not s.built: return "breach"
	return "gate" if s.gate else "wall"

## Whether the gate s opens for movers of class cls.
func gate_open_cls(s: E.Structure, cls: String) -> bool:
	if not s.gate: return false
	var ours: bool = sim.ours(s)
	if cls == "ours": return ours
	if cls == "visit": return true
	if cls == "wild": return false
	var clan := cls.get_slice(":", 1)
	if s.owner == "rival:" + clan: return true
	return ours and cls.begins_with("trade:")

func gate_open(s: E.Structure, e) -> bool:
	return gate_open_cls(s, class_of(e))

## Whether the piece s stops movers of class cls (a built piece that isn't a gate open to them).
func blocks_cls(s: E.Structure, cls: String) -> bool:
	return s.built and not gate_open_cls(s, cls)

## The built piece the move p-q crosses for class cls (null if none): the nearest to p, or
## (`first` false) any one, which is quicker. The grid cells along the line are walked one by
## one. A mover standing on a wall's line (a builder) may step off it; pieces meet at their
## ends, so nobody squeezes through a joint.
func _hit(p: Vector2, q: Vector2, cls: String, nearest: bool) -> E.Structure:
	var best: E.Structure = null
	var bd := INF
	var d := q - p
	var cx := floori(p.x / CELL)
	var cy := floori(p.y / CELL)
	var ex := floori(q.x / CELL)
	var ey := floori(q.y / CELL)
	var sx := 1 if d.x > 0.0 else -1
	var sy := 1 if d.y > 0.0 else -1
	var tdx := CELL / absf(d.x) if d.x != 0.0 else INF
	var tdy := CELL / absf(d.y) if d.y != 0.0 else INF
	var tmx := ((cx + (1 if d.x > 0.0 else 0)) * CELL - p.x) / d.x if d.x != 0.0 else INF
	var tmy := ((cy + (1 if d.y > 0.0 else 0)) * CELL - p.y) / d.y if d.y != 0.0 else INF
	var len := d.length()
	for guard in 100000:
		for s in _cache_grid.get(Vector2i(cx, cy), NONE):
			if not blocks_cls(s, cls): continue
			var dir: Vector2 = (s.b - s.a).normalized() * 2.0
			var a: Vector2 = s.a - dir
			var b: Vector2 = s.b + dir
			if seg_dist(p, a, b) < 1.0: continue # (on the line: free to step off)
			var hit = Geometry2D.segment_intersects_segment(p, q, a, b)
			if hit == null: continue
			if not nearest: return s
			var hd: float = p.distance_to(hit)
			if hd < bd:
				bd = hd
				best = s
		if cx == ex and cy == ey: break
		if best != null and minf(tmx, tmy) * len > bd + CELL: break # (the cells further on are beyond the nearest hit)
		if tmx < tmy:
			tmx += tdx
			cx += sx
		else:
			tmy += tdy
			cy += sy
	return best

## The first built piece the move p-q would cross for class cls (null if none).
func crossing_cls(p: Vector2, q: Vector2, cls: String) -> E.Structure:
	if not active(): return null
	return _hit(p, q, cls, true)

func crossing(p: Vector2, q: Vector2, e) -> E.Structure:
	return crossing_cls(p, q, class_of(e))

## Whether a wall stands between p and q for class cls (any piece: quicker than crossing_cls).
func blocked_cls(p: Vector2, q: Vector2, cls: String) -> bool:
	return active() and _hit(p, q, cls, false) != null

# ------------------------------------------------------------------ routing round walls
## The way graph: points beside every wall end and corner, both sides of each gate, joined
## where nothing of a wall lies between them (with every gate shut: a gate's two sides are
## joined for the classes it opens to, at search time). Rebuilt only when the walls change.
func _graph() -> Dictionary:
	if not _cache_graph.is_empty(): return _cache_graph
	var clear := float(C["thick"]) + 8.0
	var ends := {} # rounded point -> [the directions of the pieces leaving it]
	for s in _cache_all:
		if not s.built: continue
		for pair in [[s.a, s.b], [s.b, s.a]]:
			var k := Vector2i(roundi(pair[0].x), roundi(pair[0].y))
			if not ends.has(k): ends[k] = {"p": pair[0], "dirs": []}
			ends[k]["dirs"].append((pair[1] - pair[0]).normalized())
	var nodes: Array = []
	for k in ends:
		var v: Vector2 = ends[k]["p"]
		var dirs: Array = ends[k]["dirs"]
		if dirs.size() == 1: # a wall's free end: round it
			var d: Vector2 = dirs[0]
			for o in [-d, -d + d.orthogonal(), -d - d.orthogonal(), d.orthogonal(), -d.orthogonal()]: nodes.append(v + o.normalized() * clear)
		elif dirs.size() == 2 and (dirs[0] as Vector2).dot(dirs[1]) < -0.995: continue # (a straight joint: nothing to go round)
		else: # a corner: both sides of it
			var sum := Vector2.ZERO
			for d in dirs: sum += d
			var bis: Vector2 = sum.normalized() if sum.length() > 0.1 else (dirs[0] as Vector2).orthogonal()
			nodes.append(v + bis * clear * 1.4)
			nodes.append(v - bis * clear * 1.4)
	var gate_of := {}
	for g in _cache_gates:
		var mid: Vector2 = (g.a + g.b) * 0.5
		var nrm: Vector2 = (g.b - g.a).normalized().orthogonal()
		var i := nodes.size()
		gate_of[i] = [i + 1, g]
		gate_of[i + 1] = [i, g]
		nodes.append(mid + nrm * clear)
		nodes.append(mid - nrm * clear)
	nodes = nodes.map(func(p): return Vector2(clampf(p.x, 5, D.W - 5), clampf(p.y, 5, D.H - 5)))
	var edges: Array = []
	for i in nodes.size(): edges.append([])
	for i in nodes.size():
		for j in range(i + 1, nodes.size()):
			if _hit(nodes[i], nodes[j], "wild", false) == null: # (no gate counts here: gates are their own edges)
				var d: float = nodes[i].distance_to(nodes[j])
				edges[i].append([j, d])
				edges[j].append([i, d])
	_cache_graph = {"nodes": nodes, "edges": edges, "gate_of": gate_of}
	return _cache_graph

## Every graph point's way to the goal `to` for class cls (a search from the goal, kept for
## the next who walk there): {d: its length, next: the point after it, -1 the goal itself}.
func _toward(to: Vector2, cls: String) -> Dictionary:
	var key := "%s|%d,%d" % [cls, roundi(to.x), roundi(to.y)]
	if _cache_goal.has(key): return _cache_goal[key]
	var g := _graph()
	var nodes: Array = g["nodes"]
	var edges: Array = g["edges"]
	var gate_of: Dictionary = g["gate_of"]
	var n := nodes.size()
	var d: Array = []
	var nxt: Array = []
	d.resize(n)
	nxt.resize(n)
	d.fill(INF)
	nxt.fill(-2)
	var heap: Array = [] # [dist, node] pairs, a binary heap
	for i in n:
		if _hit(nodes[i], to, cls, false) == null:
			d[i] = nodes[i].distance_to(to)
			nxt[i] = -1
			_push(heap, [d[i], i])
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var u: int = top[1]
		if top[0] > d[u]: continue
		var adj: Array = edges[u]
		if gate_of.has(u) and gate_open_cls(gate_of[u][1], cls): adj = adj + [[gate_of[u][0], nodes[u].distance_to(nodes[gate_of[u][0]])]]
		for ed in adj:
			var v: int = ed[0]
			var nd: float = d[u] + float(ed[1])
			if nd < d[v]:
				d[v] = nd
				nxt[v] = u
				_push(heap, [nd, v])
	if _cache_goal.size() > 400: _cache_goal = {} # (goals come and go: keep the recent ones)
	var out := {"d": d, "next": nxt}
	_cache_goal[key] = out
	return out

static func _push(h: Array, x: Array) -> void:
	h.append(x)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if h[p][0] <= h[i][0]: break
		var t = h[p]
		h[p] = h[i]
		h[i] = t
		i = p

static func _pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if h.is_empty(): return top
	h[0] = last
	var i := 0
	var n := h.size()
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < n and h[l][0] < h[m][0]: m = l
		if r < n and h[r][0] < h[m][0]: m = r
		if m == i: break
		var t = h[m]
		h[m] = h[i]
		h[i] = t
		i = m
	return top

## The way from `from` to `to` for class cls round the walls: {"path": the points to walk
## through, ending at `to`} or, when no way is open, {"path": [], "blocked": the first piece
## in the way}. Of the graph points `from` can see, the one whose way is shortest in all is
## taken: they are tried shortest first, so the first seen is the best.
func route_cls(from: Vector2, to: Vector2, cls: String) -> Dictionary:
	if not active() or _hit(from, to, cls, false) == null: return {"path": [to]}
	var tw := _toward(to, cls)
	var dd: Array = tw["d"]
	var nxt: Array = tw["next"]
	var nodes: Array = _graph()["nodes"]
	var tried := {}
	while true:
		var best := -1
		var bk := INF
		for i in nodes.size():
			if dd[i] == INF or tried.has(i): continue
			var k: float = from.distance_to(nodes[i]) + float(dd[i])
			if k < bk:
				bk = k
				best = i
		if best < 0: break
		tried[best] = true
		if _hit(from, nodes[best], cls, false) != null: continue
		var out: Array = []
		var c := best
		while c >= 0:
			out.append(nodes[c])
			c = nxt[c]
		out.append(to)
		return {"path": out}
	return {"path": [], "blocked": _hit(from, to, cls, true)}

func route(e, from: Vector2, to: Vector2) -> Dictionary:
	return route_cls(from, to, class_of(e))

## Whether someone of class cls at `from` can walk to `to` (round walls, through gates open to them).
func reachable_cls(from: Vector2, to: Vector2, cls: String) -> bool:
	if not active(): return true
	return not route_cls(from, to, cls)["path"].is_empty()

## The next point mover e heads for on its way to waypoint wp: wp itself, a point of its way
## round a wall, or null when no way is open (it stands at the wall: at_wall()).
func leg(e, wp: Vector2, dt: float):
	if not active():
		e.detour = []
		return wp
	if e.detour_to.distance_to(wp) > 30.0 or sim.time - e.detour_t > float(C["reroute"]):
		var r := route(e, e.pos, wp)
		e.detour_to = wp
		e.detour_t = sim.time
		e.detour = r["path"].slice(0, r["path"].size() - 1)
		e.siege_id = r["blocked"].id if r.has("blocked") else -1
	if e.siege_id >= 0: return at_wall(e, dt)
	if e.detour.is_empty(): return wp
	if e.pos.distance_to(e.detour[0]) < 3.0:
		e.detour.pop_front()
		return wp if e.detour.is_empty() else e.detour[0]
	return e.detour[0]

## A step of e would have crossed a wall: look for the way again next step.
func stuck(e) -> void:
	e.detour_t = -1e9

## Mover e has no way through the wall piece siege_id: it walks up to it, then a raider or
## a war party hacks at it (breach() when it falls), and anyone else waits a while and gives
## up (give_up()). Returns where to walk, or null to stand.
func at_wall(e, dt: float):
	var s: E.Structure = sim.struct_by_id(e.siege_id)
	if s == null or not s.built:
		e.siege_id = -1
		e.detour_t = -1e9
		return null
	var clear := float(C["thick"]) + 4.0
	var on: Vector2 = Geometry2D.get_closest_point_to_segment(e.pos, s.a, s.b)
	var side: Vector2 = (e.pos - on).normalized() if e.pos.distance_to(on) > 0.5 else (s.b - s.a).normalized().orthogonal()
	var stand: Vector2 = on + side * clear
	if e.pos.distance_to(stand) > 6.0 and crossing(e.pos, stand, e) == null: return stand
	if hostile(e, s):
		e.wall_wait = 0.0
		e.wall_cd -= dt
		if e.wall_cd <= 0.0:
			e.wall_cd = float(C["siege"]["cd"])
			var atk: float = (sim.unit_atk(e) if e is E.Unit else e.atk) * float(C["siege"]["mult"])
			s.hp -= atk
			if e is E.Unit: e.doing = "fight"
			if s.hp <= 0.0: breach(s, e)
		return null
	e.wall_wait += dt
	if e.wall_wait >= float(C["give_up"]):
		e.wall_wait = 0.0
		give_up(e)
	return null

## Whether mover e, shut out by the piece s, breaks it down: a clan's war band at our walls,
## our people sent to fight at a clan's.
func hostile(e, s: E.Structure) -> bool:
	if sim.ours(s): return e is E.Predator and e.clan != "" and e.kind == "warrior"
	if not (e is E.Unit): return false
	if e.job.get("type", "") == "attack": return true
	if e.role == "contract":
		var c = sim.contracts.by_id(e.contract_id)
		return c != null and c.kind == "war"
	return false

## Someone with no way through gives up: a beast or a clan's hunter goes elsewhere, one of
## ours drops the errand (the Steward finds them other work).
func give_up(e) -> void:
	e.siege_id = -1
	e.detour = []
	e.detour_t = -1e9
	e.path = []
	if e is E.Predator:
		if e.clan == "": e.fleeing = true
		else:
			e.goal = null
			e.raid = false
		return
	sim.popup(e.pos + Vector2(0, -30), sim.tr(C["give_up_say"]), Color("#ffd0a0"))
	sim.set_job(e, {})

## The piece s falls (hacked down by `by`): it stands as a gap, a site to be rebuilt (ours:
## repaired when the stores can pay, repairs(); a clan's: when its village grows, rivals.develop).
func breach(s: E.Structure, by = null) -> void:
	s.built = false
	s.progress = 0.0
	s.hp = 0.0
	s.paid = false
	s.breached = true
	sim.buildings_changed()
	var name: String = sim.tr(D.STRUCTURES[s.type]["name"])
	if sim.ours(s):
		sim.alert(sim.tr(C["breach_ours"]) % name, (s.a + s.b) * 0.5, "danger")
	elif sim.is_explored(s.pos):
		sim.add_log(sim.tr(C["breach_theirs"]) % name, "combat", [by] if by is E.Unit else [])

## Every walls.repair_every s: a breach in our walls is paid for again (repair_cost of its
## price) when the stores can, and the builders put it back up.
func repairs(dt: float) -> void:
	repair_t -= dt
	if repair_t > 0: return
	repair_t = float(C["repair_every"])
	for s in pieces():
		if s.built or s.paid or not s.breached or not sim.ours(s): continue
		var pc: Dictionary = sim.place_cost(s.type, s.size)
		var cost := {"wood": ceili(pc["wood"] * float(C["repair_cost"])), "stone": ceili(pc["stone"] * float(C["repair_cost"]))}
		if sim.spend(cost):
			s.paid = true
			s.paid_cost = cost

## A piece finished (built or rebuilt): whole again.
func on_built(s: E.Structure) -> void:
	if not is_wall(s): return
	s.max_hp = float(D.STRUCTURES[s.type].get("hp", 300)) * (float(C["gate"]["hp"]) if s.gate else 1.0)
	s.hp = s.max_hp
	s.breached = false

# ------------------------------------------------------------------ inside
## The DEF our walls give at p: the weakest of the walls round it when every way out (rays
## in walls.rays directions) crosses one of ours that stands; 0 outside.
func inside_def(p: Vector2) -> float:
	if not active(): return 0.0
	var k := Vector2i(floori(p.x / 32.0), floori(p.y / 32.0))
	if _cache_inside.has(k): return _cache_inside[k]
	var q := Vector2(k) * 32.0 + Vector2(16, 16)
	var weakest := INF
	var n := int(C["rays"])
	for i in n:
		var to: Vector2 = q + Vector2.from_angle(TAU * i / n) * float(C["ray_len"])
		var best := 0.0
		for s in _ray(q, to):
			if not sim.ours(s) or not s.built: continue
			if Geometry2D.segment_intersects_segment(q, to, s.a, s.b) != null:
				best = maxf(best, float(D.STRUCTURES[s.type].get("inside_def", 0)))
		weakest = minf(weakest, best)
		if weakest <= 0.0: break
	var v := 0.0 if weakest == INF else weakest
	_cache_inside[k] = v
	return v

## The built pieces in the grid cells along p-q, cell by cell (some twice).
func _ray(p: Vector2, q: Vector2) -> Array:
	var out: Array = []
	var d := q - p
	var cx := floori(p.x / CELL)
	var cy := floori(p.y / CELL)
	var ex := floori(q.x / CELL)
	var ey := floori(q.y / CELL)
	var sx := 1 if d.x > 0.0 else -1
	var sy := 1 if d.y > 0.0 else -1
	var tdx := CELL / absf(d.x) if d.x != 0.0 else INF
	var tdy := CELL / absf(d.y) if d.y != 0.0 else INF
	var tmx := ((cx + (1 if d.x > 0.0 else 0)) * CELL - p.x) / d.x if d.x != 0.0 else INF
	var tmy := ((cy + (1 if d.y > 0.0 else 0)) * CELL - p.y) / d.y if d.y != 0.0 else INF
	for guard in 100000:
		out.append_array(_cache_grid.get(Vector2i(cx, cy), NONE))
		if cx == ex and cy == ey: break
		if tmx < tmy:
			tmx += tdx
			cx += sx
		else:
			tmy += tdy
			cy += sy
	return out

# ------------------------------------------------------------------ laying out
## What a wall of `type` and this length costs ({wood, stone, work}), gates aside.
func cost_of(type: String, length: float) -> Dictionary:
	var sd: Dictionary = D.STRUCTURES[type]
	var k := length / float(C["cost_len"])
	return {"wood": ceili(float(sd["wood"]) * k), "stone": ceili(float(sd.get("stone", 0)) * k), "work": float(sd["work"]) * k}

## The points a line from a to b is cut into: pieces no longer than walls.piece (the tool shows them).
func cut_line(a: Vector2, b: Vector2) -> Array:
	var n := maxi(1, ceili(a.distance_to(b) / float(C["piece"])))
	var out: Array = []
	for i in n + 1: out.append(a.lerp(b, float(i) / n))
	return out

func _wet_piece(a: Vector2, b: Vector2) -> bool:
	return D.is_water((a + b) * 0.5) or D.is_water(a) or D.is_water(b)

## Lay out a wall of `type` along `pts` (closed: back to the first), cut into pieces; the
## pieces nearest each of `gates` (points) are gates. Pieces over water are left out (the
## river is wall enough). `built`: standing at once (a clan's, a scenario's); else sites,
## `paid` or not. Returns the pieces.
func lay(type: String, pts: Array, closed: bool, owner := "village", built := false, paid := true, gates: Array = []) -> Array:
	var out: Array = []
	var m := pts.size()
	var segs := m if closed else m - 1
	for i in segs:
		var cut := cut_line(pts[i], pts[(i + 1) % m])
		for k in cut.size() - 1:
			var a: Vector2 = cut[k]
			var b: Vector2 = cut[k + 1]
			if _wet_piece(a, b): continue
			out.append(_piece(type, a, b, owner, built, paid))
	for gp in gates:
		var best: E.Structure = null
		for s in out:
			if not s.gate and (best == null or ((s.a + s.b) * 0.5).distance_to(gp) < ((best.a + best.b) * 0.5).distance_to(gp)): best = s
		if best: set_gate(best, true)
	sim.buildings_changed()
	return out

func _piece(type: String, a: Vector2, b: Vector2, owner: String, built: bool, paid: bool) -> E.Structure:
	var s: E.Structure = sim.add_structure(type, (a + b) * 0.5, built, owner, paid)
	s.a = a
	s.b = b
	s.size = a.distance_to(b)
	s.work = cost_of(type, s.size)["work"]
	if built: s.progress = s.work
	s.max_hp = float(D.STRUCTURES[type].get("hp", 300))
	s.hp = s.max_hp if built else 0.0
	return s

## Make the piece s a gate (or a plain piece again). For the player and a game master: see make_gate().
func set_gate(s: E.Structure, on: bool) -> void:
	s.gate = on
	s.max_hp = float(D.STRUCTURES[s.type].get("hp", 300)) * (float(C["gate"]["hp"]) if on else 1.0)
	s.hp = minf(s.hp, s.max_hp) if s.built else 0.0
	sim.buildings_changed()

## Our piece `id` becomes a gate (its price: walls.gate) or a plain piece again. Returns "" or why not.
func make_gate(id: int, on := true) -> String:
	var s: E.Structure = sim.struct_by_id(id)
	if s == null or not is_wall(s) or not sim.ours(s): return "No such wall"
	if s.gate == on: return "It is a gate already" if on else "It is no gate"
	if on and not sim.spend({"wood": int(C["gate"]["wood"]), "stone": int(C["gate"].get("stone", 0))}): return "Not enough wood"
	set_gate(s, on)
	sim.add_log(sim.tr(C["gate_log"] if on else C["ungate_log"]) % sim.tr(D.STRUCTURES[s.type]["name"]), "build")
	return ""

## A wall's end near p (within walls.snap): where a new line joins it, so shapes close. Else p.
func snap(p: Vector2) -> Vector2:
	var best := p
	var bd := float(C["snap"])
	for s in pieces():
		if not sim.ours(s): continue
		for q in [s.a, s.b]:
			if q.distance_to(p) < bd:
				bd = q.distance_to(p)
				best = q
	return best

## Why our wall of `type` can't be laid from a to b ("" if it can): long enough, not through
## the river or a building, the stores can pay it.
func line_block(type: String, a: Vector2, b: Vector2) -> String:
	if not is_wall_type(type): return "No such wall"
	var why: String = sim.struct_block(type)
	if why != "": return why
	var length := a.distance_to(b)
	if length < float(C["min_len"]): return "Too short"
	if length > float(C["max_len"]): return "Too long"
	for p in [a, b]:
		if p.x < 10 or p.y < 10 or p.x > D.W - 10 or p.y > D.H - 10: return "Off the map"
	var n := ceili(length / 20.0)
	for i in n + 1:
		if D.is_water(a.lerp(b, float(i) / n)): return "Too close to the river"
	var thick := float(C["thick"])
	for o in sim.structures:
		if o.type == "roadworks" or not sim.ours(o) and o.owner.begins_with("rival:") and o.pos.distance_to(a) > 2000: continue
		if is_wall(o):
			if o.a == o.b: continue
			if cross(a, b, o.a, o.b) and not (o.a.distance_to(a) < 1 or o.b.distance_to(a) < 1 or o.a.distance_to(b) < 1 or o.b.distance_to(b) < 1): return "Crosses another wall"
			continue
		if seg_dist(o.pos, a, b) < sim.struct_r(o) + thick - 4.0: return "Through a building"
	var c := cost_of(type, length)
	if sim.stock["wood"] < c["wood"]: return "Not enough wood"
	if sim.stock["stone"] < c["stone"]: return "Not enough stone"
	return ""

## The player's (and a game master's) wall: a straight line of `type` from a to b, paid now
## and laid out as sites for the builders. Returns its pieces ([] if it can't be laid: line_block).
func place_line(type: String, a: Vector2, b: Vector2) -> Array:
	if line_block(type, a, b) != "": return []
	var c := cost_of(type, a.distance_to(b))
	if not sim.spend({"wood": c["wood"], "stone": c["stone"]}): return []
	var out := lay(type, [a, b], false, "village", false, true)
	record_payment(out, c)
	for s in out: sim.rivals.on_structure_placed(s)
	sim.add_log(sim.tr("Construction site laid out: %s.") % sim.tr(D.STRUCTURES[type]["name"]), "build")
	return out

## Allocate the single rounded line price across its pieces.
func record_payment(parts: Array, price: Dictionary) -> void:
	var total := 0.0
	for p in parts: total += p.size
	if total <= 0.0: return
	var length := 0.0
	var previous := {"wood": 0, "stone": 0}
	for p in parts:
		length += p.size
		for res in previous:
			var cumulative := roundi(float(price[res]) * length / total)
			p.paid_cost[res] = cumulative - previous[res]
			previous[res] = cumulative

## A regular ring of `type` round `center` (a settle contract's palisade, an old save's ring),
## with `gates` gates spread round it, the first toward `toward` (Vector2.ZERO: east).
func ring(type: String, center: Vector2, r: float, owner := "village", built := false, paid := true, gates := 2, toward := Vector2.ZERO) -> Array:
	var n := maxi(8, ceili(TAU * r / float(C["piece"])))
	var pts: Array = []
	for i in n: pts.append(center + Vector2.from_angle(TAU * i / n) * r)
	var a0 := toward.angle() if toward != Vector2.ZERO else 0.0
	var gp: Array = []
	for i in gates: gp.append(center + Vector2.from_angle(a0 + TAU * i / maxi(1, gates)) * r)
	return lay(type, pts, true, owner, built, paid, gp)

## The outline a wall round `structs` takes: their convex hull, walls.around.margin beyond
## each one's edge (at least walls.around.min from `center`).
func hull_round(center: Vector2, structs: Array) -> Array:
	var A: Dictionary = C["around"]
	var pts: Array = []
	var mr := float(A["min"])
	for i in 8: pts.append(center + Vector2.from_angle(TAU * i / 8) * mr)
	for s in structs:
		if is_wall(s) or s.type == "roadworks" or D.STRUCTURES[s.type].has("worked"): continue
		var r: float = sim.struct_r(s) + float(A["margin"])
		for i in 8: pts.append(s.pos + Vector2.from_angle(TAU * i / 8) * r)
	var hull := Geometry2D.convex_hull(PackedVector2Array(pts))
	var out: Array = Array(hull)
	if out.size() > 1 and out[0] == out[out.size() - 1]: out.pop_back()
	return out

## The length of the closed outline pts.
static func perimeter(pts: Array) -> float:
	var L := 0.0
	for i in pts.size(): L += (pts[i] as Vector2).distance_to(pts[(i + 1) % pts.size()])
	return L

## Where the gates of a wall round `center` along `pts` go: walls.around gates spread round
## it (one every gate_every of its length, at least gates_min), the first toward `toward`.
func gate_spots(center: Vector2, pts: Array, toward := Vector2.ZERO) -> Array:
	var A: Dictionary = C["around"]
	var n := maxi(int(A["gates_min"]), roundi(perimeter(pts) / float(A["gate_every"])))
	var a0 := toward.angle() if toward != Vector2.ZERO else 0.0
	var out: Array = []
	for i in n: out.append(center + Vector2.from_angle(a0 + TAU * i / n) * 4000.0)
	# (the far points pick the pieces on their side: lay() takes the nearest piece to each)
	return out.map(func(far): return _on_outline(center, far, pts))

func _on_outline(center: Vector2, far: Vector2, pts: Array) -> Vector2:
	for i in pts.size():
		var hit = Geometry2D.segment_intersects_segment(center, far, pts[i], pts[(i + 1) % pts.size()])
		if hit != null: return hit
	return pts[0]

## A wall of `type` round the settlement at `center` and its buildings `structs`, with gates.
## What it would cost: cost_of(type, perimeter(hull_round(...))).
func around(type: String, center: Vector2, structs: Array, owner := "village", built := false, paid := true, toward := Vector2.ZERO) -> Array:
	var pts := hull_round(center, structs)
	return lay(type, pts, true, owner, built, paid, gate_spots(center, pts, toward))

## Extend a defended settlement around an exposed home. The old gate links the two
## quarters while builders raise the new outer gate and walls. Returns the sites paid for.
func extend_settlement(center: Vector2) -> Array:
	if inside_def(center) <= 0: return []
	var walls: Array = []
	for s in pieces():
		if not sim.ours(s) or sim.settlement_of(s.pos) != center: continue
		if not s.built or s.breached: return []
		walls.append(s)
	if walls.is_empty(): return []
	for home in sim.buildings_of(center):
		if not sim.soc.is_home(home.type) or inside_def(home.pos) > 0: continue
		var ordered := walls.duplicate()
		ordered.sort_custom(func(a, b):
			var da: float = a.pos.distance_squared_to(home.pos)
			var db: float = b.pos.distance_squared_to(home.pos)
			return da < db if da != db else a.id < b.id)
		for gate in ordered:
			if gate.pos.distance_to(home.pos) > float(C["around"]["extend_reach"]): break
			var sites := _extend_gate(gate, home, center)
			if not sites.is_empty(): return sites
	return []

func _extend_gate(gate: E.Structure, home: E.Structure, center: Vector2) -> Array:
	var along := (gate.b - gate.a).normalized()
	var outward := along.orthogonal()
	if outward.dot(gate.pos - center) < 0: outward = -outward
	var radius: float = sim.struct_r(home) + float(C["around"]["margin"])
	if outward.dot(home.pos - gate.pos) <= radius: return []
	var corners := PackedVector2Array([gate.a, gate.b])
	for x in [-1, 1]:
		for y in [-1, 1]: corners.append(home.pos + radius * (along * x + outward * y))
	var hull := Geometry2D.convex_hull(corners)
	hull.resize(hull.size() - 1) # convex_hull repeats its first vertex
	var start := hull.find(gate.a)
	var direction := -1 if hull[(start + 1) % hull.size()] == gate.b else 1
	var path: Array = []
	for i in hull.size(): path.append(hull[posmod(start + direction * i, hull.size())])
	if path.back() != gate.b: return []
	var length := 0.0
	for i in path.size() - 1:
		if line_block(gate.type, path[i], path[i + 1]) != "": return []
		# lay() omits wet pieces. Only order an extension that can close completely.
		var cut := cut_line(path[i], path[i + 1])
		for k in cut.size() - 1:
			if _wet_piece(cut[k], cut[k + 1]): return []
		length += path[i].distance_to(path[i + 1])
	var price := cost_of(gate.type, length)
	var cost := {"wood": price.wood, "stone": price.stone}
	if not gate.gate:
		cost.wood += int(C["gate"]["wood"])
		cost.stone += int(C["gate"].get("stone", 0))
	if not sim.spend(cost): return []
	if not gate.gate: set_gate(gate, true)
	var sites := lay(gate.type, path, false, "village", false, true, [home.pos + outward * radius])
	record_payment(sites, price)
	sim.soc.fund_build(sites[0], cost)
	for s in sites: sim.rivals.on_structure_placed(s)
	sim.add_log(sim.tr("Construction site laid out: %s.") % sim.tr(D.STRUCTURES[gate.type]["name"]), "build")
	return sites

## Take down every piece of `owner`'s walls round `center` within r (a clan re-walling its
## grown village). Returns how many.
func clear_round(owner: String, center: Vector2, r: float) -> int:
	var gone: Array = sim.structures.filter(func(s): return is_wall(s) and s.owner == owner and s.pos.distance_to(center) < r)
	for s in gone: sim.structures.erase(s)
	if not gone.is_empty(): sim.buildings_changed()
	return gone.size()

## An old save's ring walls (a centre and a radius) become rings of pieces.
func migrate() -> int:
	var old: Array = sim.structures.filter(func(s): return is_wall(s) and s.a == s.b)
	for s in old:
		var r: float = s.size if s.size > 0.0 else float(D.STRUCTURES[s.type]["r"])
		sim.structures.erase(s)
		var made := ring(s.type, s.pos, r, s.owner, s.built, s.paid, 2)
		for p in made:
			p.style = s.style
			if not s.built: p.progress = 0.0
	if not old.is_empty(): sim.buildings_changed()
	return old.size()

## Our walls for a game master: pieces, how many stand, gates, breaches, their length.
func summary() -> Dictionary:
	var ours: Array = pieces().filter(func(s): return sim.ours(s))
	var L := 0.0
	for s in ours: L += s.size
	return {"pieces": ours.size(), "standing": ours.filter(func(s): return s.built).size(), "gates": ours.filter(func(s): return s.gate).size(),
		"breached": ours.filter(func(s): return s.breached).size(), "length": roundi(L),
		"village_inside": inside_def(D.VILLAGE) > 0.0}
