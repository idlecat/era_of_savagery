## 3D models from outside (glTF/GLB files: 0 A.D.'s buildings, assets/CREDITS.md), baked into
## sprites by the same camera, sun and shadow catcher as the models built in code. Which models,
## for what and how they look is data: config/art_models.json. A model is scaled so its widest
## horizontal reach is the radius it is baked at, stood on the ground at the origin, turned by
## its yaw and redrawn with the baker's shader (its own colours kept as an albedo texture, plus
## the noise detail, ground shading, grime, moss and snow that the hand-built models get), so
## it sits with them. game_jobs() are the game's sprites (more homes per era style, and the
## buildings drawn by a model from outside); jobs() every model in every look, for
## tests/art_gallery.gd --imports.
extends RefCounted

const Config = preload("res://scripts/config.gd")

var b # the ArtBaker (its shader and noise, and its ArtHomes for the banner)
var C: Dictionary # config/art_models.json
var _cache_src := {} # file -> the loaded scene, kept to copy from (one parse per file)

func _init(baker) -> void:
	b = baker
	C = Config.load_cfg("art_models")

## How many homes from outside there are for an era style and size (world_view picks among
## them and the one built in code): variant keys run 1..n.
static func home_variants(cfg: Dictionary, style: int, big: bool) -> int:
	return cfg.get("homes", {}).get(str(style), {}).get("large" if big else "small", {}).get("models", []).size()

## The game's bake jobs (art_baker's format): every home variant and every building drawn by a
## model from outside, at each standing, with and without snow.
func game_jobs() -> Array:
	var out: Array = []
	for snowy in [false, true]:
		var sfx := "_snow" if snowy else ""
		var homes: Dictionary = C.get("homes", {})
		for style in homes:
			for size in homes[style]:
				var slot: Dictionary = homes[style][size]
				var models: Array = slot.get("models", [])
				for v in models.size():
					for w in C.get("standing", {}).size():
						out.append({"key": "%shome%s_v%d_w%d%s" % ["large_" if size == "large" else "", style, v + 1, w, sfx],
							"size": int(slot.get("size", 256)), "lift": float(slot.get("lift", 18.0)),
							"build": build_game.bind(str(models[v]), float(slot.get("r", 24.0)), w, snowy)})
		var bl: Dictionary = C.get("buildings", {})
		for t in bl:
			for w in C.get("standing", {}).size():
				out.append({"key": "%s_w%d%s" % [t, w, sfx], "size": int(bl[t].get("size", 288)), "lift": float(bl[t].get("lift", 18.0)),
					"build": build_game.bind(str(bl[t]["model"]), float(bl[t].get("r", 26.0)), w, snowy)})
	return out

## A model for the game: at radius r, weathered for the standing w, with snow or without, and
## the banner of the well-off.
func build_game(id: String, r: float, w: int, snowy: bool) -> Node3D:
	var st: Dictionary = C.get("standing", {}).get(str(w), {})
	var lk: Dictionary = C.get("bake", {}).duplicate()
	lk["grime"] = st.get("grime", 0.0)
	lk["moss"] = st.get("moss", 0.0)
	if not snowy: lk["snow"] = 0.0
	var root := _place(id, r, lk)
	if st.get("banner", false) and b.homes != null: b.homes.banner(root, Vector3(r * 0.78, 0, r * 0.55), 22.0)
	return root

## Bake jobs for the gallery: every model in every look, keyed <model>_<look>.
func jobs(only: PackedStringArray = PackedStringArray()) -> Array:
	var out: Array = []
	for id in C.get("models", {}):
		if only.size() > 0 and not (id in only): continue
		for look in C.get("looks", {}):
			out.append({"key": "%s_%s" % [id, look], "size": 320, "lift": 18.0, "build": build.bind(id, look)})
	return out

## The model `id` in the gallery's look `look`.
func build(id: String, look: String) -> Node3D:
	return _place(id, 30.0, C["looks"].get(look, {}))

## The model `id` scaled to radius r and stood at the origin, restyled by lk unless lk.own
## (an empty node if the file can't be read).
func _place(id: String, r: float, lk: Dictionary) -> Node3D:
	var m: Dictionary = C["models"][id]
	var root := Node3D.new()
	var src := _load(String(m["file"]))
	if src == null: return root
	var model: Node3D = src.duplicate()
	root.add_child(model)
	model.rotation.y = deg_to_rad(float(m.get("yaw", 0.0)))
	# fit the footprint: the widest horizontal extent to r, the base on the ground, centred
	var box := _bounds(model, Transform3D.IDENTITY)
	var half := maxf(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z)))
	model.scale = Vector3.ONE * (r / maxf(half, 0.001))
	box = _bounds(model, Transform3D.IDENTITY)
	# (a model whose foundations go below its ground, as 0 A.D.'s do, keeps its own y = 0: "sunk")
	var lift := 0.0 if m.get("sunk", false) else -box.position.y
	model.position += Vector3(-(box.position.x + box.end.x) * 0.5, lift, -(box.position.z + box.end.z) * 0.5)
	if not lk.get("own", false): _restyle(model, lk)
	return root

## Let go of the parsed scenes (they are kept outside any tree).
func dispose() -> void:
	for k in _cache_src:
		if _cache_src[k] != null: _cache_src[k].free()
	_cache_src.clear()

## Parse a glTF/GLB once; later calls copy the kept scene.
func _load(path: String) -> Node3D:
	if _cache_src.has(path): return _cache_src[path]
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		push_error("art_import: can't read %s (%s)" % [path, error_string(err)])
		_cache_src[path] = null
		return null
	var scene := doc.generate_scene(state) as Node3D
	_cache_src[path] = scene
	return scene

## The box round every mesh under `n`, in the space of `n`'s parent (`xf` = n's place there).
func _bounds(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [[n, xf * (n as Node3D).transform if n is Node3D else xf]]
	while not stack.is_empty():
		var top: Array = stack.pop_back()
		var node: Node = top[0]
		var t: Transform3D = top[1]
		if node is MeshInstance3D and node.mesh != null:
			var a: AABB = t * node.mesh.get_aabb()
			out = a if first else out.merge(a)
			first = false
		for c in node.get_children():
			stack.append([c, t * (c as Node3D).transform if c is Node3D else t])
	return out

## Swap every surface's material for the baker's shader, keeping its colour and texture.
func _restyle(n: Node, lk: Dictionary) -> void:
	if n is MeshInstance3D and n.mesh != null:
		for i in n.mesh.get_surface_count():
			var own: Material = n.get_active_material(i)
			var col := Color.WHITE
			var tex: Texture2D = null
			if own is BaseMaterial3D:
				col = own.albedo_color
				tex = own.albedo_texture
			var m: ShaderMaterial = b.mat(col, "coarse", float(lk.get("scale", 0.08)), Vector3.ONE, float(lk.get("contrast", 0.35)), float(lk.get("snow", 0.0)))
			if tex != null:
				m.set_shader_parameter("use_albedo", true)
				m.set_shader_parameter("albedo_tex", tex)
			if lk.has("grime"): m.set_shader_parameter("grime", float(lk["grime"]))
			if lk.has("moss"): m.set_shader_parameter("moss", float(lk["moss"]))
			n.set_surface_override_material(i, m)
	for c in n.get_children(): _restyle(c, lk)
