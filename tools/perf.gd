## Sim cost by population (the city plan, step 4): seeds The Ford, adds people (newcomers),
## lets them work a while with everything on, then times the tick.
## $GODOT --headless --path . --script res://tools/perf.gd -- [--pops=50,200,500,1000] [--secs=10]
## --profile: for tools/profile.gd, which runs this under the engine's script profiler (a debugger
## attached through --remote-debug): each measured loop is profiled, and perf.gd waits for the
## profiler to have its table before it goes on.
extends SceneTree
const Sim = preload("res://scripts/sim.gd")
const D = preload("res://scripts/data.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
var profiling := false
var acked := false

func _initialize() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	profiling = a.has("profile") and EngineDebugger.is_active() and EngineDebugger.has_profiler("servers")
	if profiling: EngineDebugger.register_message_capture("eos", _captured)
	for ps in str(a.get("pops", "50,200,500")).split(","):
		var pop := int(ps)
		var ms := measure(pop, float(a.get("secs", "10")), a.has("walls"))
		print("pop %5d: %6.2f ms/tick" % [pop, ms])
		if profiling: _hand_over(pop, ms)
	quit()

func _captured(cmd: String, _data: Array) -> bool:
	if cmd == "ack": acked = true
	return true

## The profiler has the table only once the debugger has read it: tell it the tick count and wait.
func _hand_over(pop: int, ms: float) -> void:
	acked = false
	EngineDebugger.send_message("eos:meta", [pop, last_ticks, ms])
	var t0 := Time.get_ticks_msec()
	while not acked and Time.get_ticks_msec() - t0 < 30000:
		EngineDebugger.line_poll()
		OS.delay_msec(2)

var last_ticks := 0

## Mean ms of a 0.05 s tick with `pop` people at work (a warm-up first).
## The tick's cost with `pop` people (`walls`: a finished palisade round the town, with gates:
## every errand out of it goes through them or round it, walls.gd).
func measure(pop: int, secs: float, walls := false) -> float:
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
	var t0 := Time.get_ticks_usec()
	var n := int(secs / 0.05)
	if profiling: EngineDebugger.profiler_enable("servers", true, [16384, false])
	for k in n:
		sim.paused = false
		if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
		sim.tick(0.05)
	if profiling: EngineDebugger.profiler_enable("servers", false, [])
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
	last_ticks = n
	sim.dispose()
	return ms
