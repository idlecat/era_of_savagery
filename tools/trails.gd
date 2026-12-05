## Trail lab: plays a game on autopilot and reports how foot traffic wears the land: how many
## cells show wear, how much of it the trails carry, how concentrated it is (are there roads,
## or a haze of straight lines?), and writes the wear grid around the village as a picture.
##
## $GODOT --headless --path . --script res://tools/trails.gd -- [--days=4] [--seed=1] [--routing=on|off] [--map=the_ford] [--pop=N] [--png=/path.png]
## (--pop: tools/bench.gd's town of N people on The Ford instead of a new game)
extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const D = preload("res://scripts/data.gd")
const MapGen = preload("res://scripts/mapgen.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
const Bench = preload("res://tools/bench.gd")

func _initialize() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var days := float(a.get("days", "4"))
	var sd := int(a.get("seed", "1"))
	var m: String = a.get("map", "the_ford")
	var sim
	if a.has("pop"): sim = Bench.prepare(int(a["pop"]))
	else:
		if MapGen.SIZES.has(m): MapGen.generate(m, 3, sd)
		else: Scenarios.apply(m)
		seed(sd)
		sim = Sim.new()
		sim.new_game()
	var rc: Dictionary = sim.roads.C.duplicate(true)
	var r: Dictionary = rc.get("routing", {})
	r["on"] = a.get("routing", "on") == "on"
	for key in a: # (--r_open=2.0 and the like: a routing number tried out)
		if key.begins_with("r_"): r[key.substr(2)] = float(a[key])
	rc["routing"] = r
	sim.roads.C = rc
	sim.roads.reweigh_all()
	sim.auto.set_on(true)
	var t0 := Time.get_ticks_msec()
	var t := 0.0
	while t < days * D.DAY_LEN:
		sim.paused = false
		sim.tick(0.05)
		t += 0.05
	var ms := Time.get_ticks_msec() - t0
	var wear: PackedFloat32Array = sim.wear
	var vals: Array = []
	var total := 0.0
	var on_trail := 0.0
	var visible := 0
	for k in wear.size():
		if wear[k] <= 0.0: continue
		vals.append(wear[k])
		total += wear[k]
		if wear[k] > 0.12: visible += 1
		if sim.roads.level[k] >= 1: on_trail += wear[k]
	vals.sort()
	vals.reverse()
	var top := 0.0
	var ntop := maxi(1, vals.size() / 10)
	for i in ntop: top += vals[i]
	var trails := 0
	for k in sim.roads.level.size(): if sim.roads.level[k] >= 1: trails += 1
	var walked := 0.0
	for u in sim.units: walked += u.walked
	print("routing=%s days=%.0f people=%d  worn cells=%d visible(>0.12)=%d trail cells=%d  wear on trails=%.0f%%  top 10%% of worn cells hold %.0f%%  walked=%.0f  %.1f s" % [
		a.get("routing", "on"), days, sim.living().size(), vals.size(), visible, trails, 100.0 * on_trail / maxf(total, 0.001), 100.0 * top / maxf(total, 0.001), walked, ms / 1000.0])
	if a.has("png"):
		var c := Vector2i(int(D.VILLAGE.x / sim.WEAR_CELL), int(D.VILLAGE.y / sim.WEAR_CELL))
		var half := int(a.get("half", "30"))
		var img := Image.create(half * 2, half * 2, false, Image.FORMAT_RGB8)
		for y in half * 2:
			for x in half * 2:
				var gx := c.x - half + x
				var gy := c.y - half + y
				var col := Color(0.25, 0.45, 0.2)
				if gx >= 0 and gy >= 0 and gx < sim.wear_w and gy < sim.wear_h:
					var k: int = gx + gy * sim.wear_w
					if D.in_river(sim.roads.cell_pos(k)): col = Color(0.2, 0.3, 0.6)
					else: col = col.lerp(Color(0.6, 0.5, 0.35), clampf(maxf((wear[k] - 0.12) * 1.1, 0.0), 0.0, 0.62) / 0.62)
					if sim.roads.level[k] >= 1: col = col.lerp(Color(0.9, 0.8, 0.6), 0.5)
				img.set_pixel(x, y, col)
		img.resize(half * 12, half * 12, Image.INTERPOLATE_NEAREST)
		img.save_png(a["png"])
	sim.dispose()
	quit(0)
