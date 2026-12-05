## The village's other buildings, for the sprite baker (art_baker.gd): the tribe's public
## works and the workshops households raise, each baked at three standings (0 run down,
## 1 kept, 2 grand) as the homes are (art_homes.gd, whose weathered thatch, roofs, doors,
## banners and stores these reuse). A public building shows the commons' standing, a
## workshop its owner's (society.gd building_look(), config/looks.json).
##   run down: patched and mossy thatch, grimy daub, gaps, fewer props
##   kept:     layered thatch bound with rope, clean daub, the work's clutter
##   grand:    whitewash and paint, shingles, stone footings, banners, more of everything
extends RefCounted

## Every building baked here: type -> [sprite px, lift].
const BUILDINGS := {
	"granary": [192, 18.0], "smelter": [160, 14.0], "council_ring": [224, 8.0], "totem_shrine": [160, 22.0],
	"grand_altar": [224, 26.0], "weapon_rack": [128, 12.0], "lookout_tower": [224, 34.0], "smokehouse": [192, 10.0],
	"cookhouse": [224, 12.0], "temple": [224, 22.0], "trading_post": [192, 12.0], "warehouse": [288, 18.0],
	"aurochs_pen": [224, 6.0], "tavern": [256, 14.0], "potters_yard": [224, 10.0], "weavers_hall": [288, 14.0],
	"market": [352, 10.0], "market_square": [400, 10.0], "grand_market": [448, 18.0],
}

## Where a market's stalls stand (marketplace.gd): per stage, the world angle (degrees) round
## its centre and the radius of each stall in the model, its counter facing the middle; the
## model is built at MARKET_K its size. world_view.gd draws the stallholders and shoppers at
## them (model x, z = world x, y).
const MARKET_K := 1.45
const STALLS := {
	"market": {"r": 22.0, "at": [150.0, 225.0, 300.0]},
	"market_square": {"r": 24.0, "at": [110.0, 155.0, 200.0, 245.0, 290.0, 335.0]},
	"grand_market": {"r": 27.0, "at": [80.0, 112.0, 144.0, 176.0, 208.0, 240.0, 272.0, 304.0, 336.0, 8.0]},
}

## The place of stall i of a market of type t round its centre, in the model (its counter faces
## the middle).
static func _stall_model(t: String, i: int) -> Vector2:
	var st: Dictionary = STALLS[t]
	return Vector2.from_angle(deg_to_rad(float(st["at"][i % st["at"].size()]))) * float(st["r"])

## The same in world units, from the market's centre.
static func stall_at(t: String, i: int) -> Vector2:
	return _stall_model(t, i) * MARKET_K

var b # the baker
var h # ArtHomes: the shared pieces

func _init(baker, homes) -> void:
	b = baker
	h = homes

func jobs() -> Array:
	var out: Array = []
	for snowy in [false, true]:
		for t in BUILDINGS:
			for w in 3:
				out.append({"key": "%s_w%d%s" % [t, w, "_snow" if snowy else ""], "size": BUILDINGS[t][0], "lift": BUILDINGS[t][1], "build": build.bind(t, w, snowy)})
	return out

func build(t: String, w: int, snowy: bool) -> Node3D:
	match t:
		"granary": return granary(w, snowy)
		"smelter": return smelter(w, snowy)
		"council_ring": return council(w, snowy)
		"totem_shrine": return shrine(false, w, snowy)
		"grand_altar": return shrine(true, w, snowy)
		"weapon_rack": return weapon_rack(w, snowy)
		"lookout_tower": return tower(w, snowy)
		"smokehouse": return smokehouse(w, snowy)
		"cookhouse": return cookhouse(w, snowy)
		"temple": return temple(w, snowy)
		"trading_post": return trading_post(w, snowy)
		"warehouse": return warehouse(w, snowy)
		"aurochs_pen": return pen(w, snowy)
		"tavern": return tavern(w, snowy)
		"potters_yard": return potters_yard(w, snowy)
		"market", "market_square", "grand_market": return market(t, w, snowy)
	return weavers_hall(w, snowy)

# ------------------------------------------------------------------ shared pieces
func _wood(snowy: bool, col := Color("#6b4524")) -> ShaderMaterial:
	return b.mat(col, "streak", 0.2, Vector3(1, 4, 1), 0.5, 0.3 if snowy else 0.0)

func _stone(snowy: bool, col := Color("#8f8b82")) -> ShaderMaterial:
	return b.mat(col, "coarse", 0.22, Vector3.ONE, 0.6, 0.5 if snowy else 0.0)

## A wall material by standing: grimy daub, clean daub, whitewash.
func _daub(w: int, snowy: bool) -> ShaderMaterial:
	return h.weathered([Color("#7e6448"), Color("#a6845c"), Color("#e2d6bc")][w], "coarse", 0.12, Vector3.ONE, [0.6, 0.5, 0.3][w], snowy, [0.6, 0.3, 0.12][w], 0.0, 0.0)

## A box of walls centred at `c` (its base on the ground), by standing: the grand get a
## stone sill, timber framing and an ochre dado on the two sides toward the viewer.
func walls(root: Node3D, c: Vector3, size: Vector3, w: int, snowy: bool) -> void:
	b.mi(root, b.lumpy(b.box(size), [0.35, 0.2, 0.08][w], 1900 + int(size.x), 0.25), _daub(w, snowy), c + Vector3(0, size.y / 2, 0))
	var beam: ShaderMaterial = _wood(snowy, Color("#4a2f1a"))
	for sx in [-1, 1]:
		for sz in [-1, 1]: b.mi(root, b.box(Vector3(1.6, size.y + 1, 1.6)), beam, c + Vector3(sx * size.x / 2, (size.y + 1) / 2, sz * size.z / 2))
	if w == 2:
		b.mi(root, b.box(Vector3(size.x + 1.4, 2.4, size.z + 1.4)), _stone(snowy), c + Vector3(0, 1.2, 0))
		b.mi(root, b.box(Vector3(size.x + 0.5, 2.0, size.z + 0.5)), b.mat(Color("#a54a2c"), "coarse", 0.2, Vector3.ONE, 0.3), c + Vector3(0, 3.4, 0))
		var n := int(size.x / 7.0)
		for i in n + 1: # posts and braces on the front face (+z) and the end (+x)
			var x: float = -size.x / 2 + i * size.x / n
			b.mi(root, b.box(Vector3(1.0, size.y - 4.4, 0.6)), beam, c + Vector3(x, 4.4 + (size.y - 4.4) / 2, size.z / 2 + 0.25))
			if i < n and i % 2 == 0: b.segment(root, c + Vector3(x, 4.4, size.z / 2 + 0.3), c + Vector3(x + size.x / n, size.y, size.z / 2 + 0.3), 0.4, beam)
		b.mi(root, b.box(Vector3(size.x + 0.6, 0.9, 0.7)), beam, c + Vector3(0, size.y - 0.4, size.z / 2 + 0.3))
		b.segment(root, c + Vector3(size.x / 2 + 0.3, 4.4, -size.z / 2), c + Vector3(size.x / 2 + 0.3, size.y, 0), 0.4, beam)
		b.segment(root, c + Vector3(size.x / 2 + 0.3, 4.4, size.z / 2), c + Vector3(size.x / 2 + 0.3, size.y, 0), 0.4, beam)
	elif w == 0: # the daub falling off the wattle in places
		var wattle: ShaderMaterial = b.mat(Color("#5a4228"), "streak", 0.3, Vector3(4, 1, 1), 0.5)
		for i in 3: b.mi(root, b.box(Vector3(3.2, 2.2, 0.4)), wattle, c + Vector3(-size.x * 0.3 + i * size.x * 0.28, size.y * (0.35 + 0.15 * (i % 2)), size.z / 2 + 0.25))

## A pitched roof over a box `length` (x) by `depth` (z) whose eaves are at `eave_y`: thatch
## (rolled ridge, fringed eaves; patched when run down) or, for the grand, courses of shingles
## with painted bargeboards. Returns the ridge's height.
func gable(root: Node3D, c: Vector3, length: float, depth: float, eave_y: float, ridge_h: float, w: int, snowy: bool, seed: int) -> float:
	var half := depth / 2 + 3.5
	var slope := atan2(ridge_h, half)
	var ridge_y := eave_y + ridge_h
	if w == 2:
		var pr := PrismMesh.new()
		pr.size = Vector3(depth + 6.4, ridge_h - 0.5, length + 4)
		b.mi(root, pr, _wood(snowy, Color("#6a4630")), c + Vector3(0, eave_y + (ridge_h - 0.5) / 2, 0), Vector3(0, 90, 0))
		var rows := maxi(4, int(half / 2.2))
		var run := sqrt(half * half + ridge_h * ridge_h)
		for side in [-1, 1]:
			for k in rows:
				var t := (k + 0.5) / rows
				var col: Color = [Color("#7a4a30"), Color("#5e3a26"), Color("#6e4430")][k % 3]
				var sh: ShaderMaterial = b.tune(b.mat(col, "streak", 0.2, Vector3(1, 1, 5), 0.5, 0.45 if snowy else 0.0), {"stripe_amt": 0.6, "stripe_color": Color("#2a1a10"), "stripe_axis": Vector3(1, 0, 0), "stripe_freq": 1.4 + 0.1 * k, "grime": 0.2})
				b.mi(root, b.box(Vector3(length + 6, 0.8, run / rows * 1.35)), sh, c + Vector3(0, ridge_y - t * ridge_h + 0.8, side * t * half), Vector3(rad_to_deg(slope) * side, 0, 0))
		b.mi(root, b.cyl(1.1, 1.1, length + 7, 8), _wood(snowy, Color("#4a2f1a")), c + Vector3(0, ridge_y + 0.7, 0), Vector3(0, 0, 90))
		var paint: ShaderMaterial = b.tune(b.mat(Color("#2f4f78"), "fine", 0.2, Vector3.ONE, 0.25), {"stripe_amt": 0.9, "stripe_color": Color("#d8b040"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.5})
		for ex in [-1, 1]:
			for side in [-1, 1]: b.segment(root, c + Vector3(ex * (length / 2 + 3), eave_y - 0.4, side * (half + 0.4)), c + Vector3(ex * (length / 2 + 3), ridge_y + 0.9, 0), 0.65, paint)
		return ridge_y
	var th: ShaderMaterial = h.thatch(w, snowy, Color("#9e8656"), Vector3(1, 1, 7))
	var pr := PrismMesh.new()
	pr.size = Vector3(depth + 7, ridge_h, length + 6)
	var roof: MeshInstance3D = b.mi(root, b.lumpy(pr, 0.55 if w == 0 else 0.3, seed, 0.15), th, c + Vector3(0, eave_y + ridge_h / 2, 0), Vector3(0, 90, 0))
	if w == 0: roof.rotation_degrees = Vector3(1.5, 90, 0)
	b.mi(root, b.lumpy(b.cyl(1.9, 1.9, length + 7, 10, 6), 0.35, seed + 1, 0.3), h.thatch(w, snowy, Color("#8a6f40")), c + Vector3(0, ridge_y - 0.5, 0), Vector3(0, 0, 90))
	var fr: ShaderMaterial = h.thatch(w, snowy, Color("#8f7444"))
	for side in [-1, 1]:
		for i in int((length + 5) / 3.0):
			if w == 0 and i % 6 == 3: continue
			b.mi(root, b.cyl(1.3, 0.0, 3.2 + (i % 3) * 0.6, 5), fr, c + Vector3(-length / 2 - 2.5 + i * 3.0, eave_y - 1.1, side * (half - 0.2)))
	if w == 1:
		var withy: ShaderMaterial = b.mat(Color("#6e5634"), "streak", 0.3, Vector3(4, 1, 1), 0.4, 0.4 if snowy else 0.0)
		for side in [-1, 1]:
			for k in 2:
				var t := 0.33 + k * 0.33
				b.mi(root, b.box(Vector3(length + 5, 0.45, 0.5)), withy, c + Vector3(0, ridge_y - t * ridge_h + 0.5, side * (t * half + 0.3)), Vector3(rad_to_deg(slope) * side, 0, 0))
	else:
		for i in 3: # patches of fresher and darker straw
			var t := 0.3 + 0.2 * (i % 2)
			var side := 1 if i % 2 == 0 else -1
			b.mi(root, b.lumpy(b.box(Vector3(6, 0.8, 5)), 0.35, seed + 10 + i, 0.4), h.thatch(0, snowy, Color("#c0a466") if i % 2 == 0 else Color("#7e6a48")), c + Vector3(-length * 0.3 + i * length * 0.3, ridge_y - t * ridge_h + 0.5, side * (t * half + 0.35)), Vector3(rad_to_deg(slope) * side, i * 9, 0))
	return ridge_y

## A low wall of dressed stones round the place a grand building stands on (a paved court).
func court(root: Node3D, r: float, snowy: bool, seed: int, gap := PI / 2) -> void:
	var st: ShaderMaterial = _stone(snowy, Color("#9a958a"))
	var n := int(r * TAU / 4.2)
	for i in n:
		var a := i * TAU / n
		if absf(angle_difference(a, gap)) < 0.35: continue
		b.mi(root, b.lumpy(b.box(Vector3(3.8, 1.6, 2.4)), 0.25, seed + i, 0.4, true), st, Vector3(cos(a) * r, 0.8, sin(a) * r), Vector3(0, -rad_to_deg(a) + 90, 0))

## Weeds and a fallen pole: a place let go.
func neglect(root: Node3D, r: float, snowy: bool, seed: int) -> void:
	var weed: ShaderMaterial = b.mat(Color("#5e7a36"), "fine", 0.4, Vector3.ONE, 0.5, 0.6 if snowy else 0.0)
	for i in 5:
		var a := seed * 0.37 + i * 1.3
		b.clump(root, Vector3(cos(a) * r, 0.6, sin(a) * r), 1.4 + (i % 2) * 0.5, weed, seed + i, Vector3(1, 0.6, 1))
	b.segment(root, Vector3(cos(seed) * r, 0.5, sin(seed) * r), Vector3(cos(seed) * r + 8, 0.6, sin(seed) * r + 3), 0.5, _wood(snowy, Color("#4e3a26")))

func sacks(root: Node3D, at: Vector3, n: int, snowy: bool) -> void:
	var sack: ShaderMaterial = b.mat(Color("#c8b083"), "coarse", 0.3, Vector3.ONE, 0.5, 0.3 if snowy else 0.0)
	for i in n: b.mi(root, b.lumpy(b.sph(2.2, 10, 6), 0.3, 1450 + i, 0.4), sack, at + Vector3((i % 3) * 3.6 - 3.6, 1.7 + int(i / 3) * 2.6, (i % 2) * 1.4), Vector3.ZERO, Vector3(1.15, 0.8, 1))

func barrel(root: Node3D, at: Vector3, snowy: bool, sc := 1.0) -> void:
	b.mi(root, b.lumpy(b.cyl(1.9 * sc, 1.9 * sc, 4.2 * sc, 12, 4), 0.25, 1460, 0.6), _wood(snowy, Color("#7a5232")), at + Vector3(0, 2.1 * sc, 0), Vector3.ZERO, Vector3(1, 1, 1))
	for y in [0.8, 3.4]: b.mi(root, b.cyl(2.05 * sc, 2.05 * sc, 0.4, 12), b.mat(Color("#3a3230"), "fine", 0.3), at + Vector3(0, y * sc, 0))

# ------------------------------------------------------------------ the buildings
## A granary: a daub drum raised on stilts with rat stones under a layered thatch cone,
## a ladder to its hatch; the grand one whitewashed on a stone footing with a second drum.
func granary(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	_granary_drum(root, Vector3.ZERO, 1.0, w, snowy)
	match w:
		0:
			neglect(root, 20, snowy, 21)
			sacks(root, Vector3(-16, 0, 10), 2, snowy)
		1:
			sacks(root, Vector3(-16, 0, 10), 3, snowy)
			b.call("_pot", root, Vector3(-19, 0, 3), 0.8)
		2:
			_granary_drum(root, Vector3(-19, 0, -10), 0.62, 2, snowy)
			sacks(root, Vector3(-14, 0, 13), 5, snowy)
			for k in 2: b.call("_pot", root, Vector3(14 + k * 4, 0, 12 - k * 3), 0.9 - k * 0.15)
			h.banner(root, Vector3(10, 0, -16), 42.0)
	return root

func _granary_drum(root: Node3D, at: Vector3, k: float, w: int, snowy: bool) -> void:
	var g := Node3D.new()
	g.position = at
	g.scale = Vector3.ONE * k
	root.add_child(g)
	var wood: ShaderMaterial = _wood(snowy)
	var ns: int = [4, 6, 6][w]
	for i in ns:
		var a := i * TAU / ns + 0.6
		b.mi(g, b.cyl(1.1, 1.3, 9, 6), wood, Vector3(cos(a) * 12, 4.5, sin(a) * 12), Vector3(0, 0, (i % 2) * 4.0 if w == 0 else 0.0))
		if w > 0: b.mi(g, b.cyl(2.0, 1.0, 1.0, 9), _stone(snowy), Vector3(cos(a) * 12, 8.6, sin(a) * 12))
	if w == 2:
		for i in 10:
			var a := i * TAU / 10
			b.boulder(g, Vector3(cos(a) * 13, 1.0, sin(a) * 13), 1.8, _stone(snowy), 1600 + i, 0.7)
	b.mi(g, b.cyl(16, 16, 1.6, 16), wood, Vector3(0, 9.6, 0))
	b.mi(g, b.lumpy(b.cyl(14.5, 15, 13, 20, 4), [0.6, 0.3, 0.15][w], 1610, 0.3), _daub(w, snowy), Vector3(0, 16.8, 0))
	var band: ShaderMaterial = b.mat(Color("#a54a2c") if w == 2 else Color("#5a3a20"), "streak", 0.3, Vector3(1, 4, 1), 0.4)
	for y in ([12.0, 21.5] if w > 0 else [12.0]): b.mi(g, b.cyl(15.2, 15.2, 1.0, 20), band, Vector3(0, y, 0))
	h.cone_roof(g, 23.0, 18.0, 15.0, w, snowy, 1620 + w, 2 if w == 0 else 3)
	h.finial(g, 38.0, w, snowy)
	b.mi(g, b.box(Vector3(5, 6, 1.4)), b.mat(Color("#2a1a0e"), "fine"), Vector3(0, 16.5, 14.6))
	if k >= 1.0: # the ladder to the hatch
		b.segment(g, Vector3(3, 0, 22), Vector3(1.5, 14, 15.5), 0.5, wood)
		b.segment(g, Vector3(-2, 0, 22), Vector3(-3.5, 14, 15.5), 0.5, wood)
		for i in 5: b.segment(g, Vector3(2.7 - i * 0.3, 2 + i * 2.6, 21.0 - i * 1.3), Vector3(-2.3 - i * 0.3, 2 + i * 2.6, 21.0 - i * 1.3), 0.3, wood)

## A smelter: the clay furnace and its bellows; kept, under a thatched open shed; grand, a
## stone furnace with a chimney under shingles and more bronze cast.
func smelter(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var furnace: Node3D = b._smelter(snowy)
	root.add_child(furnace)
	if w >= 1: # an open shed over the bellows side, on four posts
		var post: ShaderMaterial = _wood(snowy, Color("#5e3d22"))
		for p in [Vector3(-20, 0, -2), Vector3(-20, 0, 10), Vector3(-8, 0, -2), Vector3(-8, 0, 10)]:
			b.mi(root, b.cyl(0.6, 0.7, 13, 6), post, p + Vector3(0, 6.5, 0))
		gable(root, Vector3(-14, 0, 4), 16.0, 12.0, 13.0, 7.0, w, snowy, 1630)
	if w == 2:
		var st: ShaderMaterial = _stone(snowy, Color("#8a8478"))
		b.mi(root, b.lumpy(b.cyl(3.2, 4.2, 14, 10, 4), 0.3, 1640, 0.3, true), st, Vector3(4, 31, -4)) # the chimney behind the throat
		for i in 3: b.mi(root, b.box(Vector3(5, 1.3, 2.2)), b.mat(Color("#d49a3a"), "fine", 0.3, Vector3.ONE, 0.3), Vector3(16, 0.7 + i * 1.3, 2 - i * 0.4), Vector3(0, -i * 20, 0))
		h.banner(root, Vector3(14, 0, -12), 30.0)
	elif w == 0: neglect(root, 17, snowy, 31)
	return root

## The council ring: standing stones round the fire with benches; run down, mossy and some
## fallen; grand, dressed and painted, a gate of two uprights and a lintel, banners.
func council(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var sn := 0.7 if snowy else 0.0
	var stone: ShaderMaterial = b.tune(b.mat(Color("#9a968c") if w < 2 else Color("#b0aa9c"), "coarse", 0.18, Vector3.ONE, 0.55, sn), {"moss": [0.8, 0.35, 0.0][w], "grime": [0.4, 0.2, 0.0][w]})
	var paint: ShaderMaterial = b.tune(b.mat(Color("#b0aa9c"), "coarse", 0.18, Vector3.ONE, 0.5, sn), {"stripe_amt": 0.8, "stripe_color": Color("#a54a2c"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.1})
	for i in 9:
		var a := i * TAU / 9 + 0.2
		var hh := 9.0 + (i % 3) * 2.5 + (2.0 if w == 2 else 0.0)
		if w == 0 and i % 4 == 1: # a fallen stone
			b.mi(root, b.lumpy(b.box(Vector3(5.5, hh, 3.6)), 0.8, 800 + i, 0.35, true), stone, Vector3(cos(a) * 33, 1.8, sin(a) * 33), Vector3(90, -rad_to_deg(a) + 70, 0))
			continue
		var faced: bool = w == 2 and i % 2 == 0
		b.mi(root, b.lumpy(b.box(Vector3(5.5, hh, 3.6)), 0.8 if w < 2 else 0.35, 800 + i, 0.35, true), paint if faced else stone, Vector3(cos(a) * 31, hh / 2 - 0.5, sin(a) * 31), Vector3((i % 3 - 1) * 3.0, -rad_to_deg(a) + 90, (i % 2) * 4.0 - 2.0))
	var log_m: ShaderMaterial = b.mat(Color("#6e4b2a"), "streak", 0.25, Vector3(4, 1, 1), 0.5, sn * 0.6)
	var nb: int = [3, 4, 6][w]
	for i in nb: # benches: logs, or planks on stone legs
		var a := i * TAU / nb + 0.6
		var c := Vector3(cos(a) * 18, 0, sin(a) * 18)
		if w == 2:
			b.mi(root, b.box(Vector3(10, 0.9, 2.6)), _wood(snowy, Color("#8a6038")), c + Vector3(0, 2.6, 0), Vector3(0, -rad_to_deg(a) + 90, 0))
			for s in [-1, 1]: b.mi(root, b.box(Vector3(1.6, 2.2, 2.4)), _stone(snowy), c + Vector3(cos(a + PI / 2) * s * 3.5, 1.1, sin(a + PI / 2) * s * 3.5), Vector3(0, -rad_to_deg(a) + 90, 0))
		else: b.mi(root, b.cyl(1.6, 1.6, 12, 8), log_m, c + Vector3(0, 1.6, 0), Vector3(0, -rad_to_deg(a), 90))
	for i in 9:
		var a := i * TAU / 9
		b.boulder(root, Vector3(cos(a) * 6, 0.9, sin(a) * 6), 1.8, _stone(snowy, Color("#7d776c")), 820 + i)
	b.mi(root, b.cyl(5, 5, 0.3, 12), b.mat(Color("#3a3430"), "coarse", 0.3), Vector3(0, 0.2, 0))
	b.limb(root, [Vector3(0, 0, -11), Vector3(0, 17, -11)], [1.4, 1.1], _wood(false, Color("#6b4a2a")), 8) # the talking pole
	b.mi(root, b.lumpy(b.sph(2.4, 10, 6), 0.4, 830, 0.5), b.mat(Color("#e8dcc0"), "fine", 0.3), Vector3(0, 18.6, -11), Vector3.ZERO, Vector3(1, 0.85, 1.25))
	if w == 2: # a gate of two uprights and a lintel, toward the viewer; banners either side
		var gst: ShaderMaterial = _stone(snowy, Color("#b0aa9c"))
		var ga := PI / 4
		var gc := Vector3(cos(ga) * 31, 0, sin(ga) * 31)
		var side := Vector3(-sin(ga), 0, cos(ga))
		for s in [-1, 1]: b.mi(root, b.box(Vector3(3.6, 15, 3.6)), gst, gc + side * s * 5.0 + Vector3(0, 7.5, 0), Vector3(0, -45, 0))
		b.mi(root, b.box(Vector3(15, 2.6, 4.2)), paint, gc + Vector3(0, 16.2, 0), Vector3(0, -45 + 90, 0))
		for s in [-1, 1]: h.banner(root, gc + side * s * 11.0, 20.0)
	elif w == 0: neglect(root, 26, snowy, 41)
	return root

## The totem shrine and the grand altar (the baker's carved totem), dressed by standing:
## run down, weeds and a faded ring; kept, offerings; grand, a paved court, fire bowls,
## banners.
func shrine(grand: bool, w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	root.add_child(b._shrine(grand, snowy))
	var r := 26.0 if grand else 13.0
	match w:
		0: neglect(root, r, snowy, 51)
		1:
			b.call("_pot", root, Vector3(-r * 0.6, 0, r * 0.8), 0.7)
			b.mi(root, b.lumpy(b.sph(1.4, 8, 5), 0.3, 961, 0.6), b.mat(Color("#9a2338"), "fine", 0.4), Vector3(r * 0.5, 0.9, r * 0.85))
		2:
			if not grand: court(root, r + 3.0, snowy, 1650)
			for s in [-1, 1]:
				var p := Vector3(s * r * 0.75, 0, r * 0.65)
				b.mi(root, b.cyl(0.5, 0.6, 5.5, 6), _wood(snowy, Color("#4a2f1a")), p + Vector3(0, 2.75, 0))
				b.mi(root, b.cyl(2.0, 1.2, 1.8, 10), b.mat(Color("#5a5048"), "coarse", 0.3), p + Vector3(0, 6.2, 0))
				b.mi(root, b.sph(1.3, 8, 5), b.flat(Color(1.0, 0.6, 0.2)), p + Vector3(0, 7.4, 0), Vector3.ZERO, Vector3(1, 1.4, 1))
			h.banner(root, Vector3(-r * 0.9, 0, -r * 0.4), 30.0 if grand else 22.0)
			h.banner(root, Vector3(r * 0.4, 0, -r * 0.9), 30.0 if grand else 22.0, Color("#2f4f78"))
	return root

## The weapon rack: run down, a crude frame; kept, spears on a rack; grand, a roofed rack
## with painted shields as well.
func weapon_rack(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	root.add_child(b._rack(snowy))
	if w == 0:
		neglect(root, 11, snowy, 61)
		return root
	var post: ShaderMaterial = _wood(snowy, Color("#5e3d22"))
	if w == 2:
		for x in [-11.0, 11.0]:
			for z in [-4.0, 5.0]: b.mi(root, b.cyl(0.55, 0.6, 22, 6), post, Vector3(x, 11, z))
		gable(root, Vector3(0, 0, 0.5), 22.0, 9.0, 22.0, 6.0, 2, snowy, 1660)
		var paints := [[Color("#a8322a"), Color("#e8d8a8")], [Color("#2f4f78"), Color("#d8b040")], [Color("#e0d2b0"), Color("#2a1e16")]]
		for k in 3:
			var sh: ShaderMaterial = b.tune(b.mat(paints[k][0], "coarse", 0.3, Vector3.ONE, 0.3), {"stripe_amt": 0.8, "stripe_color": paints[k][1], "stripe_axis": Vector3(1, 1, 0).normalized(), "stripe_freq": 1.0})
			b.mi(root, b.cyl(2.6, 2.6, 0.5, 16), sh, Vector3(-7 + k * 7, 6.0, 3.0), Vector3(80, 0, 0))
	else:
		b.mi(root, b.box(Vector3(6, 0.8, 4)), _wood(snowy, Color("#7a5530")), Vector3(10, 0.4, 5)) # a chopping bench
	return root

## The lookout tower: poles lashed with braces, a platform and a hood; grand, a plank-walled
## fighting top under shingles, a brazier for signals and a banner.
func tower(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var sn := 0.6 if snowy else 0.0
	var wood: ShaderMaterial = b.mat(Color("#7a5530") if w > 0 else Color("#66503a"), "streak", 0.2, Vector3(1, 4, 1), 0.5, sn * 0.5)
	var lash: ShaderMaterial = b.mat(Color("#c8b48a"), "fine", 0.3)
	var top := 34.0 + w * 2.0
	for sx in [-1, 1]:
		for sz in [-1, 1]: b.segment(root, Vector3(sx * 9, 0, sz * 9), Vector3(sx * 5, top + 6, sz * 5), 0.9, wood)
	for hh in ([10.0, 22.0] if w > 0 else [16.0]):
		var ww: float = 9.0 - (hh / top) * 4.0
		b.segment(root, Vector3(-ww, hh, ww), Vector3(ww, hh + 7, ww), 0.45, wood)
		b.segment(root, Vector3(ww, hh, -ww), Vector3(ww, hh + 7, ww), 0.45, wood)
		b.mi(root, b.cyl(1.1, 1.1, 1.2, 6), lash, Vector3(-ww, hh, ww))
	b.mi(root, b.box(Vector3(14, 1.4, 14)), b.mat(Color("#8a6238"), "streak", 0.25, Vector3(4, 1, 1), 0.5, sn), Vector3(0, top, 0))
	if w == 2: # plank walls round the top, a shingled roof, a signal brazier
		var plank: ShaderMaterial = h.weathered(Color("#8a6038"), "streak", 0.2, Vector3(1, 5, 1), 0.5, snowy, 0.15, 0.0, 0.0)
		for s in [-1, 1]:
			b.mi(root, b.box(Vector3(0.8, 5, 14)), plank, Vector3(s * 7, top + 3.2, 0))
			b.mi(root, b.box(Vector3(14, 5, 0.8)), plank, Vector3(0, top + 3.2, s * 7))
		for k in 4: b.mi(root, b.cyl(0.5, 0.5, 6, 6), wood, Vector3([-6.6, 6.6, -6.6, 6.6][k], top + 8, [-6.6, -6.6, 6.6, 6.6][k]))
		gable(root, Vector3.ZERO, 12.0, 12.0, top + 11.0, 8.0, 2, snowy, 1670)
		b.mi(root, b.cyl(1.8, 1.0, 1.6, 10), b.mat(Color("#3a3230"), "fine", 0.3), Vector3(5, top + 1.6, 5))
		h.banner(root, Vector3(-5, top + 1, -5), 14.0)
	else:
		for sx in [-1, 1]:
			b.mi(root, b.box(Vector3(0.6, 0.6, 13)), wood, Vector3(sx * 6.6, top + 4, 0))
			b.mi(root, b.box(Vector3(13, 0.6, 0.6)), wood, Vector3(0, top + 4, sx * 6.6))
		for k in 4: b.mi(root, b.cyl(0.45, 0.45, 8, 5), wood, Vector3([-6, 6, -6, 6][k], top + 4, [-6, -6, 6, 6][k]))
		h.cone_roof(root, top + 8.0, 10.5, 8.0, w, snowy, 1680, 2)
		b.segment(root, Vector3(5, top, -5), Vector3(5, top + 20, -5), 0.35, wood) # the pennant
		b.mi(root, b.box(Vector3(0.3, 4, 7)), b.mat(Color("#b8402a") if w > 0 else Color("#8a6a58"), "fine", 0.2), Vector3(5, top + 17, -1.5))
	b.segment(root, Vector3(3, 0, 13), Vector3(2, top, 7), 0.45, wood) # the ladder
	b.segment(root, Vector3(-2, 0, 13), Vector3(-2.5, top, 7), 0.45, wood)
	for i in 8: b.segment(root, Vector3(2.9 - i * 0.12, 3 + i * 4, 12.4 - i * 0.75), Vector3(-2.1 - i * 0.06, 3 + i * 4, 12.4 - i * 0.75), 0.3, wood)
	return root

## The smokehouse: a smoke hut, racks of meat and fish, a fire pit; grand, a timber smoke
## house under shingles with a stone chimney.
func smokehouse(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	if w < 2:
		var hut: ShaderMaterial = h.weathered([Color("#7a5e42"), Color("#8f6c48")][w], "coarse", 0.1, Vector3(1, 3, 1), 0.5, snowy, [0.6, 0.35][w], [0.4, 0.0][w])
		b.mi(root, b.lumpy(b.cyl(2.0, 11, 18, 18, 5), 0.35, 91, 0.2), hut, Vector3(-7, 9, -2))
		b.mi(root, b.cyl(2.2, 2.2, 1.2, 10), b.flat(Color("#2a1d12")), Vector3(-7, 18.4, -2))
		b.mi(root, b.box(Vector3(4.5, 7, 1)), b.mat(Color("#2a1a0e"), "fine"), Vector3(-7, 3.6, 8.6))
	else:
		walls(root, Vector3(-7, 0, -2), Vector3(16, 11, 14), 2, snowy)
		gable(root, Vector3(-7, 0, -2), 16.0, 14.0, 11.0, 8.0, 2, snowy, 1690)
		b.mi(root, b.lumpy(b.box(Vector3(3.6, 10, 3.6)), 0.25, 1691, 0.4, true), _stone(snowy), Vector3(-12, 20, -4))
		b.mi(root, b.box(Vector3(4.5, 7.5, 1)), b.mat(Color("#2a1a0e"), "fine"), Vector3(-7, 3.8, 5.3))
	var wood: ShaderMaterial = _wood(snowy, Color("#6e4b2a"))
	var racks := [5.0, 17.0] if w < 2 else [5.0, 15.0, 25.0]
	for x in racks:
		b.segment(root, Vector3(x, 0, -6), Vector3(x, 14, 0), 0.6, wood)
		b.segment(root, Vector3(x, 0, 6), Vector3(x, 14, 0), 0.6, wood)
	b.segment(root, Vector3(4, 13, 0), Vector3(racks[-1] + 1, 13, 0), 0.5, wood)
	b.segment(root, Vector3(4, 9, 0), Vector3(racks[-1] + 1, 9, 0), 0.45, wood)
	var meat: ShaderMaterial = b.mat(Color("#8a3426"), "coarse", 0.3, Vector3.ONE, 0.5)
	var fish: ShaderMaterial = b.mat(Color("#b9b2a0"), "fine", 0.3)
	var n: int = [3, 6, 10][w]
	for i in n:
		var x := 6.0 + i * 2.0
		b.mi(root, b.box(Vector3(1.0, 4.5, 0.6)), meat if i % 3 != 2 else fish, Vector3(x, 10.6 - (i % 2) * 0.6, 0.4), Vector3(0, 0, (i % 3 - 1) * 5.0))
		if i % 2 == 0: b.mi(root, b.box(Vector3(1.0, 3.5, 0.6)), meat, Vector3(x + 1, 6.6, -0.4))
	h.fire_pit(root, Vector3(11, 0, 10), snowy)
	if w == 0: neglect(root, 16, snowy, 71)
	return root

## The cookhouse: a clay hall under a gable roof, the big pot on a hearth by the door, a
## bread oven for the grand.
func cookhouse(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	walls(root, Vector3(0, 0, -3), Vector3(30, 11, 18), w, snowy)
	var ridge := gable(root, Vector3(0, 0, -3), 30.0, 18.0, 11.0, 11.0, w, snowy, 1700)
	b.mi(root, b.cyl(1.6, 2.0, 4.0, 8), _stone(snowy, Color("#7d776c")), Vector3(-7, ridge + 0.5, -3)) # the smoke hole's chimney pot
	var door := Node3D.new()
	door.position = Vector3(5, 0, 6.2)
	root.add_child(door)
	h.doorway(door, 7, 8.5, w, _wood(snowy, Color("#4a2f1a")))
	h.fire_pit(root, Vector3(-8, 0, 13), snowy)
	b.mi(root, b.lumpy(b.sph(3.2, 12, 8), 0.1, 1710, 0.2), b.mat(Color("#3a3230"), "fine", 0.25), Vector3(-8, 3.8, 13), Vector3.ZERO, Vector3(1.1, 0.85, 1.1))
	var wood: ShaderMaterial = _wood(snowy, Color("#4a2f1a"))
	for k in 3:
		var a := k * TAU / 3 + 0.4
		b.segment(root, Vector3(-8 + cos(a) * 5, 0, 13 + sin(a) * 5), Vector3(-8, 10, 13), 0.4, wood)
	b.call("_woodpile", root, Vector3(17, 0, 8), 90)
	b.call("_pot", root, Vector3(11, 0, 15), 0.8)
	if w >= 1: b.call("_pot", root, Vector3(14, 0, 16.5), 0.6)
	if w == 2: # a domed bread oven and a table outside
		b.mi(root, b.lumpy(b.sph(4.5, 14, 8), 0.3, 1720, 0.4), b.tune(b.mat(Color("#b08a64"), "coarse", 0.2, Vector3.ONE, 0.5, 0.6 if snowy else 0.0), {"grime": 0.3}), Vector3(-19, 0.5, 6))
		b.mi(root, b.box(Vector3(2.2, 2.4, 1)), b.mat(Color("#1a100a"), "fine"), Vector3(-17, 1.8, 9.6), Vector3(0, -30, 0))
		b.mi(root, b.box(Vector3(10, 0.8, 4)), _wood(snowy, Color("#8a6038")), Vector3(13, 4.2, 22))
		for s in [-1, 1]: b.mi(root, b.box(Vector3(0.8, 4, 3.4)), wood, Vector3(13 + s * 4, 2, 22))
		h.banner(root, Vector3(-16, 0, -14), 30.0)
	elif w == 0: neglect(root, 20, snowy, 81)
	return root

## The temple: a round clay hall on a ring of stones under a tall layered cone, a totem by
## its door; grand, a whitewashed hall on a stepped stone plinth with a pillared porch, a
## two-tier roof and banners.
func temple(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var st: ShaderMaterial = _stone(snowy)
	var plinth := 0.0
	if w == 2:
		for k in 2: b.mi(root, b.lumpy(b.cyl(19 - k * 2.0, 20 - k * 2.0, 1.6, 24), 0.2, 1730 + k, 0.3, true), st, Vector3(0, 0.8 + k * 1.6, 0))
		plinth = 3.2
	else:
		for i in 14:
			var a := i * TAU / 14
			if w == 0 and i % 4 == 2: continue
			b.boulder(root, Vector3(cos(a) * 17, 1.2, sin(a) * 17), 2.4, st, 980 + i, 0.7, i * 30)
	var g := Node3D.new()
	g.position.y = plinth
	root.add_child(g)
	b.mi(g, b.lumpy(b.cyl(13, 13.5, 13, 24, 3), [0.5, 0.25, 0.1][w], 990, 0.2), _daub(w if w < 2 else 2, snowy), Vector3(0, 6.5, 0))
	var bands: Array = [Color("#8a5a40")] if w == 0 else [Color("#a8432c"), Color("#e0aa36")]
	for i in bands.size(): b.mi(g, b.cyl(13.3, 13.3, 1.1, 24), b.mat(bands[i], "fine", 0.3), Vector3(0, 4.0 + i * 6.0, 0))
	var door := Node3D.new()
	door.position = Vector3(cos(PI / 4) * 13.3, 0, sin(PI / 4) * 13.3)
	door.rotation_degrees.y = -45 + 90
	g.add_child(door)
	h.doorway(door, 6, 9, w, _wood(snowy, Color("#4a2f1a")))
	if w == 2: # a pillared porch before the door, a lower roof ring, then the cone
		for s in [-1, 1]:
			var p: Vector3 = door.position + Vector3(cos(PI / 4), 0, sin(PI / 4)) * 5.5 + Vector3(-sin(PI / 4), 0, cos(PI / 4)) * s * 5.0
			b.mi(g, b.cyl(0.9, 1.0, 13, 10), b.tune(b.mat(Color("#9a3a26"), "streak", 0.2, Vector3(1, 4, 1), 0.4), {"stripe_amt": 0.7, "stripe_color": Color("#e7dcc0"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.4}), p + Vector3(0, 6.5, 0))
		h.cone_roof(g, 13.0, 17.5, 9.0, 2, snowy, 1740, 1)
		h.cone_roof(g, 19.0, 12.0, 20.0, 2, snowy, 1741, 3)
		h.finial(g, 39.0, 2, snowy)
		h.banner(root, Vector3(-17, 0, -8), 44.0)
		h.banner(root, Vector3(4, 0, -19), 44.0, Color("#2f4f78"))
	else:
		h.cone_roof(g, 13.0, 17.0, 24.0, w, snowy, 1742 + w, 3)
		h.finial(g, 37.0, w, snowy)
	var t: Node3D = b._shrine(false, snowy)
	t.scale = Vector3.ONE * 0.5
	t.position = Vector3(-14, 0, 15)
	root.add_child(t)
	if w == 0: neglect(root, 20, snowy, 91)
	return root

## The trading post: an awning over a counter of goods; grand, two striped awnings, crates
## and bales and a banner.
func trading_post(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var sn := 0.6 if snowy else 0.0
	var wood: ShaderMaterial = _wood(snowy, Color("#7a5530"))
	var stalls := [Vector3.ZERO] if w < 2 else [Vector3(-9, 0, -4), Vector3(13, 0, 6)]
	for i in stalls.size():
		var c: Vector3 = stalls[i]
		var k := 1.0 if w < 2 else 0.75
		for x in [-14.0 * k, 14.0 * k]:
			for z in [-8.0 * k, 8.0 * k]: b.segment(root, c + Vector3(x, 0, z), c + Vector3(x, 20 + z * 0.25, z), 0.8, wood)
		var cloth: Color = [Color("#8a6a50"), Color("#b8573a"), [Color("#b03a2b"), Color("#2f4f78")][i % 2]][w]
		var awning: ShaderMaterial = b.mat(cloth, "coarse", 0.12, Vector3(1, 3, 1), 0.5, sn)
		if w == 2: awning = b.tune(awning, {"stripe_amt": 0.85, "stripe_color": Color("#e8d8a8"), "stripe_axis": Vector3(1, 0, 0), "stripe_freq": 0.7})
		if w == 0: awning = b.tune(awning, {"grime": 0.5})
		b.mi(root, b.lumpy(b.box(Vector3(32 * k, 1.0, 20 * k)), 0.3 if w == 0 else 0.1, 1310 + i, 0.3), awning, c + Vector3(0, 21, 0), Vector3(-10, 0, 0))
		b.mi(root, b.box(Vector3(26 * k, 1.2, 6)), b.mat(Color("#8a6238"), "streak", 0.25, Vector3(4, 1, 1), 0.5), c + Vector3(0, 7, 5 * k))
		for x in [-11.0 * k, 11.0 * k]: b.mi(root, b.box(Vector3(1.4, 7, 1.4)), wood, c + Vector3(x, 3.5, 5 * k))
		for j in ([1, 3, 4][w]): b.call("_pot", root, c + Vector3(-9 * k + j * 5.5 * k, 7.6, 5.5 * k), 0.55)
	var fur: ShaderMaterial = b.mat(Color("#9a7a54"), "coarse", 0.3, Vector3.ONE, 0.5)
	for i in [1, 3, 4][w]: b.mi(root, b.lumpy(b.sph(3.2, 10, 6), 0.4, 1300 + i, 0.5), fur, Vector3(-16 + i * 3, 2.4, -4 + i * 2), Vector3.ZERO, Vector3(1.3, 0.7, 1))
	if w >= 1:
		b.mi(root, b.lumpy(b.box(Vector3(6, 5, 5)), 0.3, 1310, 0.3), b.mat(Color("#c4a26a"), "coarse", 0.3), Vector3(16, 2.5, -3))
	if w == 2:
		for i in 3: b.mi(root, b.box(Vector3(4.4, 4.4, 4.4)), _wood(snowy, Color("#8a6038")), Vector3(-20 + i * 1.2, 2.2 + (i / 2) * 4.4, 10 + i * 4.4 - (i / 2) * 6.0), Vector3(0, i * 12, 0))
		barrel(root, Vector3(22, 0, -6), snowy)
		h.banner(root, Vector3(0, 0, -16), 32.0)
	elif w == 0: neglect(root, 18, snowy, 101)
	return root

## The warehouse: a timber storehouse on stilts over footing stones, a ramp to its door,
## sacks and jars; grand, on a stone ground floor under shingles.
func warehouse(w: int, snowy: bool) -> Node3D:
	var holder := Node3D.new()
	var root := Node3D.new()
	root.scale = Vector3.ONE * 1.35 # (it holds five granaries' worth: it should look it)
	holder.add_child(root)
	var wood: ShaderMaterial = _wood(snowy, Color("#6e4b2a"))
	var plank: ShaderMaterial = h.weathered([Color("#6a5643"), Color("#8a6238"), Color("#8a6238")][w], "streak", 0.22, Vector3(4, 1, 1), 0.5, snowy, [0.6, 0.25, 0.1][w], 0.0, 0.3)
	var st: ShaderMaterial = _stone(snowy, Color("#7d776c"))
	var floor_y := 7.0
	if w == 2:
		b.mi(root, b.lumpy(b.box(Vector3(38, 7, 20)), 0.2, 1400, 0.3, true), b.tune(_stone(snowy, Color("#9a958a")), {"stripe_amt": 0.5, "stripe_color": Color("#5a564e"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.2}), Vector3(0, 3.5, 0))
	else:
		for x in [-16.0, -5.5, 5.5, 16.0]:
			for z in [-8.0, 8.0]:
				b.boulder(root, Vector3(x, 0.8, z), 2.0, st, 1400 + int(x * 3 + z))
				b.mi(root, b.cyl(1.0, 1.1, 6, 6), wood, Vector3(x, 3.5, z), Vector3(0, 0, (3.0 if w == 0 and x > 0 else 0.0)))
	b.mi(root, b.box(Vector3(38, 1.4, 20)), plank, Vector3(0, floor_y, 0))
	b.mi(root, b.box(Vector3(36, 11, 18)), plank, Vector3(0, floor_y + 6, 0))
	var post: ShaderMaterial = _wood(snowy, Color("#5a3a20"))
	for x in [-18.0, 18.0]:
		for z in [-9.0, 9.0]: b.mi(root, b.box(Vector3(1.6, 12, 1.6)), post, Vector3(x, floor_y + 6, z))
	for x in [-9.0, 0.0, 9.0]: b.mi(root, b.box(Vector3(1.0, 11, 0.6)), post, Vector3(x, floor_y + 6, 9.3))
	gable(root, Vector3.ZERO, 36.0, 18.0, floor_y + 11.5, 10.0, w, snowy, 1750)
	b.mi(root, b.box(Vector3(6, 8, 0.8)), b.mat(Color("#2a1a0e"), "fine"), Vector3(4, floor_y + 5, 9.4))
	b.segment(root, Vector3(1.5, 0, 22), Vector3(1.5, floor_y, 10), 0.5, wood)
	b.segment(root, Vector3(6.5, 0, 22), Vector3(6.5, floor_y, 10), 0.5, wood)
	for i in 5: b.mi(root, b.box(Vector3(5.6, 0.5, 1.6)), plank, Vector3(4, 1.4 + i * 1.4, 20 - i * 2.4), Vector3(-30, 0, 0))
	sacks(root, Vector3(-14, 0, 14), [2, 4, 6][w], snowy)
	for k in [1, 3, 4][w]: b.call("_pot", root, Vector3(12 + (k % 2) * 4, 0, 14 + (k / 2) * 3), 0.9 - k * 0.08)
	if w == 2:
		barrel(root, Vector3(-20, 0, 6), snowy)
		barrel(root, Vector3(-21, 0, 1), snowy, 0.9)
		h.banner(root, Vector3(-18, 0, -12), 34.0)
	elif w == 0: neglect(root, 24, snowy, 111)
	return holder

## The aurochs pen: a paddock fence round the cattle; run down, gaps in it; grand, a
## thatched byre and a water trough.
func pen(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var wood: ShaderMaterial = _wood(snowy, Color("#7a5530") if w > 0 else Color("#66503a"))
	for i in 18:
		var a := i * TAU / 18
		b.mi(root, b.cyl(0.8, 0.9, 9, 5), wood, Vector3(cos(a) * 30, 4.5, sin(a) * 30), Vector3(0, 0, (i % 3 - 1) * 6.0 if w == 0 else 0.0))
	for hh in [4.0, 7.5]:
		for i in 18:
			if w == 0 and (i + int(hh)) % 5 == 0: continue
			var a := (i + 0.5) * TAU / 18
			b.mi(root, b.cyl(0.45, 0.45, 10.5, 4), wood, Vector3(cos(a) * 30, hh, sin(a) * 30), Vector3(90, -rad_to_deg(a), 0))
	for p in [Vector3(-8, 0, 4), Vector3(9, 0, -5)]:
		var ox: Node3D = b._beast("aurochs", 30.0 + p.x * 9, 0.0, false)
		ox.position = p
		ox.scale = Vector3.ONE * 0.85
		root.add_child(ox)
	if w >= 1:
		b.mi(root, b.lumpy(b.sph(4.0, 12, 7), 0.5, 1760, 0.5), b.mat(Color("#c9a85a"), "streak", 0.3, Vector3(1, 5, 1), 0.55, 0.6 if snowy else 0.0), Vector3(16, 1.4, 12), Vector3.ZERO, Vector3(1.3, 0.6, 1)) # hay
	if w == 2: # a byre and a trough
		var post: ShaderMaterial = _wood(snowy, Color("#5e3d22"))
		for p in [Vector3(-22, 0, -14), Vector3(-22, 0, -2), Vector3(-6, 0, -14), Vector3(-6, 0, -2)]: b.mi(root, b.cyl(0.6, 0.7, 11, 6), post, p + Vector3(0, 5.5, 0))
		gable(root, Vector3(-14, 0, -8), 16.0, 12.0, 11.0, 7.0, 1, snowy, 1770)
		b.mi(root, b.box(Vector3(10, 2.4, 3)), _wood(snowy, Color("#6e4b2a")), Vector3(10, 1.2, 18))
		b.mi(root, b.box(Vector3(9, 0.3, 2.2)), b.mat(Color("#4a6a7a"), "fine", 0.3, Vector3.ONE, 0.2), Vector3(10, 2.3, 18))
	return root

## The tavern (a household's venture): a timber hall under a big roof, benches and barrels
## before it, a sign on a post; grand, shingled and painted, with a second barrel stack.
func tavern(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	walls(root, Vector3(0, 0, -4), Vector3(32, 12, 20), w, snowy)
	var ridge := gable(root, Vector3(0, 0, -4), 32.0, 20.0, 12.0, 13.0, w, snowy, 1780)
	b.mi(root, b.lumpy(b.box(Vector3(3.4, 8, 3.4)), 0.25, 1781, 0.4, true), _stone(snowy, Color("#7d776c")), Vector3(-9, ridge - 2, -6)) # the chimney
	var door := Node3D.new()
	door.position = Vector3(-2, 0, 6.2)
	root.add_child(door)
	h.doorway(door, 7, 9.5, w, _wood(snowy, Color("#4a2f1a")))
	var wood: ShaderMaterial = _wood(snowy, Color("#8a6038"))
	for k in [1, 2, 3][w]: # benches and tables before the door
		var c := Vector3(8 + k * 0.0, 0, 13 + k * 5.5) if k < 2 else Vector3(-12, 0, 15 + (k - 2) * 5)
		b.mi(root, b.box(Vector3(9, 0.7, 3.2)), wood, c + Vector3(0, 3.6, 0))
		for s in [-1, 1]:
			b.mi(root, b.box(Vector3(0.7, 3.6, 2.6)), wood, c + Vector3(s * 3.6, 1.8, 0))
			b.mi(root, b.box(Vector3(9, 0.6, 1.3)), wood, c + Vector3(0, 2.0, s * 3.0))
	for k in [1, 2, 4][w]: barrel(root, Vector3(18 + (k % 2) * 4.2, (k / 2) * 4.3, 2 + (k % 2) * 1.0), snowy)
	# the sign: a post and arm, a board with a painted cup
	var sign_at := Vector3(12, 0, 9)
	b.mi(root, b.cyl(0.6, 0.7, 15, 6), _wood(snowy, Color("#4a2f1a")), sign_at + Vector3(0, 7.5, 0))
	b.segment(root, sign_at + Vector3(0, 14, 0), sign_at + Vector3(3.5, 14, -3.5), 0.35, _wood(snowy, Color("#4a2f1a")))
	var board: ShaderMaterial = b.tune(b.mat(Color("#8a5a32") if w < 2 else Color("#2f4f78"), "streak", 0.3, Vector3(1, 3, 1), 0.4), {"stripe_amt": 0.0 if w == 0 else 0.6, "stripe_color": Color("#d8b040"), "stripe_axis": Vector3(1, 0, 1), "stripe_freq": 0.6})
	b.mi(root, b.box(Vector3(4.6, 3.6, 0.4)), board, sign_at + Vector3(2.2, 11.4, -2.2), Vector3(0, 45, 0))
	if w == 2: h.banner(root, Vector3(-16, 0, -16), 36.0)
	elif w == 0: neglect(root, 22, snowy, 121)
	return root

## The potters' yard (a household's venture): an open thatched shed over the wheel, domed
## kilns, rows of pots drying, a clay pit; grand, a second kiln and a shingled shed.
func potters_yard(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var post: ShaderMaterial = _wood(snowy, Color("#5e3d22"))
	for p in [Vector3(-14, 0, -10), Vector3(-14, 0, 2), Vector3(2, 0, -10), Vector3(2, 0, 2)]: b.mi(root, b.cyl(0.6, 0.7, 11, 6), post, p + Vector3(0, 5.5, 0))
	b.mi(root, b.box(Vector3(14, 0.4, 10)), b.mat(Color("#8a6a4a"), "coarse", 0.3), Vector3(-6, 0.2, -4))
	gable(root, Vector3(-6, 0, -4), 16.0, 12.0, 11.0, 7.0, w, snowy, 1790)
	b.mi(root, b.cyl(2.2, 2.4, 2.6, 12), _wood(snowy, Color("#6e4b2a")), Vector3(-6, 1.3, -4)) # the wheel
	b.mi(root, b.cyl(1.0, 1.4, 1.4, 10), b.mat(Color("#b07048"), "fine", 0.3), Vector3(-6, 3.3, -4))
	var kiln: ShaderMaterial = b.tune(b.mat(Color("#9a6a48"), "coarse", 0.2, Vector3.ONE, 0.5, 0.6 if snowy else 0.0), {"grime": 0.5})
	for i in (2 if w == 2 else 1):
		var c := Vector3(11 + i * 9, 0, -6 + i * 4)
		b.mi(root, b.lumpy(b.sph(5.5, 14, 8), 0.4, 1800 + i, 0.4), kiln, c + Vector3(0, 0.6, 0), Vector3.ZERO, Vector3(1, 1.15, 1))
		b.mi(root, b.box(Vector3(2.6, 2.8, 1.2)), b.flat(Color(1.0, 0.55, 0.2)), c + Vector3(0, 1.6, 5.2))
		b.mi(root, b.cyl(1.0, 1.4, 2.2, 8), kiln, c + Vector3(0, 6.6, 0))
	var n: int = [3, 6, 9][w]
	for i in n: b.call("_pot", root, Vector3(-12 + (i % 5) * 4.2, 0, 10 + int(i / 5) * 4.0), 0.55 + 0.1 * (i % 3))
	b.mi(root, b.lumpy(b.cyl(5, 5, 0.6, 14), 0.3, 1810, 0.4), b.mat(Color("#8a5a3a"), "coarse", 0.3, Vector3.ONE, 0.6), Vector3(14, 0.25, 12)) # the clay pit
	if w == 2: h.banner(root, Vector3(-18, 0, -14), 26.0)
	elif w == 0: neglect(root, 18, snowy, 131)
	return root

## The weavers' hall (a household's venture): a long hall open along its front, looms inside,
## dyed cloth hung out on lines and dye vats; grand, whitewashed and shingled, more colours.
func weavers_hall(w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var length := 46.0
	var depth := 22.0
	b.mi(root, b.lumpy(b.box(Vector3(length, 12, 2)), 0.15, 1820, 0.3), _daub(w, snowy), Vector3(0, 6, -depth / 2)) # the back wall
	for s in [-1, 1]: b.mi(root, b.lumpy(b.box(Vector3(2, 12, depth)), 0.15, 1821, 0.3), _daub(w, snowy), Vector3(s * length / 2, 6, 0))
	var post: ShaderMaterial = _wood(snowy, Color("#4a2f1a"))
	for i in 6: b.mi(root, b.cyl(0.7, 0.8, 13, 6), post, Vector3(-length / 2 + 1 + i * (length - 2) / 5.0, 6.5, depth / 2))
	b.mi(root, b.box(Vector3(length - 2, 0.4, depth - 2)), b.mat(Color("#6a5040"), "coarse", 0.3), Vector3(0, 0.2, 0))
	gable(root, Vector3.ZERO, length, depth, 13.0, 12.0, w, snowy, 1830)
	var cloths := [Color("#b03a2b"), Color("#2f4f78"), Color("#d8b040"), Color("#3d6a3a"), Color("#e6d6a8")]
	for i in [2, 3, 4][w]: # looms under the roof
		var x: float = -length / 2 + 7 + i * 9.0
		for s in [-1, 1]: b.mi(root, b.cyl(0.35, 0.4, 11, 5), post, Vector3(x + s * 3, 5.5, -4))
		b.mi(root, b.box(Vector3(6.4, 0.6, 0.6)), post, Vector3(x, 10.6, -4))
		var cl: ShaderMaterial = b.tune(b.mat(cloths[i % 5], "fine", 0.4, Vector3.ONE, 0.3), {"stripe_amt": 0.7, "stripe_color": cloths[(i + 2) % 5], "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.5})
		b.mi(root, b.box(Vector3(5.6, 5, 0.25)), cl, Vector3(x, 7.6, -4))
	var line_n: int = [1, 2, 3][w]
	for k in line_n: # cloth hung out to dry on lines before the hall
		var z := depth / 2 + 7 + k * 5.0
		for s in [-1, 1]: b.mi(root, b.cyl(0.4, 0.45, 10, 5), post, Vector3(s * 14, 5, z))
		b.segment(root, Vector3(-14, 9.6, z), Vector3(14, 9.6, z), 0.12, post)
		for j in 4:
			var cm: ShaderMaterial = b.mat(cloths[(j + k * 2) % 5] if w > 0 else Color("#b8a888"), "fine", 0.4, Vector3.ONE, 0.35)
			b.mi(root, b.box(Vector3(5, 5.5 - (j % 2), 0.2)), cm, Vector3(-10 + j * 6.6, 6.8, z), Vector3(0, 0, (j % 2) * 3.0 - 1.5))
	for i in [1, 2, 3][w]: # dye vats
		b.mi(root, b.cyl(2.4, 2.0, 3, 12), _wood(snowy, Color("#6e4b2a")), Vector3(length / 2 + 6, 1.5, -6 + i * 6))
		b.mi(root, b.cyl(2.1, 2.1, 0.3, 12), b.mat(cloths[i % 3], "fine", 0.3, Vector3.ONE, 0.2), Vector3(length / 2 + 6, 3.0, -6 + i * 6))
	if w == 2: h.banner(root, Vector3(-length / 2 - 4, 0, -depth / 2), 36.0)
	elif w == 0: neglect(root, 26, snowy, 141)
	return root

## A market (marketplace.gd), at its stage: a few stalls on trodden ground (market), a ring of
## stalls round a well on a square edged with stones (market_square), and under a great roof on
## posts, paved, with stalls all round (grand_market). Each stall has posts, a sloping awning,
## a counter of goods facing the middle; by standing the awnings are faded hides, dyed cloth, or
## striped, and the grand have banners.
func market(t: String, w: int, snowy: bool) -> Node3D:
	var top := Node3D.new()
	var root := Node3D.new()
	root.scale = Vector3.ONE * MARKET_K
	top.add_child(root)
	var st: Dictionary = STALLS[t]
	var n: int = st["at"].size()
	var cloths := [Color("#b03a2b"), Color("#2f4f78"), Color("#c89a38"), Color("#3d6a3a"), Color("#8a4a7a"), Color("#c46a2a")]
	if t != "market": court(root, 33.0, snowy, 1900, deg_to_rad(45.0)) # (the square: a kerb of stones, open toward the viewer)
	if t == "market_square": # (a well in the middle)
		var stone: ShaderMaterial = _stone(snowy)
		b.mi(root, b.lumpy(b.cyl(4.2, 4.6, 3.2, 14), 0.25, 1901, 0.4), stone, Vector3(0, 1.6, 0))
		b.mi(root, b.cyl(3.2, 3.2, 0.4, 12), b.mat(Color("#2a3a44"), "fine", 0.2), Vector3(0, 3.1, 0))
		var post: ShaderMaterial = _wood(snowy, Color("#5e3d22"))
		for sx in [-1, 1]: b.mi(root, b.cyl(0.4, 0.5, 8, 6), post, Vector3(sx * 3.6, 4.5, 0))
		b.mi(root, b.cyl(0.35, 0.35, 8.4, 6), post, Vector3(0, 8.4, 0), Vector3(0, 0, 90))
	if t == "grand_market": # (paving, and a market hall on posts in the middle)
		var pave: ShaderMaterial = _stone(snowy, Color("#a29c90"))
		for i in 30:
			var a := i * 2.399
			var rr := 4.0 + sqrt(float(i)) * 4.3
			b.mi(root, b.lumpy(b.box(Vector3(5.2, 0.5, 4.2)), 0.2, 1910 + i, 0.4, true), pave, Vector3(cos(a) * rr, 0.25, sin(a) * rr), Vector3(0, rad_to_deg(a), 0))
		var hall := Node3D.new()
		hall.rotation_degrees.y = 45.0
		root.add_child(hall)
		var post: ShaderMaterial = _wood(snowy, Color("#4a2f1a"))
		for x in [-8.0, 0.0, 8.0]:
			for z in [-7.0, 7.0]: b.mi(hall, b.cyl(0.7, 0.8, 13, 6), post, Vector3(x, 6.5, z))
		gable(hall, Vector3.ZERO, 20.0, 16.0, 13.0, 7.0, w, snowy, 1920)
		sacks(hall, Vector3(-3, 0, -2), 4, snowy)
		barrel(hall, Vector3(5, 0, 2), snowy)
		h.banner(root, Vector3(-30, 0, 8), 34.0)
		h.banner(root, Vector3(8, 0, -30), 34.0)
	for i in n:
		var p := _stall_model(t, i)
		_stall(root, Vector3(p.x, 0, p.y), rad_to_deg(atan2(-p.x, -p.y)), cloths[(i * 5 + 1) % cloths.size()], w, snowy, 1930 + i, i)
	if t == "market": # (goods laid out on mats in the open, between the stalls)
		var mat_col: ShaderMaterial = b.mat(Color("#a08860"), "coarse", 0.3, Vector3(2, 1, 2), 0.4, 0.6 if snowy else 0.0)
		for q in [Vector3(-4, 0, -8), Vector3(-10, 0, 2)]:
			b.mi(root, b.box(Vector3(7, 0.3, 5)), mat_col, q + Vector3(0, 0.15, 0), Vector3(0, 30, 0))
			b.call("_pot", root, q + Vector3(-1.5, 0.3, 0), 0.45)
			sacks(root, q + Vector3(2.5, -0.6, 0), 1, snowy)
	if w == 0: neglect(root, 30, snowy, 1950)
	elif w == 2 and t != "grand_market": h.banner(root, Vector3(-26, 0, -14), 28.0)
	return top

## One stall at `c`, its counter turned (yaw degrees) toward the middle: four posts, an awning
## sloping back, a counter of goods (pots, cloth, sacks, baskets or hides, by `kind`).
func _stall(root: Node3D, c: Vector3, yaw: float, cloth: Color, w: int, snowy: bool, seed: int, kind: int) -> void:
	var st := Node3D.new()
	st.position = c
	st.rotation_degrees.y = yaw
	root.add_child(st)
	var sn := 0.6 if snowy else 0.0
	var wood: ShaderMaterial = _wood(snowy, Color("#7a5530"))
	for x in [-7.0, 7.0]:
		b.segment(st, Vector3(x, 0, 4.5), Vector3(x, 13, 4.5), 0.6, wood)
		b.segment(st, Vector3(x, 0, -4.5), Vector3(x, 10, -4.5), 0.6, wood)
	var col: Color = [Color("#8a7458"), cloth, cloth][w]
	var awning: ShaderMaterial = b.mat(col, "coarse", 0.12, Vector3(1, 3, 1), 0.5, sn)
	if w == 2: awning = b.tune(awning, {"stripe_amt": 0.85, "stripe_color": Color("#e8d8a8"), "stripe_axis": Vector3(1, 0, 0), "stripe_freq": 0.7})
	if w == 0: awning = b.tune(awning, {"grime": 0.5})
	b.mi(st, b.lumpy(b.box(Vector3(17, 0.8, 12)), 0.3 if w == 0 else 0.1, seed, 0.3), awning, Vector3(0, 11.8, 0.4), Vector3(-14, 0, 0))
	b.mi(st, b.box(Vector3(14, 1.0, 3.6)), b.mat(Color("#8a6238"), "streak", 0.25, Vector3(4, 1, 1), 0.5), Vector3(0, 5.2, 4.6))
	for x in [-6.0, 6.0]: b.mi(st, b.box(Vector3(1.2, 5, 1.2)), wood, Vector3(x, 2.5, 4.6))
	var goods: int = [1, 2, 3][w]
	match kind % 5:
		0:
			for j in goods + 1: b.call("_pot", st, Vector3(-4.5 + j * 3.2, 5.7, 4.6), 0.4)
		1:
			for j in goods + 1:
				var cl: ShaderMaterial = b.mat([Color("#b03a2b"), Color("#2f4f78"), Color("#d8b040"), Color("#e6d6a8")][(j + seed) % 4], "fine", 0.4, Vector3.ONE, 0.3)
				b.mi(st, b.cyl(0.9, 0.9, 3.4, 8), cl, Vector3(-4.5 + j * 3.0, 6.6, 4.6), Vector3(0, 0, 90))
		2: sacks(st, Vector3(-1, 4.6, 4.6), goods + 1, snowy)
		3:
			var bk: ShaderMaterial = b.mat(Color("#b8945a"), "streak", 0.3, Vector3(1, 3, 1), 0.5)
			for j in goods + 1:
				b.mi(st, b.cyl(1.5, 1.1, 1.8, 10), bk, Vector3(-4.5 + j * 3.2, 6.6, 4.6))
				b.mi(st, b.sph(1.2, 8, 5), b.mat([Color("#c0392b"), Color("#d8a030"), Color("#6a8a3a")][j % 3], "fine", 0.3), Vector3(-4.5 + j * 3.2, 7.6, 4.6), Vector3.ZERO, Vector3(1, 0.5, 1))
		4:
			var fur: ShaderMaterial = b.mat(Color("#9a7a54"), "coarse", 0.3, Vector3.ONE, 0.5)
			for j in goods: b.mi(st, b.lumpy(b.sph(2.4, 10, 6), 0.4, seed + j, 0.5), fur, Vector3(-3 + j * 3.4, 6.2, 4.4), Vector3.ZERO, Vector3(1.3, 0.5, 1))
	if w >= 1: b.mi(st, b.lumpy(b.box(Vector3(4, 3.5, 3.5)), 0.3, seed + 7, 0.3), b.mat(Color("#c4a26a"), "coarse", 0.3), Vector3(5, 1.75, -2)) # (a crate of stock behind the counter)
