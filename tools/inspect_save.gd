## Inspect a saved game headless: who works at what, and the society model's prices.
## $GODOT --headless --path . --script res://tools/inspect_save.gd -- --load=slot [--secs=N]
## (--secs: play on that long first, autopilot as tools/pacing.gd: dilemmas take their first option)
extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const MapGen = preload("res://scripts/mapgen.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
const Cultures = preload("res://scripts/cultures.gd")
const SaveGame = preload("res://scripts/save_game.gd")

func _initialize() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var data: Dictionary = SaveGame.read(a.get("load", "autosave1"))
	if data.is_empty():
		print("no such save")
		quit()
		return
	var st: Dictionary = data["settings"]
	Cultures.apply(st.get("culture", ""))
	if MapGen.SIZES.has(st["map"]): MapGen.generate(st["map"], st["tribes"], st["seed"], str(st.get("land", "parkland")))
	else: Scenarios.apply(st["map"])
	var sim = Sim.new()
	sim.new_game()
	SaveGame.decode_into(sim, data["sim"])
	sim.paused = false
	var t := 0.0
	while t < float(a.get("secs", "0")):
		if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
		sim.paused = false
		sim.tick(0.1)
		t += 0.1
	var soc = sim.soc
	print("day %d  people %d  grown %d" % [sim.day(), sim.living().size(), soc._grown_ups()])
	var hh: Dictionary = soc.summary()["households"]
	var purses: Array = sim.living().filter(func(u): return u.role != "child").map(func(u): return sim.soc.purse_of(u))
	purses.sort()
	print("households: level %s, keep %.2f, civic %.2f, homes owned %d, Steward places %d of %d, public purse %.0f, purses %.0f (median %.0f, top %.0f), gini %.2f" % [soc.level(), hh["keep"], hh["civic"], int(hh.get("homes_owned", 0)), sim.living().filter(func(u): return soc.steward_places(u)).size(), sim.living().size(), hh["public_purse"], hh["purses"], purses[purses.size() / 2] if not purses.is_empty() else 0.0, purses[-1] if not purses.is_empty() else 0.0, hh["gini"]])
	var ventures := {}
	for x in sim.structures:
		if x.type in soc.S["households"]["private"]["ventures"]["types"] and sim.ours(x): ventures[x.type] = int(ventures.get(x.type, 0)) + 1
	print("ventures: %s" % str(ventures))
	var pr := {}
	for g in soc.market: pr[g] = "%.2f (x%.2f; want %d, have %d)" % [soc.market[g], soc.market[g] / soc.base_price(g), soc.market_demand(g), sim.stock.get(g, 0.0)]
	print("prices: %s" % str(pr))
	print("goods: %s" % str(hh.get("goods", {})))
	print("methods: %s" % str(sim.techs.keys()))
	var sh := {}
	for k in soc.shortfalls(): sh[k] = snappedf(float(soc.shortfalls()[k]), 0.01)
	print("short: %s" % str(sh))
	print("risk: %s" % str(soc.risk))
	var jobs := {}
	for u in sim.living():
		var k: String = str(u.job.get("type", "none"))
		if k == "craft": k += ":" + str(u.job.get("good", "?"))
		if k == "gather": k += ":" + str(u.job.get("res", u.carry_kind))
		if u.job.get("leisure", false): k += " (leisure)"
		if u.career != "": k += " [" + u.career + "]"
		jobs[k] = int(jobs.get(k, 0)) + 1
	var ks := jobs.keys()
	ks.sort_custom(func(x, y): return jobs[x] > jobs[y])
	for k in ks: print("  %3d  %s" % [jobs[k], k])
	var h: Dictionary = soc.hands_now()
	var w: Dictionary = soc.weights(false)
	print("hands now: ", h)
	print("weights: ", w)
	for g in soc.GOODS:
		print("  %s: stock %.0f target %.0f coverage %.2f price %.3f" % [g, float(sim.stock.get(g, 0)), soc.good_target(g), soc.coverage_of(g), soc.good_weight(g, w, h)])
	print("job_secs %s  rate tools %.2f" % [soc.S["work"]["job_secs"], soc.rate_of("tools")])
	quit()
