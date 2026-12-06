## Saving and loading a game. A save holds the settings the world was made from (map or
## scenario, clans, seed, culture: the map itself is rebuilt from them, it is
## deterministic) and the whole simulation, written by reflection: every script variable
## of `sim`, its sub-systems and the entities, except the config-derived ones (UPPERCASE
## names: they are loaded fresh, so a tuned config applies to old saves). Objects are kept as a graph, so
## an entity referenced from two places is still one entity after loading.
##
## user://saves/<slot>.sav holds two zstd-compressed Variant records, the list
## header followed by the world. Legacy slots keep their header in <slot>.json
## until the next successful overwrite.
extends RefCounted

const E = preload("res://scripts/entities.gd")
const DIR := "user://saves"
const VERSION := 1
## Fields older saves had that moved elsewhere: kept on load and handed to sim.loaded(legacy)
## to convert (a person's purse and goods are their family's since families.gd).
const LEGACY := {"Unit": ["purse", "goods"]}

static func path_of(slot: String) -> String: return "%s/%s.sav" % [DIR, slot]

## Save `sim` (made from `settings`) into `slot`. `extra` rides along (the camera...).
## Returns "" or an error.
## The New Game settings a save keeps and main.gd rebuilds the map from (one place for their keys).
static func settings_for(map: String, tribes: int, seed_n: int, culture: String, land := "random") -> Dictionary:
	return {"map": map, "tribes": tribes, "seed": seed_n, "culture": culture, "land": land}

static func write(slot: String, sim, settings: Dictionary, extra := {}) -> String:
	if not _slot_ok(slot): return "Bad slot name"
	DirAccess.make_dir_recursive_absolute(DIR)
	var head := header(sim, settings)
	head["slot"] = slot
	var data := {"version": VERSION, "head": head, "settings": settings, "extra": extra, "sim": encode(sim)}
	var path := path_of(slot)
	var tmp := "%s.%d.tmp" % [path, OS.get_process_id()]
	var f := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null: return "Could not write the save (%d)" % FileAccess.get_open_error()
	f.store_var(head)
	var payload_start := f.get_position()
	f.store_var(data)
	var expected_size := f.get_position()
	var wrote_payload := expected_size > payload_start and f.get_error() == OK
	f.close()
	var verify := FileAccess.open_compressed(tmp, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var valid := false
	if verify:
		valid = wrote_payload and verify.get_length() == expected_size and verify.get_var(false) == head and verify.get_error() == OK
		verify.close()
	if not valid or DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		return "Could not write the save"
	var sidecar := DIR.path_join(slot + ".json")
	if FileAccess.file_exists(sidecar): DirAccess.remove_absolute(sidecar)
	return ""

## What the save list shows.
## The chronicle that ended last (legacy.heritage()), for the next one to remember (E2):
## kept in user://heritage.json across games. Only plain values are kept.
const HERITAGE := "user://heritage.json"

static func write_heritage(h: Dictionary) -> void:
	var f := FileAccess.open(HERITAGE, FileAccess.WRITE)
	if f == null: return
	f.store_string(JSON.stringify({"hero": str(h.get("hero", "")), "ending": str(h.get("ending", "")), "clan": str(h.get("clan", "")), "day": int(h.get("day", 0)), "era": int(h.get("era", 1))}))
	f.close()

static func read_heritage() -> Dictionary:
	if not FileAccess.file_exists(HERITAGE): return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(HERITAGE))
	if not d is Dictionary: return {}
	return {"hero": str(d.get("hero", "")).left(40), "ending": str(d.get("ending", "")).left(20), "clan": str(d.get("clan", "")).left(20), "day": int(d.get("day", 0)), "era": int(d.get("era", 1))}

static func header(sim, settings: Dictionary) -> Dictionary:
	return {"day": sim.day(), "pop": sim.living().size(), "era": sim.evo.era, "map": settings.get("map", ""),
		"culture": settings.get("culture", ""), "saved": Time.get_datetime_string_from_system(false, true),
		"unix": Time.get_unix_time_from_system(), "version": VERSION}

## The save in `slot` ({} if missing or unreadable): {"settings", "sim", "extra", "head"}.
static func read(slot: String) -> Dictionary:
	if not _slot_ok(slot) or not FileAccess.file_exists(path_of(slot)): return {}
	var f := FileAccess.open_compressed(path_of(slot), FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null: return {}
	var data = f.get_var(false)
	if data is Dictionary and not data.has("sim") and data.has("slot"): data = f.get_var(false)
	f.close()
	if not data is Dictionary or int(data.get("version", 0)) != VERSION or not data.get("settings") is Dictionary: return {}
	var settings: Dictionary = data["settings"]
	if not settings.get("map") is String or not settings.get("tribes") is int or not settings.get("seed") is int: return {}
	var graph = data.get("sim")
	if not graph is Dictionary or graph.get("__cls") != "res://scripts/sim.gd" or graph.get("__id") != 0: return {}
	if not graph.get("units") is Array or not graph.get("structures") is Array or not data.get("extra", {}) is Dictionary: return {}
	return data

## The saves there are, newest first: [{slot, day, pop, era, map, saved, unix}].
static func slots() -> Array:
	var out: Array = []
	var d := DirAccess.open(DIR)
	if d == null: return out
	for fn in d.get_files():
		if not fn.ends_with(".sav"): continue
		var f := FileAccess.open_compressed(path_of(fn.get_basename()), FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null: continue
		# A legacy file contains a single length-prefixed Variant. Its JSON
		# header can be read without deserializing the simulation.
		var legacy := f.get_length() >= 4 and f.get_32() + 4 == f.get_length()
		var sidecar := DIR.path_join(fn.get_basename() + ".json")
		var h: Variant = null
		if legacy and FileAccess.file_exists(sidecar):
			h = JSON.parse_string(FileAccess.get_file_as_string(sidecar))
		if not h is Dictionary or not h.has("day"):
			f.seek(0)
			var first = f.get_var(false)
			if first is Dictionary: h = first.get("head") if legacy else first
			if legacy and h is Dictionary and h.has("day"):
				var cache := FileAccess.open(sidecar, FileAccess.WRITE)
				if cache:
					cache.store_string(JSON.stringify(h))
					cache.close()
		f.close()
		if h is Dictionary and h.has("day"):
			h["slot"] = fn.get_basename()
			out.append(h)
	out.sort_custom(func(a, b): return float(a.get("unix", 0)) > float(b.get("unix", 0)))
	return out

static func remove(slot: String) -> void:
	if not _slot_ok(slot): return
	DirAccess.remove_absolute(path_of(slot))
	DirAccess.remove_absolute("%s/%s.json" % [DIR, slot])

static func _slot_ok(slot: String) -> bool:
	return slot != "" and slot.length() <= 40 and slot.is_valid_filename() and not ".." in slot

# ------------------------------------------------------------ the object graph
## Entity classes that can be made anew on load (the sub-systems are filled in place).
static func _classes() -> Dictionary:
	var out := {}
	var es: Script = load("res://scripts/entities.gd")
	var m: Dictionary = es.get_script_constant_map()
	for k in m:
		if m[k] is GDScript: out[k] = m[k]
	return out

static func _cls_name(o: Object, classes: Dictionary) -> String:
	var s = o.get_script()
	if s == null: return ""
	for k in classes:
		if classes[k] == s: return k
	return s.resource_path # (a sub-system: "res://scripts/<x>.gd")

static func _saved(name: String) -> bool:
	return name != name.to_upper() and not name.begins_with("_cache") # (lookup tables rebuild themselves)

static func encode(root: Object) -> Dictionary:
	var ctx := {"ids": {}, "classes": _classes(), "fields": {}}
	return _enc(root, ctx)

static func _enc(v, ctx: Dictionary):
	match typeof(v):
		TYPE_OBJECT:
			if v == null or not is_instance_valid(v) or v is Node or v is Resource: return null
			if ctx["ids"].has(v): return {"__ref": ctx["ids"][v]}
			var cn := _cls_name(v, ctx["classes"])
			if cn == "": return null
			var id: int = ctx["ids"].size()
			ctx["ids"][v] = id
			var out := {"__cls": cn, "__id": id}
			# Keep declaration order: the first visit to an entity assigns its reference ID.
			if not ctx["fields"].has(cn):
				var fields: Array[String] = []
				for p in v.get_property_list():
					if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and _saved(p["name"]):
						fields.append(p["name"])
				ctx["fields"][cn] = fields
			for field in ctx["fields"][cn]:
				out[field] = _enc(v.get(field), ctx)
			return out
		TYPE_DICTIONARY:
			var d := {}
			for k in v: d[k] = _enc(v[k], ctx)
			return d
		TYPE_ARRAY:
			var a: Array = []
			for x in v: a.append(_enc(x, ctx))
			return a
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID: return null
	return v

## Fill `root` (a fresh sim after new_game()) from encode()'s output.
static func decode_into(root: Object, data: Dictionary) -> void:
	var ctx := {"objs": {}, "classes": _classes(), "legacy": {}, "warned": {}}
	_dec(data, root, ctx)
	if root.has_method("loaded"): root.loaded(ctx["legacy"])

static func _dec(v, existing, ctx: Dictionary):
	if v is Dictionary:
		if v.has("__ref"):
			var o = ctx["objs"].get(int(v["__ref"]))
			if o == null and not ctx["warned"].has("ref%s" % v["__ref"]):
				ctx["warned"]["ref%s" % v["__ref"]] = true
				push_warning("save_game: the save refers to an object it never described (__ref %s); it is dropped" % str(v["__ref"]))
			return o
		if v.has("__cls"):
			var cn: String = v["__cls"]
			var o: Object = null
			if existing is Object and existing != null and _cls_name(existing, ctx["classes"]) == cn: o = existing
			elif ctx["classes"].has(cn): o = ctx["classes"][cn].new()
			if o == null:
				if not ctx["warned"].has(cn):
					ctx["warned"][cn] = true
					push_warning("save_game: the save holds an object of %s this build does not know; it is dropped" % cn)
				return existing
			ctx["objs"][int(v["__id"])] = o
			var props := {}
			for p in o.get_property_list():
				if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE: props[p["name"]] = true
			for k in v:
				if not props.has(k) and LEGACY.get(cn, []).has(k): # (a field an older save had, kept for the converter)
					if not ctx["legacy"].has(o): ctx["legacy"][o] = {}
					ctx["legacy"][o][k] = _dec(v[k], null, ctx)
					continue
				if k.begins_with("__") or not props.has(k) or not _saved(k): continue
				var cur = o.get(k)
				var val = _dec(v[k], cur, ctx)
				if val == null and v[k] is Dictionary and (v[k].has("__cls") or v[k].has("__ref")): continue # (an object this build can't make: keep this world's own, never a null among the people)
				if cur is Array and cur.is_typed() and val is Array: cur.assign(val)
				else: o.set(k, val)
			return o
		var d := {}
		for k in v: d[k] = _dec(v[k], null, ctx)
		return d
	if v is Array:
		var a: Array = []
		for x in v:
			var dv = _dec(x, null, ctx)
			if dv == null and x is Dictionary and (x.has("__cls") or x.has("__ref")): continue # (an object this build can't make: left out, never a null in a list of people)
			a.append(dv)
		return a
	return v
