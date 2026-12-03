## Headless check of the isometric renderer using stand-in textures for baked art.
## Run: godot --headless --path . --script res://tests/test_render_order.gd --quit-after 120
extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const WorldView = preload("res://scripts/world_view.gd")
const D = preload("res://scripts/data.gd")

class TestArt:
	const BAKE_SCALE := 2.0

	var world: Node
	var canvases := {}
	var sprite := {"tex": PlaceholderTexture2D.new(), "anchor": Vector2.ZERO}

	func has(key: String) -> bool:
		return key.begins_with("farm_") or key.begins_with("dock") or key.begins_with("site_") or key == "spring"

	func get_sprite(key: String) -> Dictionary:
		canvases[key] = world.ci
		return sprite

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(42)
	var sim := Sim.new()
	sim.new_game()
	sim.fog_enabled = false
	sim.hz.level = "off"
	sim.hz.snow = 0.0
	sim.evo.era = 1

	var farm := sim.add_structure("farm_plot", D.VILLAGE + Vector2(-90, 0), true)
	var dock := sim.add_structure("fishing_dock", D.shore(D.FORDS[0]["b"], 14.0), true)
	var cemetery := sim.add_structure("burial_ground", D.VILLAGE + Vector2(-170, 0), true)
	var grave_pos := sim.grave_slot(cemetery, 0)
	cemetery.graves.append({"pos": grave_pos, "lost": false, "name": "Test grave", "day": 1})
	var spring_pos := D.VILLAGE + Vector2(-170, 100)
	sim.landmarks.append({"id": "test_spring", "name": "Test spring", "kind": "spring", "pos": spring_pos, "found": true})
	var site := sim.add_structure("hut", D.VILLAGE + Vector2(-220, 0), false, "village", true)
	site.progress = site.work * 0.3

	var world := WorldView.new()
	root.add_child(world)
	world.set_process(false)
	world.setup(sim)
	var art := TestArt.new()
	art.world = world
	world.art = art
	world.view = Rect2(-10000, -10000, 20000, 20000)
	world._sync_items()
	# Redraws are deferred. Let the real CanvasItem draw callbacks record their sprite targets.
	await process_frame
	await process_frame

	var dock_key := "dock_w" if D.river_info(dock.pos)["n"].x < 0.0 else "dock"
	var cemetery_key := "s%d_grave0" % cemetery.id
	var mound: Node2D = world.items.get(cemetery_key + "_mound")
	var marker: Node2D = world.items.get(cemetery_key)
	var canvases: Dictionary = art.canvases
	var villager = sim.units[0]
	var villager_key := world._ukey(villager)
	var surfaces := [
		["farm plot", farm.pos, canvases.get("farm_summer")],
		["dock deck", dock.pos, canvases.get(dock_key)],
		["hot spring pool", spring_pos, canvases.get("spring")],
		["grave mound", grave_pos, mound],
		["construction floor", site.pos, canvases.get("site_round_20_floor")],
	]
	for surface in surfaces:
		var center := WorldView.iso(surface[1])
		var canvas: Node2D = surface[2]
		for offset in [-3, 3]:
			villager.pos = WorldView.uniso(center + Vector2(0, offset))
			world._sync_items()
			var person: Node2D = world.items.get(villager_key)
			_check(person != null and is_equal_approx(person.position.y - center.y, offset), "villager reaches the requested depth")
			_check(_below_villagers(world, canvas, person), "%s draws below a villager at depth offset %d" % [surface[0], offset])

	_check(canvases.get(dock_key + "_props") == world.items.get("s%d" % dock.id), "dock props draw with the sorted dock item")
	_check(canvases.get("site_round_20_2") == world.items.get("s%d" % site.id), "construction frame draws with the sorted site item")
	var expected_marker_base := WorldView.iso(grave_pos) + Vector2(-11, -2)
	_check(marker != null and marker.position.is_equal_approx(expected_marker_base), "grave marker sorts at its own feet")
	for offset in [-3, 3]:
		villager.pos = WorldView.uniso(expected_marker_base + Vector2(0, offset))
		world._sync_items()
		var person: Node2D = world.items.get(villager_key)
		_check(marker != null and person != null and marker.get_parent() == world.objects
			and person.get_parent() == world.objects and world.objects.y_sort_enabled
			and (marker.position.y > person.position.y) == (offset < 0),
			"grave marker depth sorts against the villager at offset %d" % offset)

	sim.complete_structure(site, null)
	art.canvases.clear()
	world.ground_objects.queue_redraw()
	await process_frame
	await process_frame
	_check(not art.canvases.has("site_round_20_floor"), "completed building drops its construction floor")

	world._process(0.0)
	var flock_view := world.view
	_check(world._bird_view == flock_view, "the first flock takes its route from the current view")
	world.cam.position += Vector2(240, 120)
	world.cam.zoom *= 0.75
	world.cam.force_update_scroll()
	world._process(1.0)
	_check(world.view.get_center() != flock_view.get_center() and world.view.size != flock_view.size,
		"the camera pans and zooms during the crossing")
	_check(world._bird_view == flock_view, "panning and zooming preserve the flock's route over the map")
	world._process(WorldView.BIRD_EVERY - 1.0)
	_check(world._bird_view == world.view, "the next flock takes a new route from the current view")

	world.free()
	sim.dispose()
	if failures == 0: print("ALL PASSED (render order)")
	quit(0 if failures == 0 else 1)

func _below_villagers(world: Node2D, canvas: Node2D, person: Node2D) -> bool:
	if canvas == null or person == null: return false
	var layer := canvas if canvas.get_parent() == world else canvas.get_parent() as Node2D
	var people := person.get_parent() as Node2D
	return layer != null and people != null and layer.get_parent() == world and people.get_parent() == world \
		and layer.get_index() < people.get_index() and layer.z_index == people.z_index and canvas.z_index == person.z_index

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  PASS ", message)
	else:
		failures += 1
		printerr("  FAIL ", message)
