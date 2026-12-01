## The tick's cost with N people, shared by tools/perf.gd (the editor binary) and the game's
## own `--bench` flag (main.gd), which is how the release build is timed: release templates
## refuse --path/--main-pack/--script, so a tool script can't run there (docs/turn_model.md
## step 0). Seeds The Ford, grows it to `pop` people with beds for them, lets them work a
## while with everything on, then times the tick.
extends RefCounted

const Sim = preload("res://scripts/sim.gd")
const D = preload("res://scripts/data.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
const Turn = preload("res://scripts/turn/turn.gd")
const Needs = preload("res://scripts/turn/needs.gd")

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
	sim._cache_turn._cache_us = 0
	var t0 := Time.get_ticks_usec()
	var n := ticks(sim, secs)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
	last_phase_ms = sim._cache_turn._cache_us / 1000.0 / n
	sim.dispose()
	return ms

## The time per tick measure() saw in the turn's parallel phases.
static var last_phase_ms := 0.0

## The game's `--bench=300,500 [--secs=10] [--walls] [--threads=N] [--parts] [--phase]`: prints a line per population and
## the kind of build (a release export runs GDScript faster than the editor binary, so
## only numbers of the same kind compare).
static func run_cli(args: Dictionary) -> void:
	var t: int = Turn.auto_threads() if Turn.default_threads <= 0 else Turn.default_threads
	print("bench: %s build, Godot %s, %d cores, %d threads" % ["debug" if OS.is_debug_build() else "release", Engine.get_version_info()["string"], OS.get_processor_count(), t])
	for ps in str(args.get("bench", "300")).split(","):
		var pop := int(ps)
		if args.has("phase"):
			phase_cost(pop)
			continue
		if args.has("parts"):
			parts(pop, float(args.get("secs", "10")), args.has("walls"))
			continue
		var ms := measure(pop, float(args.get("secs", "10")), args.has("walls"))
		print("pop %5d: %6.2f ms/tick (%.3f of it in parallel phases)" % [pop, ms, last_phase_ms])

## `--parts`: where the tick goes, by part (sim._cache_parts_on): each system of _tick() in
## turn, people by their task, and nested spans ("  of ...", inside another part): ms a
## tick and the share of the whole. The timers add some cost of their own (two clock reads
## a person and a part), so the whole is a little above --bench's.
static func parts(pop: int, secs: float, walls := false) -> void:
	var sim = prepare(pop, walls)
	sim._cache_parts_on = true
	sim._cache_parts = {}
	sim._cache_parts_n = {}
	sim._cache_parts_max = {}
	var t0 := Time.get_ticks_usec()
	var n := ticks(sim, secs)
	var total := (Time.get_ticks_usec() - t0) / 1000.0 / n
	var p: Dictionary = sim._cache_parts
	var keys: Array = p.keys()
	keys.sort_custom(func(a, b): return p[a] > p[b] or (p[a] == p[b] and a < b))
	print("pop %d: %.2f ms a tick over %d ticks (timers on), by part:" % [pop, total, n])
	for k in keys:
		var ms: float = p[k] / 1000.0 / n
		var calls: int = sim._cache_parts_n.get(k, 0)
		var per := "" if calls == 0 else "  %6.1f calls, %5.1f us each, longest %d us" % [float(calls) / n, float(p[k]) / calls, int(sim._cache_parts_max.get(k, 0))]
		if ms >= 0.005: print("  %7.3f ms %5.1f%%  %-40s%s" % [ms, 100.0 * ms / total, k, per])
	sim.dispose()

## `--phase`: what one of the turn's parallel phases costs on 1 thread and on the
## default count, and what handing an empty phase to the threads costs (the floor a
## kernel's work must beat to gain from threads).
static func phase_cost(pop: int) -> void:
	var sim = prepare(pop)
	var turn = sim._cache_turn
	var n := 400
	for t in [1, Turn.auto_threads() if Turn.default_threads <= 0 else Turn.default_threads]:
		turn.set_threads(t)
		sim._warmth_phase() # (warm: the workers start, the tables are made)
		var t0 := Time.get_ticks_usec()
		for k in n: sim._warmth_phase()
		var warm := (Time.get_ticks_usec() - t0) / 1000.0 / n
		var people: int = sim.units.size()
		t0 = Time.get_ticks_usec()
		for k in n: turn.run(_nothing, {}, people)
		var empty := (Time.get_ticks_usec() - t0) / 1000.0 / n
		var ctx: Dictionary = sim._warm_packed().duplicate()
		var pos := PackedVector2Array()
		t0 = Time.get_ticks_usec()
		for k in n:
			pos = PackedVector2Array()
			pos.resize(people)
			var q := 0
			for u in sim.units:
				pos[q] = u.pos
				q += 1
		var pack := (Time.get_ticks_usec() - t0) / 1000.0 / n
		ctx["pos"] = pos
		t0 = Time.get_ticks_usec()
		for k in n: turn.run(Needs.warmth, ctx, people)
		var kern := (Time.get_ticks_usec() - t0) / 1000.0 / n
		print("pop %5d, %d threads: warmth phase %.3f ms (packing %.3f, kernel %.3f), an empty phase %.3f ms" % [pop, t, warm, pack, kern, empty])
	sim.dispose()

static func _nothing(_ctx: Dictionary, lo: int, hi: int) -> int: return hi - lo
