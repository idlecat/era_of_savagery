## The homes of the village and the things of a family's trade, for the sprite baker
## (art_baker.gd, whose materials and primitives these models are built from).
##
## A home is baked for each era style (1 hide tent, 2 daub-and-thatch round hut, 3 timber
## longhouse), size and standing of the family that owns it (society.gd standing(): 0 poor,
## 1 middling, 2 well-off), like AoE2's buildings: courses of weathered thatch, timber and
## daub, stone footings, and the clutter of a lived-in yard. The poor's homes sag, are
## patched and grown with moss; the well-off's are whitewashed, painted, shingled and have
## a store of their own. A family's trade (config/looks.json trades) is a separate small
## sprite set by the door (trade_<id>), drawn by world_view._trade_prop().
extends RefCounted

const STANDINGS := 3
## The trade props baked (config/looks.json maps careers to them).
const TRADES := ["hunter", "gatherer", "farmer", "fisher", "woodcutter", "healer", "potter", "weaver", "cook",
	"toolmaker", "stonecutter", "builder", "shaman", "artisan", "herder", "warrior", "scout"]
const HOME_SIZES := {1: 224, 2: 256, 3: 320}

var b # the baker

func _init(baker) -> void:
	b = baker

## Bake jobs: every home by style, size, standing and snow, and every trade prop.
func jobs() -> Array:
	var out: Array = []
	for snowy in [false, true]:
		var sfx := "_snow" if snowy else ""
		for big in [false, true]:
			for st in [1, 2, 3]:
				for w in STANDINGS:
					out.append({"key": "%shome%d_w%d%s" % ["large_" if big else "", st, w, sfx], "size": HOME_SIZES[st] + (32 if big else 0), "lift": 18.0,
						"build": home.bind(st, big, w, snowy)})
		for t in TRADES:
			out.append({"key": "trade_%s%s" % [t, sfx], "size": 112, "lift": 8.0, "build": trade.bind(t, snowy)})
	return out

func home(style: int, big: bool, w: int, snowy: bool) -> Node3D:
	match style:
		1: return tent(big, w, snowy)
		2: return round_hut(big, w, snowy)
	return longhouse(big, w, snowy)

# ------------------------------------------------------------------ shared pieces
## A material with weathering: grime (dark blotches) and moss on its upper faces.
func weathered(col: Color, tex: String, sc: float, stretch: Vector3, contrast: float, snowy: bool, grime: float, moss := 0.0, snow := 0.6) -> ShaderMaterial:
	var m: ShaderMaterial = b.mat(col, tex, sc, stretch, contrast, snow if snowy else 0.0)
	return b.tune(m, {"grime": grime, "moss": moss})

## Thatch by standing: the poor's old and dark with moss, the well-off's fresh and golden.
func thatch(w: int, snowy: bool, col := Color("#9e8656"), streak := Vector3(1, 7, 1)) -> ShaderMaterial:
	var c: Color = [col.darkened(0.22).lerp(Color("#76705a"), 0.4), col, col.lightened(0.04)][w]
	return weathered(c, "streak", 0.22, streak, 0.8, snowy, [0.6, 0.35, 0.18][w], [0.7, 0.25, 0.0][w], 0.85)

## A mesh placed on a surface: its local +z along `nrm` (patches, painted discs, shields).
func stick(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, nrm: Vector3, sc := Vector3.ONE) -> MeshInstance3D:
	var n: MeshInstance3D = b.mi(parent, mesh, m, pos)
	var up := Vector3.UP if absf(nrm.normalized().y) < 0.95 else Vector3.FORWARD
	n.basis = Basis.looking_at(-nrm.normalized(), up).scaled(sc)
	return n

## A cone or frustum roof laid in `courses` overlapping rings of thatch from radius r_eave at
## y0 up to a point at y0 + hgt, each course's lower edge a lumpy lip (the stepped look of
## AoE2's thatch), bound with rope rings where they meet.
func cone_roof(root: Node3D, y0: float, r_eave: float, hgt: float, w: int, snowy: bool, seed: int, courses := 3) -> void:
	var th := thatch(w, snowy)
	var rope: ShaderMaterial = b.mat(Color("#7a6038"), "streak", 0.3, Vector3(4, 1, 1), 0.4, 0.4 if snowy else 0.0)
	for i in courses:
		var t0 := float(i) / courses
		var t1 := float(i + 1) / courses
		var rb := r_eave * (1.0 - t0 * 0.92)
		var rt := r_eave * (1.0 - t1 * 0.92) * (0.82 if i < courses - 1 else 0.15)
		var h := hgt / courses * (1.3 if i < courses - 1 else 1.15)
		var cy := y0 + t0 * hgt + h / 2 - (0.6 if i > 0 else 0.0)
		b.mi(root, b.lumpy(b.cyl(rt, rb, h, 30, 6), [1.2, 0.8, 0.5][w] + 0.3, seed + i, 0.2), th if i % 2 == 0 or w == 0 else thatch(w, snowy, Color("#a68d5c")), Vector3(0, cy, 0))
		if i > 0 and w > 0: # a rope binding where the courses meet
			var tor := TorusMesh.new()
			tor.inner_radius = rb - 0.3
			tor.outer_radius = rb + 0.3
			tor.rings = 24
			tor.ring_segments = 5
			b.mi(root, tor, rope, Vector3(0, y0 + t0 * hgt + 0.2, 0))
	# the eave's fringe of hanging tufts
	var n := int(r_eave * 1.3)
	var fr := thatch(w, snowy, Color("#8f7444"))
	for i in n:
		if w == 0 and i % 5 == 2: continue # (gaps where it has rotted)
		var a := (i + 0.5) * TAU / n
		b.mi(root, b.cyl(1.4, 0.0, 3.6 + (i % 3) * 0.7, 5), fr, Vector3(cos(a) * r_eave * 0.99, y0 - 1.2, sin(a) * r_eave * 0.99), Vector3(0, -rad_to_deg(a), 0))

## The top of a cone roof: a crooked stick (poor), a bound knot (middling), a carved finial
## with a painted ball and horns (well-off).
func finial(root: Node3D, y: float, w: int, snowy: bool) -> void:
	var wood: ShaderMaterial = b.mat(Color("#5e3d22"), "streak", 0.2, Vector3(1, 4, 1), 0.5)
	match w:
		0: b.segment(root, Vector3(0, y - 2, 0), Vector3(1.6, y + 5, 0.6), 0.45, wood)
		1:
			b.mi(root, b.cyl(1.2, 1.9, 3.5, 7), b.mat(Color("#8a6a30"), "streak", 0.3, Vector3(1, 3, 1), 0.5, 0.6 if snowy else 0.0), Vector3(0, y + 1, 0))
			b.mi(root, b.cyl(0.4, 0.5, 6, 5), wood, Vector3(0, y + 4, 0))
		2:
			b.mi(root, b.cyl(0.7, 0.9, 9, 6), wood, Vector3(0, y + 4, 0))
			b.mi(root, b.sph(1.6, 10, 6), b.mat(Color("#b8402c"), "fine", 0.3, Vector3.ONE, 0.25), Vector3(0, y + 8.5, 0))
			var horn: ShaderMaterial = b.mat(Color("#e6dcc4"), "fine", 0.3, Vector3.ONE, 0.25)
			for s in [-1, 1]: b.limb(root, [Vector3(0, y + 9.5, 0), Vector3(s * 1.8, y + 11.5, 0.3), Vector3(s * 2.3, y + 14, 0.6)], [0.5, 0.4, 0.1], horn, 6)

## A tall pole with a cloth banner (the well-off): the banner's colour is the family's own
## cloth tint in the game, so here a warm red with a pale band.
func banner(root: Node3D, pos: Vector3, h: float, col := Color("#a8322a")) -> void:
	var wood: ShaderMaterial = b.mat(Color("#5e3d22"), "streak", 0.2, Vector3(1, 4, 1), 0.5)
	b.mi(root, b.cyl(0.45, 0.6, h, 6), wood, pos + Vector3(0, h / 2, 0))
	b.segment(root, pos + Vector3(0, h - 0.8, 0), pos + Vector3(4.6, h - 0.8, -4.6), 0.35, wood)
	var cloth: ShaderMaterial = b.tune(b.mat(col, "coarse", 0.3, Vector3.ONE, 0.3), {"stripe_amt": 0.8, "stripe_color": Color("#e8d8a8"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 0.55})
	b.mi(root, b.box(Vector3(6.2, 9, 0.3)), cloth, pos + Vector3(2.4, h - 5.6, -2.4), Vector3(0, 45, -3))

## The dark opening of a door, a frame of posts and lintel, and a curtain, facing +z of `at`.
func doorway(at: Node3D, wd: float, ht: float, w: int, post: Material) -> void:
	b.mi(at, b.box(Vector3(wd, ht, 2.0)), b.mat(Color("#1c120a"), "fine"), Vector3(0, ht / 2, 0.2))
	var frame: Material = post
	if w == 2: frame = b.tune(b.mat(Color("#9a3a26"), "streak", 0.2, Vector3(1, 4, 1), 0.4), {"stripe_amt": 0.7, "stripe_color": Color("#e7dcc0"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.6})
	for side in [-1, 1]: b.mi(at, b.cyl(0.65, 0.7, ht + 0.8, 6), frame, Vector3(side * (wd / 2 + 0.6), ht / 2 + 0.2, 0.6))
	b.mi(at, b.box(Vector3(wd + 3.2, 1.3, 1.5)), frame, Vector3(0, ht + 0.6, 0.6))
	var cur_col: Color = [Color("#6e5a44"), Color("#a07a50"), Color("#3e5f8c")][w]
	b.mi(at, b.box(Vector3(wd * 0.48, ht * 0.82, 0.3)), b.mat(cur_col, "coarse", 0.3, Vector3.ONE, 0.4), Vector3(-wd * 0.24, ht * 0.5, 0.9), Vector3(0, 0, -5))

## A raised store on four stilts with a little thatched cone (the well-off keep their own).
func store_hut(root: Node3D, pos: Vector3, snowy: bool) -> void:
	var at := Node3D.new()
	at.position = pos
	root.add_child(at)
	var post: ShaderMaterial = b.mat(Color("#5e3d22"), "streak", 0.2, Vector3(1, 4, 1), 0.5)
	for i in 4:
		var a := i * TAU / 4 + PI / 4
		b.mi(at, b.cyl(0.5, 0.6, 5, 5), post, Vector3(cos(a) * 3.6, 2.5, sin(a) * 3.6))
		b.mi(at, b.cyl(1.0, 0.6, 0.8, 7), b.mat(Color("#8b877d"), "coarse", 0.3), Vector3(cos(a) * 3.6, 4.9, sin(a) * 3.6)) # (rat stones)
	b.mi(at, b.cyl(5.2, 5.2, 0.8, 12), post, Vector3(0, 5.6, 0))
	b.mi(at, b.lumpy(b.cyl(4.6, 4.6, 5, 14, 3), 0.25, 701, 0.4), b.mat(Color("#c9b693"), "coarse", 0.15, Vector3.ONE, 0.45), Vector3(0, 8.4, 0))
	b.mi(at, b.lumpy(b.cyl(0.3, 6.6, 7, 16, 4), 0.5, 702, 0.3), thatch(2, snowy), Vector3(0, 14.2, 0))

## A low trodden circle of stones round a little fire pit (the poor cook outside).
func fire_pit(root: Node3D, pos: Vector3, snowy: bool) -> void:
	var st: ShaderMaterial = b.mat(Color("#7d786e"), "coarse", 0.3, Vector3.ONE, 0.5, 0.6 if snowy else 0.0)
	for i in 7:
		var a := i * TAU / 7
		b.boulder(root, pos + Vector3(cos(a) * 3.2, 0.5, sin(a) * 3.2), 1.1, st, 900 + i, 0.7)
	b.mi(root, b.cyl(2.4, 2.4, 0.2, 10), b.mat(Color("#2c2622"), "coarse", 0.3), pos + Vector3(0, 0.15, 0))
	var lg: ShaderMaterial = b.mat(Color("#3e2a16"), "streak", 0.2, Vector3(4, 1, 1))
	b.mi(root, b.cyl(0.5, 0.5, 5, 5), lg, pos + Vector3(0, 0.7, 0), Vector3(0, 30, 80))
	b.mi(root, b.cyl(0.5, 0.5, 5, 5), lg, pos + Vector3(0, 0.9, 0), Vector3(0, -50, 80))

# ------------------------------------------------------------------ style 1: the hide tent
func tent(big: bool, w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var r: float = (22.0 if big else 17.0) * [0.94, 1.0, 1.06][w]
	var h: float = (36.0 if big else 30.0) * [0.92, 1.0, 1.1][w]
	var hide_col: Color = [Color("#8d7658"), Color("#b28c60"), Color("#d2b088")][w]
	var hide := weathered(hide_col, "coarse", 0.1, Vector3(1, 3, 1), 0.55, snowy, [0.55, 0.28, 0.12][w], [0.35, 0.0, 0.0][w])
	var body := Node3D.new() # (the poor's sags and leans)
	if w == 0: body.rotation_degrees = Vector3(2.5, 0, -3)
	root.add_child(body)
	b.mi(body, b.lumpy(b.cyl(0.6, r, h, 26, 9), [0.9, 0.4, 0.3][w], 34, 0.22), hide, Vector3(0, h / 2, 0))
	var slope := atan2(r, h)
	var nrm_at := func(a: float) -> Vector3: return Vector3(cos(a) * cos(slope), sin(slope), sin(a) * cos(slope))
	var on_cone := func(a: float, y: float, out := 0.25) -> Vector3:
		var ry: float = r * (1.0 - y / h) + 0.6 * y / h + out
		return Vector3(cos(a) * ry, y, sin(a) * ry)
	var seam: ShaderMaterial = b.mat(hide_col.darkened(0.4), "fine", 0.3)
	var ns: int = [4, 6, 8][w]
	for i in ns: # sewn seams up the hide panels
		var a := (i + 0.5) * TAU / ns
		b.segment(body, on_cone.call(a, 0.2, 0.35), on_cone.call(a, h - 0.6, 0.35), 0.32, seam)
	if w == 0: # patches of other, darker and paler hides
		var pc := [Color("#6c5a44"), Color("#a3906c"), Color("#5a4a3a")]
		for i in 4:
			var a := 0.4 + i * 0.75
			var y: float = h * (0.2 + 0.15 * (i % 3))
			stick(body, b.box(Vector3(5.5 - i * 0.6, 4.5, 0.5)), b.mat(pc[i % 3], "coarse", 0.2, Vector3.ONE, 0.55), on_cone.call(a, y, 0.3), nrm_at.call(a))
	else: # painted bands of ochre and black round the hide, a sun over the door for the well-off
		var band: ShaderMaterial = b.tune(b.mat(Color("#a8452a"), "coarse", 0.2, Vector3.ONE, 0.35), {"stripe_amt": 0.9, "stripe_color": Color("#2a1e16"), "stripe_axis": Vector3(1, 0, 0), "stripe_freq": 1.3})
		var bands: Array = [[0.16, 0.22]] if w == 1 else [[0.14, 0.21], [0.5, 0.54]]
		for bd in bands:
			var y0: float = h * bd[0]
			var y1: float = h * bd[1]
			b.mi(body, b.cyl(r * (1 - y1 / h) + 0.4, r * (1 - y0 / h) + 0.4, y1 - y0, 28), band, Vector3(0, (y0 + y1) / 2, 0))
		if w == 2:
			var a := PI / 2 - 0.05
			stick(body, b.cyl(3.4, 3.4, 0.4, 16), b.mat(Color("#e0b040"), "fine", 0.3, Vector3.ONE, 0.2), on_cone.call(a, h * 0.36, 0.4), nrm_at.call(a), Vector3(1, 1, 1)).rotate_object_local(Vector3.RIGHT, PI / 2)
	# the poles crossing out of the smoke hole
	var pole: ShaderMaterial = b.mat(Color("#5e3d22"), "streak", 0.2, Vector3(1, 4, 1), 0.5)
	var np: int = [4, 6, 9][w]
	for i in np:
		var a := i * TAU / np + 0.3
		var top := Vector3(cos(a) * (2.6 + w), h + 8.0 + w * 2.5 + (i % 2) * 1.5, sin(a) * (2.6 + w))
		b.segment(body, Vector3(cos(a) * 0.8, h - 4, sin(a) * 0.8), top, 0.45, pole)
		if w == 2 and i % 3 == 0: # streamers of dyed cloth from the pole tips
			b.mi(body, b.box(Vector3(0.25, 5, 1.2)), b.mat([Color("#b03a2b"), Color("#3e5f8c"), Color("#d8b040")][i / 3 % 3], "fine", 0.3), top + Vector3(0.6, -2.6, 0.6), Vector3(0, rad_to_deg(-a), 12))
	# the door: an opening, a flap thrown back, a pole across
	b.mi(body, b.box(Vector3(7.5, h * 0.42, 1.4)), b.mat(Color("#20140a"), "fine"), on_cone.call(PI / 2, h * 0.2, -0.3) + Vector3(0, 0, 0), Vector3(-rad_to_deg(slope), 0, 0))
	b.mi(body, b.box(Vector3(5, h * 0.38, 0.6)), hide, on_cone.call(PI / 2 - 0.3, h * 0.19, 0.5), Vector3(-rad_to_deg(slope), 20, -10))
	# stones holding the hem down
	var stone: ShaderMaterial = b.mat(Color("#8b877d"), "coarse", 0.25, Vector3.ONE, 0.5, 0.6 if snowy else 0.0)
	var nst: int = [7, 12, 14][w]
	for i in nst:
		var a := i * TAU / nst + 0.2
		if absf(a - PI / 2) < 0.35: continue
		b.boulder(root, Vector3(cos(a) * (r + 0.6), 0.8, sin(a) * (r + 0.6)), 1.6, stone, 40 + i, 0.7, i * 30)
	match w:
		0:
			fire_pit(root, Vector3(-r * 0.2, 0, r + 7), snowy)
			b.call("_pot", root, Vector3(r * 0.7, 0, r * 0.7), 0.7)
		1:
			b.call("_drying_rack", root, Vector3(-r - 6, 0, 4), 70)
			b.call("_woodpile", root, Vector3(r + 2, 0, -8), 20)
		2:
			b.call("_drying_rack", root, Vector3(-r - 6, 0, 4), 70)
			b.call("_drying_rack", root, Vector3(-r - 3, 0, -10), 40)
			b.call("_woodpile", root, Vector3(r + 2, 0, -8), 20)
			# a fur laid before the door, a small storage tent beside
			b.mi(root, b.lumpy(b.box(Vector3(9, 0.6, 7)), 0.4, 611, 0.4), b.mat(Color("#5e4634"), "coarse", 0.3, Vector3.ONE, 0.6, 0.6 if snowy else 0.0), Vector3(1, 0.4, r + 5), Vector3(0, 12, 0))
			var small := weathered(hide_col.darkened(0.08), "coarse", 0.1, Vector3(1, 3, 1), 0.5, snowy, 0.15)
			b.mi(root, b.lumpy(b.cyl(0.5, 7, 13, 16, 4), 0.25, 612, 0.3), small, Vector3(-r * 0.35, 6.5, -r - 6))
			b.call("_pot", root, Vector3(r * 0.75, 0, r * 0.55), 0.9)
			b.call("_pot", root, Vector3(r * 0.75 + 4, 0, r * 0.55 - 2.5), 0.7)
	return root

# ------------------------------------------------------------------ style 2: the round hut
func round_hut(big: bool, w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var r := 25.0 if big else 19.0
	var wh := (13.0 if big else 11.0) + (1.0 if w == 2 else 0.0)
	var rh: float = (31.0 if big else 25.0) * [0.92, 1.0, 1.05][w]
	var wall_col: Color = [Color("#80654a"), Color("#a3815a"), Color("#e2d6bc")][w]
	var wall := weathered(wall_col, "coarse", 0.12, Vector3.ONE, [0.6, 0.55, 0.3][w], snowy, [0.55, 0.3, 0.15][w], 0.0, 0.0)
	var post: ShaderMaterial = b.mat(Color("#5e3d22"), "streak", 0.2, Vector3(1, 4, 1), 0.5)
	b.mi(root, b.lumpy(b.cyl(r, r + 0.6, wh, 32, 4), [0.7, 0.45, 0.2][w], 33, 0.3), wall, Vector3(0, wh / 2, 0))
	# the footing: bare earth (poor), a clay plinth (middling), a ring of fitted stones (well-off)
	if w == 1:
		b.mi(root, b.cyl(r + 0.8, r + 1.1, 1.6, 24), b.mat(Color("#7a6040"), "coarse", 0.2), Vector3(0, 0.8, 0))
	elif w == 2:
		var stone: ShaderMaterial = b.mat(Color("#948f84"), "coarse", 0.25, Vector3.ONE, 0.55, 0.5 if snowy else 0.0)
		var n := int(r * 1.6)
		for i in n:
			var a := i * TAU / n
			b.boulder(root, Vector3(cos(a) * (r + 0.6), 1.4, sin(a) * (r + 0.6)), 2.0, stone, 300 + i, 0.75, i * 23)
		# an ochre dado and a painted frieze of zigzags under the eaves
		b.mi(root, b.cyl(r + 0.35, r + 0.6, 3.2, 32), b.mat(Color("#a54a2c"), "coarse", 0.2, Vector3.ONE, 0.3), Vector3(0, 3.6, 0))
		b.mi(root, b.cyl(r + 0.3, r + 0.35, 2.0, 40), b.tune(b.mat(Color("#2e2620"), "fine", 0.2, Vector3.ONE, 0.2), {"stripe_amt": 1.0, "stripe_color": Color("#a54a2c"), "stripe_axis": Vector3(1, 0, 1), "stripe_freq": 0.9}), Vector3(0, wh - 1.8, 0))
	# wall posts (the wattle's frame), fewer and crooked for the poor
	var nposts: int = [7, 10, 0][w]
	for i in nposts:
		var a := i * TAU / nposts + 0.15
		b.mi(root, b.cyl(0.8, 0.9, wh + 1, 5), post, Vector3(cos(a) * (r + 0.3), wh / 2, sin(a) * (r + 0.3)), Vector3(0, 0, (i % 3 - 1) * 3.0 if w == 0 else 0.0))
	if w == 0: # cracks in the daub showing the wattle
		var wattle: ShaderMaterial = b.mat(Color("#5a4228"), "streak", 0.3, Vector3(4, 1, 1), 0.5)
		for i in 4:
			var a := 0.2 + i * 0.55
			stick(root, b.box(Vector3(3.5, 2.4, 0.4)), wattle, Vector3(cos(a) * (r + 0.4), wh * (0.35 + 0.12 * (i % 3)), sin(a) * (r + 0.4)), Vector3(cos(a), 0, sin(a)))
	cone_roof(root, wh, r * 1.24, rh, w, snowy, 31 + w * 7, 2 if w == 0 else 3)
	finial(root, wh + rh, w, snowy)
	if w == 0: # a hole in the roof, patched with a hide; a prop holding the eave up
		var a := 0.5
		var y: float = wh + rh * 0.35
		var rr := r * 1.24 * (1.0 - 0.35 * 0.92) + 0.6
		stick(root, b.box(Vector3(6, 5, 0.6)), b.mat(Color("#6c5844"), "coarse", 0.2, Vector3.ONE, 0.5), Vector3(cos(a) * rr, y, sin(a) * rr), Vector3(cos(a), 0.9, sin(a)))
		b.segment(root, Vector3(cos(-0.3) * (r + 7), 0, sin(-0.3) * (r + 7)), Vector3(cos(-0.3) * (r * 1.15), wh + 0.5, sin(-0.3) * (r * 1.15)), 0.5, post)
	# the door, facing the camera
	var door_a := deg_to_rad(45.0)
	var door := Node3D.new()
	door.position = Vector3(cos(door_a) * (r + 0.4), 0, sin(door_a) * (r + 0.4))
	door.rotation_degrees.y = -rad_to_deg(door_a) + 90
	root.add_child(door)
	doorway(door, 6.5, 9.5 + w * 0.5, w, post)
	match w:
		0:
			fire_pit(root, Vector3(-r * 0.15, 0, r + 8), snowy)
			b.call("_pot", root, Vector3(r * 0.8, 0, -r * 0.3), 0.75)
		1:
			b.call("_woodpile", root, Vector3(r * 0.85, 0, -r * 0.6), 40)
			b.call("_pot", root, Vector3(-r * 0.2, 0, r + 4))
			b.call("_pot", root, Vector3(-r * 0.2 - 4.5, 0, r + 2.5), 0.8)
		2:
			b.call("_woodpile", root, Vector3(r * 0.9, 0, -r * 0.55), 40)
			store_hut(root, Vector3(-(r + 12) * 0.72, 0, (r + 12) * 0.7), snowy) # (left of the hut as seen: a yard spot of its own)
			banner(root, Vector3(r * 0.3, 0, -r - 4), wh + rh + 6)
			b.call("_pot", root, Vector3(-r * 0.15, 0, r + 4), 1.1)
			b.call("_pot", root, Vector3(-r * 0.15 - 4.5, 0, r + 2.5), 0.85)
			b.call("_pot", root, Vector3(-r * 0.15 - 1.5, 0, r + 7.5), 0.7)
	return root

# ------------------------------------------------------------------ style 3: the longhouse
func longhouse(big: bool, w: int, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var r := 26.0 if big else 20.0
	var length := r * 2.5
	var depth := r * 1.4
	var sn := 0.5 if snowy else 0.0
	var stone: ShaderMaterial = b.mat(Color("#8f8b82"), "coarse", 0.2, Vector3.ONE, 0.6, sn)
	var stone2: ShaderMaterial = b.mat(Color("#77736b"), "coarse", 0.2, Vector3.ONE, 0.6, sn)
	var plank_col: Color = [Color("#6a5643"), Color("#8a5f3a"), Color("#7c5232")][w]
	var plank_a := weathered(plank_col, "streak", 0.16, Vector3(1, 6, 1), 0.6, snowy, [0.6, 0.3, 0.15][w], 0.0, 0.0)
	var plank_b := weathered(plank_col.darkened(0.12), "streak", 0.16, Vector3(1, 6, 1), 0.6, snowy, [0.6, 0.3, 0.15][w], 0.0, 0.0)
	var beam: ShaderMaterial = b.mat(Color("#4a2f1a"), "streak", 0.16, Vector3(6, 1, 1), 0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 55 + w
	var wall_h := 14.0 + (2.0 if w == 2 else 0.0)
	var base_y := 3.0 if w > 0 else 1.6
	# the footing: a stone course (the poor's on bare boulders)
	if w > 0: b.mi(root, b.box(Vector3(length + 4, 3, depth + 4)), stone2, Vector3(0, 1.5, 0))
	for side in [-1, 1]:
		for i in int(length / 5.5):
			if w == 0 and i % 2 == 1: continue
			var x := -length / 2 + 2.5 + i * 5.5
			b.boulder(root, Vector3(x, base_y + 0.4, side * (depth / 2 + 2.2)), 2.9, stone if i % 2 == 0 else stone2, 60 + i * 2 + side, 0.7, rng.randf_range(0, 90))
	var wy := base_y + wall_h / 2
	if w == 2: # well-off: a masonry lower storey, a whitewashed and timber-framed upper one
		var mas: ShaderMaterial = b.tune(b.mat(Color("#9a958a"), "coarse", 0.25, Vector3.ONE, 0.6, sn), {"stripe_amt": 0.5, "stripe_color": Color("#5a564e"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.2})
		b.mi(root, b.box(Vector3(length, 6, depth)), mas, Vector3(0, base_y + 3, 0))
		var plaster := weathered(Color("#e4d9c0"), "coarse", 0.12, Vector3.ONE, 0.3, snowy, 0.12, 0.0, 0.0)
		b.mi(root, b.box(Vector3(length - 0.6, wall_h - 6, depth - 0.6)), plaster, Vector3(0, base_y + 6 + (wall_h - 6) / 2, 0))
		var fy0 := base_y + 6.0
		var fy1 := base_y + wall_h
		for side in [-1, 1]: # posts, a rail, and braces in alternate panels
			var z: float = side * (depth / 2 + 0.2)
			var n := int(length / 7.0)
			for i in n + 1:
				var x := -length / 2 + i * length / n
				b.mi(root, b.box(Vector3(1.2, fy1 - fy0, 0.8)), beam, Vector3(x, (fy0 + fy1) / 2, z))
				if i < n and i % 2 == 0:
					var x2 := x + length / n
					b.segment(root, Vector3(x, fy0, z), Vector3(x2, fy1, z), 0.45, beam)
			b.mi(root, b.box(Vector3(length + 1, 1.1, 0.9)), beam, Vector3(0, fy0, z))
			b.mi(root, b.box(Vector3(length + 1, 1.1, 0.9)), beam, Vector3(0, fy1, z))
		for ex in [-1, 1]:
			var x: float = ex * (length / 2 + 0.2)
			for k in 3: b.mi(root, b.box(Vector3(0.8, fy1 - fy0, 1.2)), beam, Vector3(x, (fy0 + fy1) / 2, -depth / 2 + depth * (k / 2.0)))
			b.segment(root, Vector3(x, fy0, -depth / 2), Vector3(x, fy1, 0), 0.45, beam)
			b.segment(root, Vector3(x, fy0, depth / 2), Vector3(x, fy1, 0), 0.45, beam)
	else: # vertical planks on a sill beam, corner posts
		b.mi(root, b.box(Vector3(length - 1, wall_h, depth - 1)), plank_b, Vector3(0, wy, 0))
		var n := int(length / 3.4)
		for side in [-1, 1]:
			for i in n:
				var x := -length / 2 + 1.7 + i * 3.4
				var tilt := rng.randf_range(-0.8, 0.8) * (3.0 if w == 0 else 1.0)
				var ph := wall_h - (rng.randf_range(0, 1.6) if w == 0 else 0.0)
				b.mi(root, b.box(Vector3(3.1, ph, 0.9)), plank_a if i % 2 == 0 else plank_b, Vector3(x, base_y + ph / 2, side * depth / 2), Vector3(0, 0, tilt))
			b.mi(root, b.box(Vector3(length + 1, 1.4, 1.6)), beam, Vector3(0, base_y + 2, side * (depth / 2 + 0.3)))
		for ex in [-1, 1]: # plank gable ends
			for i in int(depth / 3.4):
				var z := -depth / 2 + 1.7 + i * 3.4
				b.mi(root, b.box(Vector3(0.9, wall_h, 3.1)), plank_a if i % 2 == 0 else plank_b, Vector3(ex * length / 2, wy, z))
	for sx in [-1, 1]:
		for sz in [-1, 1]: b.mi(root, b.box(Vector3(2.4, wall_h + 2, 2.4)), beam, Vector3(sx * length / 2, base_y + (wall_h + 2) / 2, sz * depth / 2))
	# the roof
	var eave_y := base_y + wall_h + 0.5
	var ridge_h := 21.0 + w
	var half := depth / 2 + 5
	var slope := atan2(ridge_h, half)
	var ridge_y := eave_y + ridge_h
	if w == 2: # shingles in courses, each a row of boards (the joints painted by stripes)
		var gable: ShaderMaterial = b.mat(Color("#6a4630"), "streak", 0.18, Vector3(6, 1, 1), 0.5)
		var pr := PrismMesh.new()
		pr.size = Vector3(depth + 9.4, ridge_h - 0.6, length + 6)
		b.mi(root, pr, gable, Vector3(0, eave_y + (ridge_h - 0.6) / 2, 0), Vector3(0, 90, 0))
		var rows := 9
		var run := sqrt(half * half + ridge_h * ridge_h)
		for side in [-1, 1]:
			for k in rows:
				var t := (k + 0.5) / rows
				var col := Color("#7a4a30").lerp(Color("#5e3a26"), float(k % 2)) if k % 3 != 1 else Color("#6e4430")
				var sh: ShaderMaterial = b.tune(b.mat(col, "streak", 0.2, Vector3(1, 1, 5), 0.5, 0.45 if snowy else 0.0), {"stripe_amt": 0.6, "stripe_color": Color("#2a1a10"), "stripe_axis": Vector3(1, 0, 0), "stripe_freq": 1.4 + 0.1 * k, "grime": 0.2})
				var pos := Vector3(0, ridge_y - t * ridge_h + 0.9, side * t * half)
				b.mi(root, b.box(Vector3(length + 9, 0.9, run / rows * 1.35)), sh, pos, Vector3(rad_to_deg(slope) * side, 0, 0))
		b.mi(root, b.cyl(1.4, 1.4, length + 10, 8), beam, Vector3(0, ridge_y + 0.8, 0), Vector3(0, 0, 90))
		# painted bargeboards along the gables
		var paint: ShaderMaterial = b.tune(b.mat(Color("#2f4f78"), "fine", 0.2, Vector3.ONE, 0.25), {"stripe_amt": 0.9, "stripe_color": Color("#d8b040"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.5})
		for ex in [-1, 1]:
			for side in [-1, 1]:
				var a := Vector3(ex * (length / 2 + 4.6), eave_y - 0.5, side * (half + 0.5))
				var c := Vector3(ex * (length / 2 + 4.6), ridge_y + 1.0, 0)
				b.segment(root, a, c, 0.8, paint)
	else: # thatch: a prism with a rolled ridge, eaves fringed; the poor's patched and sagging
		var th := thatch(w, snowy, Color("#9e8656"), Vector3(1, 1, 7))
		var pr := PrismMesh.new()
		pr.size = Vector3(depth + 10, ridge_h, length + 9)
		var roof: MeshInstance3D = b.mi(root, b.lumpy(pr, 0.6 if w == 0 else 0.35, 77 + w, 0.15), th, Vector3(0, eave_y + ridge_h / 2, 0), Vector3(0, 90, 0))
		if w == 0: roof.rotation_degrees = Vector3(1.5, 90, 0)
		b.mi(root, b.lumpy(b.cyl(2.4, 2.4, length + 10, 10, 6), 0.4, 78, 0.3), thatch(w, snowy, Color("#8a6f40")), Vector3(0, ridge_y - 0.6, 0), Vector3(0, 0, 90))
		var fr := thatch(w, snowy, Color("#8f7444"))
		for side in [-1, 1]:
			for i in int((length + 8) / 3.0):
				if w == 0 and i % 6 == 3: continue
				b.mi(root, b.cyl(1.4, 0.0, 3.5 + (i % 3) * 0.6, 5), fr, Vector3(-length / 2 - 4 + i * 3.0, eave_y - 1.2, side * (half - 0.2)))
		# binding withies across the thatch
		var withy: ShaderMaterial = b.mat(Color("#6e5634"), "streak", 0.3, Vector3(4, 1, 1), 0.4, 0.4 if snowy else 0.0)
		if w == 1:
			for side in [-1, 1]:
				for k in 3:
					var t := 0.25 + k * 0.25
					b.mi(root, b.box(Vector3(length + 8, 0.5, 0.6)), withy, Vector3(0, ridge_y - t * ridge_h + 0.6, side * t * half + side * 0.35), Vector3(rad_to_deg(slope) * side, 0, 0))
		if w == 0: # patches of fresher and darker straw
			for i in 4:
				var t := 0.3 + 0.15 * (i % 3)
				var side := 1 if i % 2 == 0 else -1
				var pos := Vector3(-length * 0.35 + i * length * 0.22, ridge_y - t * ridge_h + 0.6, side * t * half + side * 0.4)
				b.mi(root, b.lumpy(b.box(Vector3(8, 0.9, 7)), 0.4, 90 + i, 0.4), thatch(0, snowy, Color("#c0a466") if i % 2 == 0 else Color("#7e6a48")), pos, Vector3(rad_to_deg(slope) * side, i * 7, 0))
	# gable horns: plain wood for the middling, carved and painted red for the well-off
	if w > 0:
		var horn: ShaderMaterial = b.mat(Color("#b03a2b") if w == 2 else Color("#5e3d22"), "fine", 0.2)
		for side in [-1, 1]:
			b.mi(root, b.box(Vector3(1.6, 12, 1.6)), horn, Vector3(side * (length / 2 + 4), ridge_y + 2, 3), Vector3(30, 0, 0))
			b.mi(root, b.box(Vector3(1.6, 12, 1.6)), horn, Vector3(side * (length / 2 + 4), ridge_y + 2, -3), Vector3(-30, 0, 0))
	# the door and windows on the side toward the camera
	var dz := depth / 2 + 0.7
	var door := Node3D.new()
	door.position = Vector3(0, base_y - 0.5, dz - 0.4)
	root.add_child(door)
	doorway(door, 8, 11, w, beam)
	var nwin: int = [1, 2, 4][w]
	var shutter: ShaderMaterial = b.mat([plank_col, plank_col, Color("#3d6a62")][w], "streak", 0.2, Vector3(1, 4, 1), 0.45)
	for k in nwin:
		var wx: float = {1: [0.3], 2: [-0.3, 0.3], 4: [-0.38, -0.22, 0.22, 0.38]}[nwin][k] * length
		b.mi(root, b.box(Vector3(4.5, 3.8, 0.8)), b.mat(Color("#1c120a"), "fine"), Vector3(wx, base_y + wall_h * 0.68, dz))
		b.mi(root, b.box(Vector3(2.3, 4.0, 0.4)), shutter, Vector3(wx - 3.4, base_y + wall_h * 0.68, dz + 0.5), Vector3(0, 35, 0))
		if w == 2: b.mi(root, b.box(Vector3(2.3, 4.0, 0.4)), shutter, Vector3(wx + 3.4, base_y + wall_h * 0.68, dz + 0.5), Vector3(0, -35, 0))
	match w:
		0:
			fire_pit(root, Vector3(-length * 0.3, 0, depth / 2 + 9), snowy)
			b.call("_pot", root, Vector3(length * 0.3, 0, depth / 2 + 4), 0.8)
		1:
			b.call("_woodpile", root, Vector3(length / 2 + 7, 0, 4), 90)
			b.call("_pot", root, Vector3(-length * 0.35, 0, depth / 2 + 5), 1.1)
			b.call("_pot", root, Vector3(-length * 0.35 + 5, 0, depth / 2 + 6), 0.85)
		2:
			# a porch over the door on two carved posts
			var porch: ShaderMaterial = b.tune(b.mat(Color("#6e4430"), "streak", 0.2, Vector3(1, 1, 5), 0.5, 0.95 if snowy else 0.0), {"stripe_amt": 0.5, "stripe_color": Color("#2a1a10"), "stripe_axis": Vector3(1, 0, 0), "stripe_freq": 1.4})
			b.mi(root, b.box(Vector3(16, 0.8, 8)), porch, Vector3(0, base_y + 13.4, dz + 3.4), Vector3(-14, 0, 0))
			var cpost: ShaderMaterial = b.tune(b.mat(Color("#9a3a26"), "streak", 0.2, Vector3(1, 4, 1), 0.4), {"stripe_amt": 0.7, "stripe_color": Color("#e7dcc0"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.6})
			for side in [-1, 1]: b.mi(root, b.cyl(0.7, 0.8, 13, 7), cpost, Vector3(side * 7, base_y + 6.5, dz + 6.6))
			b.call("_woodpile", root, Vector3(length / 2 + 7, 0, 4), 90)
			store_hut(root, Vector3(-length / 2 - 5, 0, depth / 2 + 5), snowy)
			banner(root, Vector3(length / 2 + 6, 0, -depth / 2 - 2), ridge_y + 8)
			for k in 3: b.call("_pot", root, Vector3(-length * 0.32 + k * 4.2, 0, depth / 2 + 5 + (k % 2) * 1.5), 1.0 - k * 0.12)
	return root

# ------------------------------------------------------------------ the things of a trade
## A family's trade shown by its door: the small set of things that trade lives by. Each is
## about a person high and fits in a circle of radius ~8.
func trade(kind: String, snowy: bool) -> Node3D:
	var root := Node3D.new()
	var sn := 0.6 if snowy else 0.0
	var wood: ShaderMaterial = b.mat(Color("#6b4524"), "streak", 0.25, Vector3(1, 4, 1), 0.5, sn * 0.4)
	var dark: ShaderMaterial = b.mat(Color("#4a2f1a"), "streak", 0.25, Vector3(1, 4, 1), 0.5, sn * 0.4)
	var straw: ShaderMaterial = b.mat(Color("#c9a85a"), "streak", 0.3, Vector3(1, 5, 1), 0.55, sn)
	var clay: ShaderMaterial = b.mat(Color("#a8623a"), "fine", 0.3, Vector3.ONE, 0.35, sn * 0.5)
	var stone: ShaderMaterial = b.mat(Color("#8f8b82"), "coarse", 0.3, Vector3.ONE, 0.55, sn)
	var frame := func(x0: float, x1: float, h: float, z := 0.0) -> void: # two posts and a bar
		b.mi(root, b.cyl(0.4, 0.5, h, 5), wood, Vector3(x0, h / 2, z))
		b.mi(root, b.cyl(0.4, 0.5, h, 5), wood, Vector3(x1, h / 2, z))
		b.mi(root, b.cyl(0.35, 0.35, x1 - x0 + 1.5, 5), wood, Vector3((x0 + x1) / 2, h - 0.4, z), Vector3(0, 0, 90))
	match kind:
		"hunter": # a hide stretched on a frame of poles, antlers on a post
			for s in [-1, 1]: b.segment(root, Vector3(s * 4.5, 0, -1), Vector3(s * 4.0, 11, -1.2), 0.45, wood)
			b.segment(root, Vector3(-5, 10, -1.2), Vector3(5, 10, -1.2), 0.4, wood)
			b.segment(root, Vector3(-5, 2, -1.1), Vector3(5, 2, -1.1), 0.4, wood)
			b.mi(root, b.lumpy(b.box(Vector3(7.5, 7.2, 0.4)), 0.3, 1501, 0.5), b.mat(Color("#c4a074"), "coarse", 0.3, Vector3.ONE, 0.5), Vector3(0, 6, -1.1))
			b.mi(root, b.cyl(0.6, 0.7, 13, 6), dark, Vector3(5, 6.5, 4))
			var bone: ShaderMaterial = b.mat(Color("#e3d6b8"), "fine", 0.3, Vector3.ONE, 0.25, sn)
			for s in [-1, 1]:
				var p0 := Vector3(5, 13, 4)
				var p1 := p0 + Vector3(s * 2.0, 2.5, 0.3)
				var p2 := p1 + Vector3(s * 1.2, 3.0, -0.4)
				b.limb(root, [p0, p1, p2], [0.35, 0.3, 0.1], bone, 5)
				b.segment(root, p1, p1 + Vector3(s * 2.2, 1.0, 0.6), 0.2, bone)
				b.segment(root, (p1 + p2) / 2, (p1 + p2) / 2 + Vector3(s * 1.8, 1.4, 0.2), 0.18, bone)
		"gatherer": # baskets of berries and roots, a sack of herbs
			var weave: ShaderMaterial = b.mat(Color("#a8844e"), "streak", 0.3, Vector3(1, 3, 1), 0.55, sn * 0.5)
			var fills := [Color("#9a2338"), Color("#6a3a6a"), Color("#c87a3a")]
			for i in 3:
				var q := Vector3(-3.6 + i * 3.6, 0, (i % 2) * 2.4 - 1.2)
				b.mi(root, b.cyl(1.9, 1.4, 3.4, 10), weave, q + Vector3(0, 1.7, 0))
				for k in 5: b.mi(root, b.sph(0.6, 6, 4), b.mat(fills[i], "fine", 0.4, Vector3.ONE, 0.3), q + Vector3(cos(k * 1.3) * 0.9, 3.5, sin(k * 1.3) * 0.9))
			b.mi(root, b.lumpy(b.sph(2.2, 10, 6), 0.3, 1502, 0.5), b.mat(Color("#b8a47a"), "coarse", 0.3, Vector3.ONE, 0.5, sn), Vector3(1, 2.0, -4), Vector3.ZERO, Vector3(1, 1.1, 1))
		"farmer": # two stooks of sheaves, a hoe leaning on them
			for i in 2:
				var q := Vector3(-3 + i * 6, 0, (i % 2) * 2.0 - 1.0)
				b.mi(root, b.lumpy(b.cyl(0.6, 2.8, 9, 10, 4), 0.35, 1503 + i, 0.5), straw, q + Vector3(0, 4.5, 0))
				var tor := TorusMesh.new()
				tor.inner_radius = 1.3
				tor.outer_radius = 1.9
				b.mi(root, tor, b.mat(Color("#7a5a2a"), "fine", 0.3), q + Vector3(0, 6.2, 0))
				b.mi(root, b.lumpy(b.sph(1.6, 8, 5), 0.3, 1505 + i, 0.6), b.mat(Color("#d8b860"), "streak", 0.3, Vector3(1, 3, 1), 0.5, sn), q + Vector3(0, 9.6, 0))
			b.segment(root, Vector3(1, 0, 3.2), Vector3(2.4, 9, 1), 0.3, wood)
			b.mi(root, b.box(Vector3(2.2, 0.4, 1.4)), stone, Vector3(0.9, 0.6, 3.6), Vector3(0, 20, 0))
		"fisher": # a dugout laid up on its side, fish on a drying rack
			var boat: MeshInstance3D = b.mi(root, b.cap(2.2, 14), b.mat(Color("#5a3a20"), "streak", 0.2, Vector3(4, 1, 1), 0.5, sn), Vector3(0, 1.6, 3), Vector3(0, 0, 90), Vector3(1, 1, 0.75))
			boat.scale = Vector3(0.7, 1, 1)
			b.mi(root, b.box(Vector3(11, 0.6, 2.4)), b.mat(Color("#2a1a10"), "fine"), Vector3(0, 2.3, 3))
			frame.call(-4.5, 4.5, 8.0, -2.5)
			var fish: ShaderMaterial = b.mat(Color("#a8b0b4"), "fine", 0.4, Vector3.ONE, 0.35)
			for k in 6:
				b.mi(root, b.cap(0.55, 3.0), fish, Vector3(-3.5 + k * 1.4, 5.8, -2.5), Vector3(0, 0, 6 * (k % 2) - 3), Vector3(1, 1, 0.45))
			var net: ShaderMaterial = b.tune(b.mat(Color("#6e5a3a"), "fine", 0.4, Vector3.ONE, 0.6), {"stripe_amt": 0.6, "stripe_color": Color("#2a2010"), "stripe_axis": Vector3(1, 0, 1), "stripe_freq": 2.2})
			b.mi(root, b.box(Vector3(8, 4.5, 0.3)), net, Vector3(0, 4.2, -2.3), Vector3(0, 0, 0))
		"woodcutter": # a long stack of split logs, an axe in the block
			for row in 3:
				for i in 5 - row:
					var p := Vector3(-5.0 + i * 2.5 + row * 1.25, 1.1 + row * 2.1, -1)
					b.mi(root, b.cyl(1.15, 1.15, 7, 7), b.mat(Color("#6e4b2a"), "streak", 0.25, Vector3(4, 1, 1), 0.5, sn * 0.5), p, Vector3(90, 0, 0))
					b.mi(root, b.cyl(1.05, 1.05, 0.2, 7), b.mat(Color("#c8a070"), "fine", 0.4, Vector3.ONE, 0.3), p + Vector3(0, 0, 3.55), Vector3(90, 0, 0))
			b.mi(root, b.cyl(2.0, 2.2, 2.8, 10), wood, Vector3(5, 1.4, 4.5))
			b.segment(root, Vector3(5.2, 2.9, 4.5), Vector3(7.6, 6.6, 5.4), 0.3, dark)
			b.mi(root, b.box(Vector3(1.6, 1.2, 0.35)), stone, Vector3(5.4, 3.2, 4.6), Vector3(0, 0, 35))
		"healer": # bundles of herbs drying on a line, a mortar and pestle
			frame.call(-5.0, 5.0, 9.0)
			var herbs := [Color("#5e8a3a"), Color("#7a9a4a"), Color("#8a6aa0"), Color("#c8b04a")]
			for k in 6:
				var x := -4.0 + k * 1.6
				b.segment(root, Vector3(x, 8.6, 0), Vector3(x, 7.4, 0), 0.08, dark)
				b.mi(root, b.lumpy(b.cyl(0.9, 0.2, 2.8, 7, 2), 0.25, 1510 + k, 0.8), b.mat(herbs[k % 4], "fine", 0.4, Vector3.ONE, 0.45), Vector3(x, 6.0, 0))
			b.mi(root, b.cyl(1.6, 1.2, 2.4, 10), stone, Vector3(2.5, 1.2, 4))
			b.segment(root, Vector3(2.5, 1.8, 4), Vector3(3.3, 4.4, 4.3), 0.3, wood)
		"potter": # a little dome kiln, smoke-blackened, and new pots set out to dry
			b.mi(root, b.lumpy(b.sph(5.0, 14, 8), 0.4, 1520, 0.4), b.tune(b.mat(Color("#9a6a48"), "coarse", 0.2, Vector3.ONE, 0.5, sn), {"grime": 0.5}), Vector3(-2, 0.5, -1.5), Vector3.ZERO, Vector3(1, 1.05, 1))
			b.mi(root, b.box(Vector3(2.4, 2.6, 1.2)), b.mat(Color("#1a100a"), "fine"), Vector3(-2, 1.5, 3.2))
			for k in 3: b.call("_pot", root, Vector3(3 + k * 1.8, 0, 3.0 - k * 2.2), 0.55 + 0.1 * (k % 2))
		"weaver": # an upright loom: a striped cloth on the warp, stone weights below
			frame.call(-4.0, 4.0, 12.0)
			var cloth: ShaderMaterial = b.tune(b.mat(Color("#b03a2b"), "fine", 0.4, Vector3.ONE, 0.3), {"stripe_amt": 0.85, "stripe_color": Color("#e6d6a8"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.4})
			b.mi(root, b.box(Vector3(7.2, 5.5, 0.25)), cloth, Vector3(0, 8.4, 0))
			var warp: ShaderMaterial = b.mat(Color("#d8c8a0"), "fine", 0.4, Vector3.ONE, 0.2)
			for k in 10: b.segment(root, Vector3(-3.4 + k * 0.75, 5.6, 0), Vector3(-3.4 + k * 0.75, 2.4, 0.4), 0.06, warp)
			for k in 10: b.mi(root, b.sph(0.45, 6, 4), stone, Vector3(-3.4 + k * 0.75, 2.2, 0.4))
			b.mi(root, b.cyl(1.6, 1.6, 0.8, 10), b.mat(Color("#3e5f8c"), "fine", 0.3), Vector3(3.5, 0.4, 4)) # (a coil of dyed wool)
		"cook": # a tripod over the fire stones, a pot hung from it
			for i in 3:
				var a := i * TAU / 3 + 0.3
				b.segment(root, Vector3(cos(a) * 4.5, 0, sin(a) * 4.5), Vector3(0, 9.5, 0), 0.35, dark)
			for i in 7:
				var a := i * TAU / 7
				b.boulder(root, Vector3(cos(a) * 2.4, 0.5, sin(a) * 2.4), 0.8, stone, 1530 + i, 0.7)
			b.segment(root, Vector3(0, 9.3, 0), Vector3(0, 5.6, 0), 0.08, dark)
			b.mi(root, b.sph(1.9, 10, 6), b.mat(Color("#3a3230"), "fine", 0.3, Vector3.ONE, 0.3), Vector3(0, 4.0, 0), Vector3.ZERO, Vector3(1, 0.85, 1))
			b.call("_pot", root, Vector3(4.5, 0, 3.5), 0.6)
		"toolmaker": # a knapping stone with flakes about it, tools leaning on a rack
			b.boulder(root, Vector3(-1, 1.2, 2), 2.4, stone, 1540, 0.55)
			var flint: ShaderMaterial = b.mat(Color("#3c3a40"), "fine", 0.4, Vector3.ONE, 0.5)
			for k in 7: b.boulder(root, Vector3(-3 + k * 0.9, 0.3, 4.5 - (k % 3)), 0.5, flint, 1541 + k, 0.5)
			frame.call(-1.0, 6.0, 5.0, -3.0)
			for k in 4:
				var x := 0.0 + k * 1.5
				b.segment(root, Vector3(x, 0, -1.8), Vector3(x + 0.4, 9.5, -3.4), 0.22, wood)
				b.mi(root, b.box(Vector3(0.7, 1.6, 0.3)), flint, Vector3(x + 0.45, 10.2, -3.5))
		"stonecutter": # squared blocks stacked, rough stones waiting
			var cut: ShaderMaterial = b.mat(Color("#a9a497"), "coarse", 0.3, Vector3.ONE, 0.5, sn)
			for k in 3: b.mi(root, b.box(Vector3(3.4, 2.4, 2.6)), cut, Vector3(-3 + k * 3.6, 1.2, -1), Vector3(0, k * 4, 0))
			for k in 2: b.mi(root, b.box(Vector3(3.4, 2.4, 2.6)), cut, Vector3(-1.2 + k * 3.6, 3.6, -1), Vector3(0, -k * 5, 0))
			b.mi(root, b.box(Vector3(3.2, 2.4, 2.6)), cut, Vector3(0.6, 6.0, -1), Vector3(0, 8, 0))
			for k in 3: b.boulder(root, Vector3(-3 + k * 3, 1.0, 4), 1.6, stone, 1550 + k, 0.75)
		"builder": # squared timbers stacked, a ladder against them
			for row in 3:
				for k in 3:
					b.mi(root, b.box(Vector3(1.6, 1.6, 11)), b.mat(Color("#8a6038"), "streak", 0.25, Vector3(1, 1, 5), 0.5, sn * 0.5), Vector3(-2.2 + k * 2.0, 0.9 + row * 1.7, -1), Vector3(0, 90 + row * 3, 0))
			for s in [-1, 1]: b.segment(root, Vector3(-4 + s * 1.3, 0, 4.5), Vector3(-4 + s * 1.1, 11, 0.5), 0.3, wood)
			for k in 6:
				var t := (k + 0.5) / 6.0
				b.segment(root, Vector3(-5.3, t * 11, 4.5 - t * 4), Vector3(-2.7, t * 11, 4.5 - t * 4), 0.2, wood)
		"shaman": # a skull-crowned post hung with feathers, a ring of small stones
			b.mi(root, b.cyl(0.7, 0.9, 13, 7), b.tune(b.mat(Color("#6b4524"), "streak", 0.25, Vector3(1, 4, 1), 0.5), {"stripe_amt": 0.6, "stripe_color": Color("#a8452a"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.2}), Vector3(0, 6.5, 0))
			var bone: ShaderMaterial = b.mat(Color("#e8dcc4"), "fine", 0.3, Vector3.ONE, 0.25)
			b.mi(root, b.sph(1.6, 10, 7), bone, Vector3(0, 14, 0.2), Vector3.ZERO, Vector3(1, 1.1, 1.15))
			b.mi(root, b.box(Vector3(2.0, 0.5, 0.4)), b.mat(Color("#1a1010"), "fine"), Vector3(0, 14.2, 1.85))
			for s in [-1, 1]: b.limb(root, [Vector3(s * 1.3, 14.8, 0), Vector3(s * 3, 15.8, 0.3), Vector3(s * 3.5, 17.8, 0.4)], [0.4, 0.3, 0.08], bone, 5)
			var fcols := [Color("#f0ece0"), Color("#2a2a30"), Color("#b03a2b")]
			for k in 3: b.mi(root, b.box(Vector3(0.6, 3.2, 0.12)), b.mat(fcols[k], "fine", 0.3), Vector3(0.9 * (k - 1), 10.2, 1.0), Vector3(0, 0, (k - 1) * 14))
			for i in 9:
				var a := i * TAU / 9
				b.boulder(root, Vector3(cos(a) * 4.5, 0.4, sin(a) * 4.5), 0.7, stone, 1560 + i, 0.7)
		"artisan": # a carved figure on a block, painted pots beside
			b.mi(root, b.box(Vector3(3.4, 2.4, 3.4)), stone, Vector3(-1.5, 1.2, -0.5))
			var carved: ShaderMaterial = b.tune(b.mat(Color("#8a5a32"), "streak", 0.3, Vector3(1, 3, 1), 0.45), {"stripe_amt": 0.55, "stripe_color": Color("#d8b040"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 1.5})
			b.limb(root, [Vector3(-1.5, 2.4, -0.5), Vector3(-1.5, 5.5, -0.5), Vector3(-1.5, 7.5, -0.5)], [1.2, 1.4, 0.9], carved, 8)
			b.mi(root, b.sph(1.2, 10, 6), carved, Vector3(-1.5, 8.6, -0.5))
			var painted: ShaderMaterial = b.tune(b.mat(Color("#c07a48"), "fine", 0.3, Vector3.ONE, 0.3), {"stripe_amt": 0.8, "stripe_color": Color("#2a1a12"), "stripe_axis": Vector3(0, 1, 0), "stripe_freq": 2.0})
			for k in 2: b.mi(root, b.sph(1.6 - k * 0.3, 10, 6), painted, Vector3(2.5 + k * 2.6, 1.5 - k * 0.2, 2.5 - k * 1.5), Vector3.ZERO, Vector3(1, 1.1, 1))
		"herder": # a hurdle pen with hay in it
			var hurdle: ShaderMaterial = b.mat(Color("#8a6a40"), "streak", 0.3, Vector3(4, 1, 1), 0.55, sn * 0.5)
			for side in [-1, 1]:
				b.mi(root, b.box(Vector3(11, 3, 0.5)), hurdle, Vector3(0, 1.8, side * 4.5))
				b.mi(root, b.box(Vector3(0.5, 3, 9)), hurdle, Vector3(side * 5.5, 1.8, 0))
			for k in 6: b.mi(root, b.cyl(0.35, 0.35, 4, 4), wood, Vector3(-5.5 + (k % 3) * 5.5, 2.0, -4.5 + (k / 3) * 9))
			b.mi(root, b.lumpy(b.sph(2.8, 12, 7), 0.5, 1570, 0.5), straw, Vector3(-1, 1.2, 0), Vector3.ZERO, Vector3(1.2, 0.7, 1))
			b.mi(root, b.cyl(1.0, 1.2, 1.6, 8), wood, Vector3(2.5, 0.8, 1.5)) # (a water trough)
		"warrior": # a rack of painted round shields, spears standing behind
			frame.call(-5.0, 5.0, 7.0, -1.5)
			var paints := [[Color("#a8322a"), Color("#e8d8a8")], [Color("#2f4f78"), Color("#d8b040")], [Color("#e0d2b0"), Color("#2a1e16")]]
			for k in 3:
				var sh: ShaderMaterial = b.tune(b.mat(paints[k][0], "coarse", 0.3, Vector3.ONE, 0.3), {"stripe_amt": 0.8, "stripe_color": paints[k][1], "stripe_axis": Vector3(1, 1, 0).normalized(), "stripe_freq": 1.0})
				var shield: MeshInstance3D = b.mi(root, b.cyl(2.2, 2.2, 0.5, 16), sh, Vector3(-3.2 + k * 3.2, 4.0, -0.9), Vector3(80, 0, 0))
				shield.rotation_degrees = Vector3(80, 0, 0)
				b.mi(root, b.sph(0.6, 8, 5), stone, Vector3(-3.2 + k * 3.2, 4.0, -0.5))
			var tip: ShaderMaterial = b.mat(Color("#55545a"), "fine", 0.3, Vector3.ONE, 0.4)
			for k in 4:
				var x := -4.0 + k * 2.6
				b.segment(root, Vector3(x, 0, -3.4), Vector3(x + 0.3, 13.5, -3.0), 0.22, wood)
				b.mi(root, b.cyl(0.0, 0.5, 1.8, 5), tip, Vector3(x + 0.32, 14.4, -2.98))
		"scout": # a tall pole with a horn and a pennant, a pack ready to go
			b.mi(root, b.cyl(0.45, 0.6, 17, 6), wood, Vector3(0, 8.5, 0))
			b.mi(root, b.box(Vector3(0.25, 3, 6.5)), b.mat(Color("#d8b040"), "fine", 0.3), Vector3(0, 15, 3.4), Vector3(0, 0, 0))
			var horn: ShaderMaterial = b.mat(Color("#e3d6b8"), "fine", 0.3, Vector3.ONE, 0.3)
			b.limb(root, [Vector3(0.5, 10, 0), Vector3(2, 10.5, 0.6), Vector3(3, 12, 0.8)], [0.25, 0.5, 0.8], horn, 7)
			b.mi(root, b.lumpy(b.box(Vector3(3.6, 4.2, 2.6)), 0.4, 1580, 0.5), b.mat(Color("#8a6a44"), "coarse", 0.3, Vector3.ONE, 0.5, sn), Vector3(3, 2.1, 3), Vector3(0, 20, 0))
			b.segment(root, Vector3(1.4, 0, 4.4), Vector3(3.2, 6.4, 4.6), 0.25, wood) # (a staff)
	return root
