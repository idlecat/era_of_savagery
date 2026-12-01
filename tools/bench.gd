## The tick's cost with N people, shared by tools/perf.gd (the editor binary) and the game's
## own `--bench` flag (main.gd), which is how the release build is timed: release templates
## refuse --path/--main-pack/--script, so a tool script can't run there (docs/turn_model.md
## step 0). Seeds The Ford, grows it to `pop` people with beds for them, lets them work a
## while with everything on, then times the tick.
extends RefCounted

const Sim = preload("res://scripts/sim.gd")
const D = preload("res://scripts/data.gd")
const Scenarios = preload("res://scripts/scenarios.gd")

## A seeded town of `pop` people at work, warmed up (`walls`: a finished palisade round the
## town, with gates: every errand out of it goes through them or round it, walls.gd).
## The caller times it with run() and frees it with sim.dispose().
static func prepare(pop: int, walls := false):
	Scenarios.apply("the_ford")
	seed(7)
	var sim = Sim.new()
	sim.hz.level = "normal"
	sim.new_game()
	var st = sim.living()[0]
	sim.appoint(st, "steward")
	sim.stock["food"] = 5000.0
	sim.stock["wood"] = 5000.0
	sim.research("farming")
	sim.research("pottery")
	var i := 0
	while sim.pop_cap() < pop + 20 and i < 400: # (beds for them)
		var p: Vector2 = sim.dry_spot(D.VILLAGE + Vector2.from_angle(i * 0.7) * (160.0 + i * 3.0))
		var h = sim.add_structure("longhouse", p)
		sim.complete_structure(h, null)
		i += 1
	while sim.living().size() < pop: sim.folk.add_family(6)
	if walls: sim.walls.around("palisade", D.VILLAGE, sim.buildings_of(D.VILLAGE), "village", true)
	sim.time = D.DAY_LEN * 0.3
	for k in 200: sim.tick(0.05) # (warm up: the Steward hands out work)
	return sim

## Ticks of 0.05 s for `secs` of game time (dilemmas answered with their first choice).
static func ticks(sim, secs: float) -> int:
	var n := int(secs / 0.05)
	for k in n:
		sim.paused = false
		if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
		sim.tick(0.05)
	return n

## Mean ms of a tick with `pop` people over `secs` of game time.
static func measure(pop: int, secs: float, walls := false) -> float:
	var sim = prepare(pop, walls)
	var t0 := Time.get_ticks_usec()
	var n := ticks(sim, secs)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
	sim.dispose()
	return ms

## The game's `--bench=300,500 [--secs=10] [--walls]`: prints a line per population and
## the kind of build (a release export runs GDScript faster than the editor binary, so
## only numbers of the same kind compare).
static func run_cli(args: Dictionary) -> void:
	print("bench: %s build, Godot %s, %d cores" % ["debug" if OS.is_debug_build() else "release", Engine.get_version_info()["string"], OS.get_processor_count()])
	for ps in str(args.get("bench", "300")).split(","):
		var pop := int(ps)
		print("pop %5d: %6.2f ms/tick" % [pop, measure(pop, float(args.get("secs", "10")), args.has("walls"))])
